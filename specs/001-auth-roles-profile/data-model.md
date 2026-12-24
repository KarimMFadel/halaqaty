# Data Model: Authentication, Roles, and User Profile

## User and Profile

`users` holds the immutable local identity: `id` (UUID), `firebase_uid` (unique), `email` (unique), and timestamps. `profiles` is a 1:1 extension keyed by `user_id`, holding `full_name`, `country`, `phone`, `bio`, `avatar_url`, `birth_year`, `completed_at`, and timestamps. There is no global role column.

First profile completion requires trimmed `full_name`, a valid ISO country code, and `birth_date` (`YYYY-MM-DD`), of which only the year is stored in `birth_year`. `birth_year` (`SMALLINT NULL`, `ck_profiles_birth_year`: 1900..2100, migration 000035, ADR-040) stays nullable, but the API requires it at sign-up; existing (test) accounts get it by a one-off data update, not by code. The service accepts a real date from 1900-01-01 to the current UTC day (otherwise a `birth_date` field error) and refuses a person who has not completed 13 years on the current UTC day with `ERR_BELOW_MINIMUM_AGE`, storing nothing; a 29 February birthday counts from 1 March in years without it. The full date is never stored, logged or returned. It is returned only to its owner. Firebase UID is derived only from the verified bearer and is never client supplied.

Profile payload validation keeps `display_name` within 2..100 characters for both registration and profile updates.

## UserSession

