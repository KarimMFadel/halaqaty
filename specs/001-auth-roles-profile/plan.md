# Implementation Plan: Authentication, Roles, and User Profile

**Branch**: `[001-auth-roles-profile]` | **Date**: 2026-08-04 | **Spec**: [`spec.md`](./spec.md)

## Summary

Deliver Firebase-owned identity flows, backend per-device sessions, profile management, and safe multi-teacher per-circle authorization. Go never receives passwords: it verifies Firebase ID tokens and requires a matching backend session for protected routes. `docs/contracts/openapi.yaml` remains the canonical REST contract. This planning update resolves one feature-contract mismatch: `UpdateProfileRequest.display_name` now enforces `minLength: 2` and `maxLength: 100`.

## Technical Context

**Language/Version**: Go 1.22+, Dart/Flutter 3.x  
**Primary Dependencies**: Echo, pgx, Firebase Admin SDK, Riverpod, Dio  
**Storage**: PostgreSQL (`users`, `profiles`, `user_sessions`, `circles`, `circle_members`)  
**Testing**: Go unit, integration, contract; Flutter widget, integration  
**Target Platform**: Linux API container; Android/iOS Flutter  
**Project Type**: Mobile plus API modular monolith  
**Performance Goals**: Auth/session p95 under 2s; unauthorized protected access rejected; role changes transactionally consistent  
**Constraints**: Contract-first, backwards-compatible v1 API; Firebase identity boundary; dual credentials after session creation; security/reliability baseline  
**Scale/Scope**: MVP, approximately 50 concurrent users and 10 live sessions

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **Spec-first**: PASS — specification and clarification checklist are complete.
- **Stack**: PASS — Go, Flutter, PostgreSQL, Firebase, and LiveKit boundaries remain unchanged.
- **Identity and authorization**: PASS — Firebase owns identity; PostgreSQL `circle_members` owns per-circle authorization.
- **Security**: PASS — Firebase/session authentication, validation, per-IP/user rate limits, audit events, and role checks are planned.
- **Reliability**: PASS — boundary timeouts, idempotent provisioning, transactional writes, request IDs, structured logs, and safe retry policy are planned.
- **Contract-first**: PASS — canonical OpenAPI is aligned; the feature contract is a synchronized feature slice with corrected profile validation.

## Project Structure

```text
backend/
├── cmd/api/
├── internal/auth/                 # Firebase verification and sessions
├── internal/profile/              # profile use cases/repository
├── internal/rbac/                 # circle role policy and repository
├── internal/middleware/           # bearer + session + role + rate limits
├── internal/platform/             # logging, metrics, HTTP constants
└── migrations/
    ├── 000010_auth_roles_profile.{up,down}.sql
    └── 000011_auth_roles_profile_alignment.{up,down}.sql

mobile/
├── lib/features/auth/
├── lib/features/profile/
├── lib/core/                      # Dio/session storage/interceptors
├── test/widget/
└── integration_test/

specs/001-auth-roles-profile/
├── research.md
├── data-model.md
├── quickstart.md
└── contracts/auth-roles-profile.openapi.yaml
```

## Implementation and Migration Plan

1. Keep `docs/contracts/openapi.yaml` canonical. The new creation fields are additive; preserve existing v1 endpoints and response shapes.
2. Do not edit applied `000010`. Add `000011_auth_roles_profile_alignment`: backfill/standardize opaque UUID sessions, expiry, indexes, and `circle_members.circle_id → circles.id` once the parent table exists; validate rows before enforcing constraints. Its down migration reverses only objects introduced by `000011`.
3. Implement middleware in this order: bearer extraction/Firebase verification; Firebase UID-to-local user lookup; registration/session exemptions; then session-header lookup, revocation/expiry/owner match, and activity touch on all remaining protected routes.
4. Make registration and session provisioning idempotent. Implement circle creation and role updates as transactions with membership row locks, actor/target validation, final-teacher protection, audit logging, and standard error envelopes.
5. Align profile validation contracts so `display_name` is consistently constrained to 2..100 characters across registration and profile update payloads.
6. Add Flutter Firebase flows and a session-aware Dio interceptor. Store only the opaque backend session ID securely; refresh Firebase ID tokens for protected calls; clear application session state on logout or `401`.
7. Test multi-teacher creation, backup supervisor, creator-teacher fallback, invitee student role, manager permissions, self-change rejection, final-teacher protection, and missing/revoked/mismatched session IDs across Go unit/integration/contract and Flutter widget/integration suites.

