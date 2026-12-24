# Data Model: F-022

Migration `000044_account_moderation`. Decision: [ADR-045](../../docs/engineering/architecture/adr/ADR-045-account-moderation.md).

## `users` (new columns)

| Column | Type | Rule |
|---|---|---|
| `is_staff` | `BOOLEAN NOT NULL DEFAULT FALSE` | App staff. Set on the server only. Cleared at erasure |
| `closed_by_staff_at` | `TIMESTAMPTZ NULL` | Set while closed by staff. Needs `deleted_at`. Kept after erasure |

## `chat_reports` (new columns)

| Column | Type | Rule |
|---|---|---|
| `reporter_role` | `VARCHAR(20) NULL` | The reporter's highest role in a shared circle when they reported. Kept after the reporter is erased. Null for older reports |
| `outcome` | `VARCHAR(20) NULL` | `dismissed`, `warned`, `closed` or `removed`. Null for a report reviewed on the server before this feature |
| `reviewed_by` | `UUID NULL` | App staff who decided |

## `account_actions`

| Column | Type | Rule |
|---|---|---|
| `id` | `UUID` | Primary key |
| `user_id` | `UUID NOT NULL` | The person |
| `kind` | `VARCHAR(20)` | `warning` or `closure` |
| `report_id` | `UUID NULL` | `ON DELETE SET NULL` |
| `reason` | `VARCHAR(20)` | `spam`, `harassment`, `inappropriate`, `impersonation`, `sexual_content`, `threats`, `child_safety`, `other` |
| `explanation` | `VARCHAR(500)` | Shown to the person |
| `decided_by` | `UUID NOT NULL` | App staff |
| `created_at` | `TIMESTAMPTZ` | |
| `expires_at` | `TIMESTAMPTZ NULL` | Set exactly for a warning, 90 days later |
| `acknowledged_at` | `TIMESTAMPTZ NULL` | When the person confirmed a warning |
| `archived_circle_ids` | `UUID[] NOT NULL DEFAULT '{}'` | Circles this closure archived, for a reversal |
| `reversed_at`, `reversed_by`, `reversal_note` | | All set or all null |

One open closure for each person. Erasure deletes a person's rows.

## `closed_email_fingerprints`

`fingerprint BYTEA` (primary key, 32 bytes: HMAC-SHA-256 of the trimmed lower-case email), `created_at`, `expires_at` (one year). It has no link to a user. The key is `CLOSED_EMAIL_KEY`, outside the database.

## Account states

| State | `deleted_at` | `erase_after` | `closed_by_staff_at` |
|---|---|---|---|
| Open | null | null | null |
| Closed by staff | set | null | set |
| Closed by staff, deletion requested | set | set | set |

`deleted_at` keeps its meaning, "access is closed", so every existing check applies unchanged. A reversal opens the account only when the closure is what closed it: `deleted_at = closed_by_staff_at` and no `erase_after`. Otherwise the circles stay archived too, so that a teacher or supervisor can take them over after erasure.