`user_sessions` holds an opaque, server-generated UUID `id` exposed as `X-Halaqaty-Session-ID`; `user_id` is a required foreign key. It also stores nullable `device_name`, `last_activity_at`, non-null `expires_at`, nullable `revoked_at`, and creation metadata/timestamps. `created_at` is when the person entered their credentials for this session (the token's `auth_time`), or the database time if the token does not carry it (FR-063). A session is valid only when it belongs to the bearer-derived user, is not revoked, and has not exceeded its inactivity/expiry policy.

Migration plan: retain existing deployed session values; introduce/standardize the UUID session identifier and required expiry through a new sequential migration, with a compatibility backfill before enforcing `NOT NULL`/foreign-key constraints.

## Circle and CircleMember

`circles` remains the canonical parent table. `circle_members` is the authorization table with `circle_id` and `user_id` foreign keys, unique `(circle_id, user_id)`, `role` constrained to `student | supervisor | teacher`, and join/update timestamps.

Creation is one transaction: insert the circle, add selected registered teachers, add an optional registered backup supervisor, and add the creator as teacher when no teacher is selected or supervisor otherwise. Reject duplicate/overlapping selections and unknown users. Invite acceptance inserts only `student`.

Role changes lock the target circle membership set in one transaction. The actor and target must be distinct active members of that circle; actor role must be teacher or supervisor; the resulting set must contain at least one teacher.

## Relationships and state

- User 1:1 Profile; User 1:N UserSession; User N:M Circle through CircleMember.
- Session: active → revoked (logout) or expired (inactivity/expiry).
- Membership: active role may transition only through a permitted manager mutation; removal is rejected if it leaves no teacher.

## Account-deletion amendment

`users.deleted_at TIMESTAMPTZ NULL` is the irreversible local closure marker. `users.firebase_uid` and `users.email` become nullable; their existing unique constraints still prevent duplicate active values. A row with `deleted_at IS NOT NULL` is never a login, registration, session, membership-management, or profile-edit principal. The UUID `users.id` remains for immutable history foreign keys. No global role or deletion-state table is added.

Before closure, the transaction rejects accounts with an active teacher/supervisor membership, an owned active circle, or an active participant record in an active live session. Session admission locks the same user row and verifies it is not tombstoned, preventing a media credential from being issued after closure commits. The transaction sets `deleted_at`, clears `users.email`, deletes all `user_sessions` rows (invalidating every session ID and erasing session/device metadata), erases device tokens where present, and updates `profiles` so only `display_name` (plus technical keys/timestamps and the non-identifying language default) remains. `full_name`, `country`, `phone`, `bio`, `avatar_url`, and `completed_at` become NULL. The backend retains `firebase_uid` only while Firebase removal is pending; `deleted_at IS NOT NULL AND firebase_uid IS NOT NULL` identifies a retryable cleanup row. After successful Admin deletion (or user-not-found), set `firebase_uid = NULL`. Never roll back a committed `deleted_at` to regain access.

Historical circle, session, message, queue, and recitation/progress rows keep their existing `users.id` foreign keys and authorized audience. Their display-name projection reads the retained `profiles.display_name`; it must never fall back to email, full name, Firebase UID, or private profile fields. A user may be an ordinary historical member without an active circle owned by them; teacher/ownership cases remain blocked until F-008 notification delivery.

The new paired migration must have a down path that refuses to restore `NOT NULL` identity constraints if tombstones exist. It cannot reconstruct erased personal data. Any avatar object purge and external identity cleanup must be verified at the storage boundary rather than inferred from SQL state.

## Account-closure amendment (2026-12-20)

Accepted in [ADR-035](../../docs/engineering/architecture/adr/ADR-035-account-closure-states-and-circle-transfer.md). One new migration pair takes the next free number, `000030` today. It replaces the state rules of the amendment above.

### `users`

| Column | Type | Meaning |
|---|---|---|
| `deleted_at` | existing | Access is closed since this time. Null when open |
| `erase_after` | `TIMESTAMPTZ NULL` | Erasure date. Set only for deletion |
| `erased_at` | `TIMESTAMPTZ NULL` | Database erasure finished |
| `keep_name` | `BOOLEAN NOT NULL DEFAULT FALSE` | The person agreed to leave their display name. Set only at deletion, reset on restore |
| `deleted_firebase_uid_hash` | dropped | A digest can link back to the person |

| State | `deleted_at` | `erase_after` | `erased_at` |
|---|---|---|---|
| Open | null | null | null |
| Deactivated | set | null | null |
| Waiting for erasure | set | set | null |
| Erased | set | set | set |

`ck_users_closure_state` allows only these four rows. A partial index on `erase_after` where `erased_at IS NULL` serves the worker.

```mermaid
stateDiagram-v2
    Open --> Deactivated: deactivate
    Deactivated --> Open: sign in
    Open --> Waiting: delete
    Waiting --> Open: restore before erase_after
    Waiting --> Erased: worker at or after erase_after
    Erased --> [*]
```

A deactivated person who wants deletion signs in first, which restores the account, and then deletes it.

### `circle_ownership_transfers` (new)

| Column | Type | Rule |
|---|---|---|
| `id` | `UUID` | Primary key |
| `circle_id` | `UUID` | References `circles` |
| `from_user_id` | `UUID` | References `users`. Owner when sent |
| `to_user_id` | `UUID` | References `users`. Differs from `from_user_id` |
| `state` | `VARCHAR(20)` | `pending`, `accepted`, `refused`, `cancelled`, `expired` |
| `created_at` | `TIMESTAMPTZ` | |
| `expires_at` | `TIMESTAMPTZ` | `created_at` plus 7 days |
| `resolved_at` | `TIMESTAMPTZ NULL` | Null exactly when pending |

Foreign keys use `NO ACTION` (ADR-019). A partial unique index allows one pending row per circle. Another partial index on `to_user_id` serves the recipient's list.

A pending row is **valid** only while all of these hold: `expires_at` is in the future; the circle is active; `circles.teacher_id` is `from_user_id`; both accounts are open; and the recipient is a teacher or supervisor in the circle. The API shows a pending row past `expires_at` as `expired`, and any other invalid pending row as `unavailable`. When the recipient stops being staff or closes the account, or the circle changes owner, the same transaction stores `cancelled`. Until `expires_at`, the owner still sees such a row as `unavailable`. The recipient sees neither. Sending a new request first marks the old row `expired` or `cancelled`.

### `chat_uploads` and `messages`

- `chat_uploads.purged_at TIMESTAMPTZ NULL` records that every stored version of the file is gone.
- Known limit: when saving a new file or its row fails, the server removes every stored version at once. If the server stops after the file is saved and before its row is written, nothing points to the file and erasure cannot find it. There is no bucket sweep.
- Database erasure sets `state = 'revoked'` and `original_file_name = 'erased'` for the person's uploads. `object_key` stays, because the purge needs it.
- Database erasure sets `content = NULL`, sets `deleted_at` if it is null, and clears the pin for the person's messages. `ck_messages_payload` then allows null text only when `deleted_at` is set. The generated search vector becomes empty.

### Erasure inventory

| Data | At erasure |
|---|---|
| `users.terms_version`, `terms_accepted_at` (ADR-043) | Null |
| `users.email`, `firebase_uid` | Null. When Firebase removes the identity, `updated_at` records the time; a later "not found" clears the UID once that time is 10 minutes old by the database clock |
| `profiles` | Row deleted. With `keep_name`, keep `display_name` and set the rest, including `birth_year`, to null or default |
| Excuse reasons | Null, by the new trigger on `erased_at` |
| Own messages and uploads | As above |
| `notifications`, attempts, and `notification_preferences` of the person | Deleted |
| Pending `circle_invitations` to or from the person | `revoked` |
| Pending transfers to or from the person | `cancelled` |
| `circle_join_requests` the person made (ADR-039) | Deleted. Pending ones were already `cancelled` at closure. Where the person answered someone else's request, `resolved_by_user_id` becomes null |
| `next_assignments` of the person (ADR-044) | Deleted, also with `keep_name`. A deactivated account keeps them |
| `user_blocks` where the person blocked or was blocked (ADR-042) | Deleted, in both directions |
| `chat_reports` that name the person as reported (ADR-042) | Deleted. The reported message keeps its own erasure rule |
| `chat_reports` the person made (ADR-042, amended by OQ-077) | Kept for staff with `reporter_user_id` and `note` cleared |
| `users.is_staff` (ADR-045) | False |
| `users.closed_by_staff_at` (ADR-045) | Kept: a time with no other detail, which lets a teacher or supervisor take over the circles |
| `account_actions` about the person (ADR-045) | Deleted |
| Decisions the person made as app staff: `account_actions`, `chat_reports.reviewed_by` (ADR-045) | Kept, with the random user ID only |
| `closed_email_fingerprints` (ADR-045) | Added only when staff had closed the account: a keyed hash of the email with no link to a user, deleted after one year |
| `user_sessions`, `device_tokens` | Already removed at closure |
| Notes about the person in `memorization_progress`, `recitation_queue_entries`, and `recitation_grade_changes` | Null, unless `keep_name` |
| `attendance_corrections.reason` about the person | Null, unless `keep_name` |
| Recitation, grades, assessments, attendance, staff periods, circle text | Kept, with the random user ID only |
| Notes and correction reasons the person wrote about others | Kept |
| `circle_members`, and pins the person put on other people's messages | Kept, with the random user ID only. Every member and staff list already leaves closed accounts out |
| `message_reads`, moderation audits, chat and queue outbox rows, queue receipts, schedule replays | Kept. Checked by T126: they hold IDs, fixed codes, times, and SHA-256 command digests |
| `idempotency_key` columns | Kept. The app fills them with random or time-based values, never with text |
| Other people's notifications | Kept for their normal 30 days. Checked by T126: every title and body is fixed text with no name |

After erasure, with or without `keep_name`, nobody can add a queue note about the person: a note that differs from the stored one is refused with `409`. An attendance correction, which always needs a reason, is refused with `404` only without `keep_name`; with a kept name it stays possible (Karim, 2026-12-21). Both lock the account `FOR KEY SHARE` first, so they wait for an erasure in progress. Grades without a note stay possible.

T126 also checked the logs. Log and audit fields hold IDs, fixed codes, and routes without the query string, so a search text or an email never reaches them. `TestErasureInventory_CoversEveryColumn` in `backend/internal/auth/` fails when a table or column has no rule here.

### Triggers and constraints

- `attendance_corrections.reason` becomes nullable. Null means erased; new corrections still need a reason.
- Add `recitation_grade_changes.notes_erased BOOLEAN NOT NULL DEFAULT FALSE`. `ck_recitation_grade_changes_differs` accepts equal values when it is true.
- If ADR-034 adds note columns before this migration, they follow the same rule.
- Drop `trg_erase_closed_account_excuse_reasons` and its function. Add `trg_erase_account_excuse_reasons` on `erased_at`.
- `trg_remove_closed_account_device_tokens` is unchanged.
- `ck_notifications_type` and `ck_notifications_source_ref_type` gain the two transfer types and `ownership_transfer`.

### Migration rules

- Existing closed accounts get `erase_after = deleted_at` and no `erased_at`. They cannot be restored, and the worker finishes them.
- Their `keep_name` is false, so their display name is erased too.
- Dropping the digest is safe for closed accounts: the Firebase identity is gone, or the UID is still stored.
- The down migration refuses to run while any closed account, transfer row, or transfer notification exists.