## Design Outputs

- `research.md` records the decided boundaries and safety choices.
- `data-model.md` defines the implementation model and additive migration approach.
- `contracts/auth-roles-profile.openapi.yaml` is synchronized with the canonical contract.
- `quickstart.md` provides the implementation and validation sequence.

## Post-Design Constitution Check

**PASS.** ADR-010 and the amended constitution reconcile the multi-teacher model. The spec, architecture, decision register, canonical OpenAPI contract, migration approach, and this implementation plan agree.

## Account-deletion amendment (2026-09-26)

The original plan above remains the record for US1–US3. This additive design implements US4/FR-014–FR-021, with student deletion first. Teacher deletion must return a conflict without mutation until F-008 can deliver member notifications and every owned active circle has a designated supervisor; no teacher archive/notification behavior is enabled in this batch.

### Boundaries and sequence

1. Flutter asks for explicit irreversible confirmation after Firebase SDK reauthentication. `DELETE /auth/me` sends `{ "confirm": true }` with the current Firebase bearer and matching backend session. The API reads the verified Go SDK token's `AuthTime` field (`auth_time` claim), requires it to be no more than five minutes old (and not in the future), and never substitutes token `IssuedAt` or a client-provided timestamp.
2. Before mutation, reject a user with any active teacher or supervisor membership or owned active circle; this batch supports student-only deletion. Also reject a user with an active participant record in an active live session. Account closure and session admission serialize on the user row so no media credential can be issued after closure commits. The future F-008-dependent manager path will lock all affected circles, check supervisors, archive atomically, and enqueue durable member notifications in that same transaction; it is not implemented now.
3. Lock the local user row. In one PostgreSQL transaction, set `users.deleted_at`, null email, scrub non-retained profile fields while keeping only `profiles.display_name`, delete all `user_sessions` rows (invalidating every session ID and erasing device/session metadata), and delete device tokens if present. Keep referenced `users.id`, historical rows, and circle memberships as provenance. While Firebase cleanup is pending, keep `users.firebase_uid` only as the worker's retry key. Every authenticated read/write, registration, and backend-session creation must reject `deleted_at IS NOT NULL` before creating any session or returning personal data. Session creation must serialize with closure through the same user-row lock or an atomic `INSERT ... SELECT ... WHERE deleted_at IS NULL` in its transaction, so a pre-closure read cannot insert a post-closure session.
4. Commit the closure before contacting Firebase. The backend Admin SDK calls `DeleteUser(uid)` with a bounded timeout. Success or `IsUserNotFound` means cleanup is complete; then clear `firebase_uid` in the tombstone. On timeout/failure, return HTTP 202 with `status: pending_identity_removal`, clear mobile credentials, and let a backend worker retry rows where `deleted_at IS NOT NULL AND firebase_uid IS NOT NULL`. No client retry is needed or possible after access closure. Once cleanup succeeds in-request, return 204; never return 204 while Firebase cleanup is pending.
5. `/auth/register` and `/auth/sessions` use Firebase's revocation-aware token verification before provisioning. This prevents an old, still cryptographically valid ID token from creating a new local account after Firebase user deletion and `firebase_uid` scrubbing. Pending tombstones also reject their retained UID. Firebase network failure on these entry points fails closed. Normal protected requests additionally reject deleted local users regardless of Firebase state.

### Persistence and migration

