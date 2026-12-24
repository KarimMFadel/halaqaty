# Implementation Plan: F-022

**Branch**: `022-account-moderation` | **Spec**: [spec.md](spec.md) | **Data**: [data-model.md](data-model.md) | **Contract**: [staff-moderation.md](contracts/staff-moderation.md)

## Summary

`deleted_at` already means "access is closed" everywhere. A staff closure sets it together with `closed_by_staff_at`, and only the sign-in path learns the new column. No Firebase change is needed.

## Constitution check

- Schema change: ADR-045.
- Security-sensitive (auth, deletion, staff access): attack review, then Karim's explicit yes before merge.
- Contracts first: `openapi.yaml` is updated before the clients.

## Structure

| Part | Place |
|---|---|
| Decisions, reading reports, reversal, routes | `backend/internal/moderation/` (new) |
| Closing, reopening, sign-in refusal, deletion request, fingerprint | `backend/internal/auth/` |
| Notice to app staff, message removal, file link for a report | `backend/internal/chat/` |
| Ending sessions, leaving the live room | `backend/internal/sessions/` |
| Takeover rule | `backend/internal/rbac/` |
| App | `mobile/lib/features/moderation/` (new), closed page in `features/auth/` |

## Decisions

1. **Lock order.** A staff closure uses the order of `CloseAccount`: circle archive locks, identity lock, person, circles, strong lock on the person. A lock for the reported person comes first, so one decision about a person runs at a time; then the report row. An erasure holds the person and then deletes their reports, so the two can deadlock; the decision is retried when the database cancels it.
2. **One transaction** holds the decision, closure, archive, notices and message removal. Ending live sessions follows the commit. If that step is lost, the 30-second sweep still removes the closed person.
3. **App staff check** reads `users.is_staff` on every request, so removing the mark acts at once.
4. **Self-closing of owners stays off.** The staff closure uses its own repository value, so `EnableStaffClosure` is not turned on for ordinary accounts.
5. **Missing key.** Without `CLOSED_EMAIL_KEY` the server warns at start and erasure keeps no fingerprint. Erasure never waits for it.

## After a database restore

A restore can lose decisions made after the dump. DEPLOYMENT.md section 8, step 4, repeats the closures from the audit log before the API opens, and the reversals and warnings in the app afterwards.