- Add a new sequential migration after the current maximum migration version; never modify applied migrations. `users.deleted_at TIMESTAMPTZ NULL` marks irreversible closure, and `users.firebase_uid` and `users.email` become nullable while retaining their existing uniqueness for active values. No new table, queue, or provider abstraction is needed. `deleted_at` plus retained pending UID is the durable retry queue. Add a partial index for pending cleanup only if query evidence needs it at MVP scale.
- `profiles` remains for the historical display name; null `full_name`, `country`, `phone`, `bio`, `avatar_url`, `completed_at`, and reset `preferred_language` to its non-identifying default. Scrub any avatar object or device token that the actual schema/storage audit finds; never claim external media removal solely from nulling a URL.
- Rollback may remove the new schema only before any deletion has occurred. After closure, a down migration must refuse to reimpose `NOT NULL` on tombstone rows or restore erased personal data. Do not re-enable a deleted account.

### Contract and verification

- Replace the canonical OpenAPI's false hard-delete wording. Document 204 complete, 202 pending identity cleanup, 400 missing confirmation, 401 missing/stale reauthentication or credential, 409 manager deletion blocked, and 503 closure/storage failure. Keep the feature contract synchronized.
- Test transaction rollback before closure, concurrent deletion/session creation, zero surviving session rows and rejection of every old session ID, rejection at every auth entry point, five-minute boundary and forged clock claims, Firebase timeout and retry, Firebase user-not-found replay, and history/display-name retention without private profile fields. Add a Flutter journey for explicit confirmation, fresh reauthentication, pending/completed result, and credential clearing. Run full gates and Karim's manual deletion/security review before commit/merge.

**Design gate:** ADR, architecture, feature contract, canonical OpenAPI, and the approved deletion decisions are aligned. The student-only tasks are generated below Phase 8 and mapped to US4/FR-014–FR-021. This does not mark implementation complete or reopen original US1–US3 tasks.

## Account-closure amendment (2026-12-20)

**Spec**: US4–US8, FR-014–FR-059. **Design record**: [ADR-035](../../docs/engineering/architecture/adr/ADR-035-account-closure-states-and-circle-transfer.md) (accepted). **Status**: planned, not implemented.

This section replaces the closure, manager, and retry design of the 2026-09-26 amendment above. That text still describes the running code.

### Summary

Closing an account becomes reversible. `users.deleted_at` keeps its current meaning, "access is closed", so the existing guards stay correct. Two new columns separate deactivation, the 30-day wait, and completed erasure. An owner settles circles through a new transfer table or by archiving them in the closing transaction. The existing hourly worker erases due accounts and retries file and Firebase removal.

### Technical context

Go 1.26, PostgreSQL through `pgx`, Firebase Admin SDK, MinIO behind the F-018 storage boundary, Flutter with Riverpod. No new library, service, queue, or feature flag. Scale is the MVP target of 50 concurrent users.

### Constitution check

| Principle | Result |
|---|---|
| I Spec-first | Pass. Clarified with Karim on 2026-12-20. |
| III Stack | Pass. No new dependency. |
| IV Security | Pass. Firebase proves identity only. PostgreSQL decides state, ownership, and roles. |
| VI Tests | Pass. Tests come first; migrations run on a fresh schema and an upgraded one. |
| VII Scope | Pass. One table and a few columns. No job table and no flag mechanism. |
| Frozen rule on circles at account closure | Pass. Constitution 1.5.0 matches OQ-006. Karim accepted it with ADR-035 on 2026-12-20. |

### Closing transaction

One transaction serves students, staff, and owners. It replaces `CloseStudentAccount` and `CloseManagerAccount`. Steps run in this order:

1. Read the owned active circle IDs without locks. Refuse if the requested archive list differs.
2. Take the exclusive `circle-archive:` advisory lock for each owned circle, in ID order.
3. Take the Firebase identity advisory lock, as registration does.
4. Lock the user row `FOR NO KEY UPDATE`.
5. Lock the owned circle rows `FOR UPDATE`, in ID order. Read the owned set again under the locks. If it changed, roll back and start again from step 1, at most three times, then return `409`.
6. Refuse if any owned circle has an active session.
7. Write the member notices. Archive the circles.
8. Upgrade the user lock to `FOR UPDATE`. Then refuse if the person is present in an active live session. Cancel pending transfers sent to or by the person.
9. Set `deleted_at`, and `erase_after` for deletion only. Delete backend sessions. The existing trigger deletes device tokens.
10. Commit, then emit `circle.archive` for each circle and `account.deactivate` or `account.delete_request` (ADR-012).

**Why this removes the ADR-011 deadlock.** Session start holds the circle row and then locks users `FOR KEY SHARE`. Today closure locks the user `FOR UPDATE` and then waits for the circle, so each waits for the other. `FOR NO KEY UPDATE` does not block `FOR KEY SHARE`, so a start that holds the circle can finish. The strong user lock is taken only when closure already holds every circle it needs. Membership changes lock users before circles, the same order as steps 4 and 5.

**Why presence is checked last.** An admission in someone else's circle can commit between steps 4 and 8. The `FOR UPDATE` lock waits for it, and the check after the lock sees it.

**What can still deadlock.** Two owners who are members of each other's circles can block each other through the notice foreign keys. `pgtx.RetryDeadlock` retries once, and a second failure returns `503` with nothing changed. The `NOWAIT` recipient lock and `ErrManagerClosureBusy` are removed.

### Sign-in and return

- `POST /auth/sessions` uses the revocation-checked identity token and resolves the account itself, because the bearer middleware hides closed accounts.
- A restore needs `auth_time` later than `deleted_at`. This blocks tokens and devices signed in before the closure and needs no call to Firebase at closure.
- Deactivated: lock the user `FOR UPDATE`, clear `deleted_at`, and insert the session in one transaction.
- Waiting for erasure: `403 ERR_ACCOUNT_PENDING_DELETION` with `erase_after`. `POST /auth/reactivation` restores it after confirmation, under the same lock.
- At or after `erase_after`: `401`, the same answer as for an unknown account.
- `POST /auth/register` gives the same answers for an account waiting for erasure, `401` for a deactivated one, and never restores either.

### Circle transfer

- `circle_ownership_transfers` is separate from `circle_invitations`. Invitations have no expiry and carry a role. A transfer expires and depends on the current owner.
- Creating, cancelling, refusing, and accepting lock users in ID order, then the circle, then the transfer row. This is the order invitation acceptance uses.
- Acceptance sets `circles.teacher_id` and promotes a supervisor in the same transaction. The staff-period trigger records the role change.
- Validity is checked when a request is read or accepted. A change that breaks it (the recipient is demoted, removed, or closes the account, or the owner changes) also cancels the request in the same transaction, so undoing that change never revives it. No job expires requests. An expired row is marked when it is next replaced.
- Two notification types are added: `ownership_transfer_requested` and `ownership_transfer_decided`. They cannot be turned off, like `circle_invitation`. A refusal and an acceptance use the same generic text.

### Visibility

Search, authorization, queues, reminders, and notifications already skip closed accounts. Three places do not:

- `listCircleMembersQuery` in `backend/internal/rbac/queries.go`
- the member set that `countStudents` counts in `backend/internal/rbac/service.go`
- `snapshotStartRosterQuery` in `backend/internal/attendance/attendance_queries.go`, which adds a closed student to the roster, so they can be marked absent

### Erasure worker

The hourly worker in `backend/cmd/api/main.go` runs three steps. Each takes a bounded page, continues past failures, and is safe to repeat.

1. **Database.** For each due account, one transaction locks the user with `FOR UPDATE SKIP LOCKED`, checks again that erasure is due, and erases every database item in FR-045. It sets `erased_at`. Chat erasure runs through a function that the chat package provides, in the same transaction. The auth package holds no chat SQL.
2. **Files.** For uploads of erased accounts with `purged_at IS NULL`, delete every stored version of the object, then set `purged_at`. This also covers files of messages deleted earlier.
3. **Firebase.** Delete the identity where `erased_at` is set and `firebase_uid` is not null. Record the removal in `updated_at`. Clear the UID only when Firebase answers "not found" and the recorded removal is 10 minutes old by the database clock, which is normally on the next hourly run.

**Why the UID is cleared late.** The identity digest is removed (FR-058). It stopped a registration that had checked its token just before the identity was deleted. While the UID is still stored, such a request finds the closed account and is refused. Ten minutes later no such request can be running, even when two servers run the worker close together, and a new one fails the Firebase check.

An account is fully erased when all three are done, within two runs if every service works. The worker records the number of overdue accounts, the age of the oldest, and failures by step.

**Critical change.** `listPendingFirebaseDeletionsQuery` currently selects every row with `deleted_at` set. With the new states it would delete the identity of deactivated people. It must select on `erased_at` in the same release as the migration.

The excuse trigger from migration `000026` fires when `deleted_at` is set. The new migration replaces it with one that fires when `erased_at` is set. Migration `000026` itself is not edited.

### Identity after erasure

- Deletion stores the answer to the name question in `users.keep_name`. `GET /auth/me/closure` says whether to ask. The server checks again in the closing transaction and returns `400` if an answer is needed and missing. Restore resets it.
- Without a kept name, the profile row is deleted. Every history query already uses `LEFT JOIN profiles`. Responses then return null for the person's ID and name, and the app shows "Deleted user" or «مستخدم محذوف». The current `Member` fallback stays for open accounts with no name.
- Staff progress lists and per-student pages leave out a nameless erased person. Their turns and attendance stay inside each session's history.
- Circle totals still count their rows.
- Erasure clears `memorization_progress.notes`, `recitation_queue_entries.teacher_notes`, both note columns of `recitation_grade_changes`, and `attendance_corrections.reason` on that person's own records, unless the name is kept. Nothing they wrote about others changes.
- Reply previews are read from the original message, so no quoted copy needs erasing. Other people's notifications expire after 30 days, and T126 checks that none holds the person's name.
- Logs hold user IDs and no names. Backups hold everything until they expire. Both periods are in RC-003.

### Availability gate

Student closure is already live, so it changes in place. Closing with a staff role or owned circles stays refused with `409`, as today, until it is wired in `backend/cmd/api/main.go`. That wiring is the last backend task (T140). It needs the recorded security review, F-008 running in the target environment, and Karim's approval.

### Mobile

- Profile shows one entry, "Deactivate or delete account", leading to two separate choices.
- The settle screen appears only for owners. It shows each circle with its state and offers "Transfer", "Archive when I close", and "Cancel request".
- The confirmation screen lists what is erased and what is kept, shows the exact date, and asks for the password. A person who graded others also answers the name question here.
- Sign-up shows a short notice about the name of a person who teaches.
- Sign-in handles `ERR_ACCOUNT_PENDING_DELETION` with a restore screen. The app does not clear the identity until the person chooses.
- The recipient opens a request from the notification or the invitations list and sees both effects before accepting.
- Flows are verified in Arabic and English, in both directions, with large text and a screen reader. UX and UI briefs need Karim's approval before screens are built.

### Contracts

[`contracts/account-closure.openapi.yaml`](contracts/account-closure.openapi.yaml) is the proposed contract. Each implementation phase merges its own part into `docs/contracts/openapi.yaml` and the F-001 contract, so the canonical contract never describes behavior that does not run. There is no new WebSocket event: `notification.updated` covers the new notices.

### Store rules

Checked on 2026-12-20 against [Apple](https://developer.apple.com/support/offering-account-deletion-in-your-app/) and [Google Play](https://support.google.com/googleplay/android-developer/answer/13327111).

| Rule | How it is met |
|---|---|
| Apple: deactivation alone is not enough | Delete is a separate choice, shown with Deactivate |
| Apple: say how long deletion takes | The exact date is shown before and after confirmation |
| Apple: confirm when deletion is complete | Not met in the app. Release condition RC-002 |
| Apple: delete content shared with others | Messages and files are erased. History stays without a name, or with it by the person's choice, RC-005 |
| Google: deletion path in the app | Met |
| Google: deletion request on the web | Release condition RC-001 |
| Google: state what is kept and why | In the confirmation screen and the privacy policy, RC-003 |

### Rollout and rollback

1. Stop the old backend before migrating. An old worker would delete the Firebase identity of any account closed by the new code.
2. Migrate, then start the new backend. Accounts closed earlier get `erase_after = deleted_at`, so the first run erases their remaining messages.
3. After the first new closure, do not go back to the old backend. Fix forward. The down migration refuses to run once any closed account or transfer exists.
4. Each backup stores a list of erased account IDs beside it. After a restore, erase the IDs in the newest list and run due erasures before opening the service (FR-053). The list holds only IDs and `keep_name`. Drop an ID when no backup older than its erasure remains.

### Security review scope

The 2026-12-03 review covers the old rule and cannot be reused. A new independent review must cover: lock order and the races in SC-010; token age at sign-in and restore; disclosure of the closed state; transfer authorization and replay; atomic notices; erasure completeness and irreversibility; the worker never touching deactivated accounts; links back to an erased person through IDs, notes, logs, or API responses; log and metric content; and the availability gate. Karim's own review is still required for auth, RBAC, and deletion unless he replaces it for a named scope.

## Full terms and privacy policy amendment (2026-12-24)

**Decision:** OQ-078, amended 2026-12-24; ADR-043 amendment. **Requirements:** FR-070–FR-078. **Texts:** `docs/management/legal/`. **Approved sample:** `docs/engineering/design/terms-screen-sample.html`; the built screens are compared with it before the work is called done.

### Order

| PR | Holds | Can start |
|---|---|---|
| 1. Documents | Drafts, sample, decision, this plan | Now |
| 2. Agreement | T170–T173 | After PR 1 |
| 3. Microphone | T174 | After PR 1 and the open lock-screen branch, which changes the same files |
| 4. Staff procedures | T175 | After the staff account block is decided (separate session) |
| Release | T155, T176, T153 | Lawyer, app email, server choice |

PRs 2 and 3 do not depend on each other. Nothing is published before the release step.

### Server

`profile.CurrentTermsVersion` and `currentTermsVersion` in the app take the same new date. No route, column or migration changes. The OpenAPI description of `PUT /auth/me/terms` says what the version now covers. Deploy the server first, then the app.

### Mobile

- The four texts move from `docs/management/legal/` to `mobile/assets/legal/`, the only copy; the README there links to them.
- A small reader turns headings, "in short" lines, lists, bold and tables into widgets. Tables become stacked rows, as in the sample. No new package.
- `/legal/terms` and `/legal/privacy` open in every sign-in state, including both gates, and return to the screen they came from with the tick kept.
- The agreement screen keeps the keys `termsAcceptButton`, `termsSignOutButton` and `termsCloseAccount`.
- `AuthController.acceptTerms` reports success, outdated app or failure instead of true or false.
- The update screen has no store button until a store listing exists (T176).
- The microphone notice sits in front of `MicrophonePermission.request()` in the live room only. Its answer is kept on the device for each account; a new phone asks again. Voice messages are recorded while the person is looking at the app, so they keep the phone's own request only.

### Tests

Widget tests in Arabic and English, 320 dp at 200% text, light and dark. Journeys that pass the agreement screen must tick first: `integration_test/` (`auth_journey`, `profile_flow`, `chat_group_flow`, `chat_lifecycle_flow`, `ux_visual_journey`, `wave0_shell_visual`) and the widget suites that use `termsAcceptButton`. Live-room journeys that open the microphone must answer the notice.

### Risks

- The lawyer may ask for a separate consent record or other wording: one more version, and everyone is asked again. Before release this costs little.
- The live room files are being changed on another branch; T174 waits for it.
