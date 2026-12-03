# F-008 manager-deletion security review

**Date:** 2026-12-03  
**Reviewed backend revision:** `d1bdea8a7b86a148102ec268459dc90e192f9bb5` (`feat(auth): validate manager deletion handoffs`)  
**Decision:** Accepted for the named T044/T048 security scope. This is not operational readiness, route activation, or release approval.

Two independent reviews assessed the current T044 request boundary and the T048 security criteria. The reviewed source tree was committed as the revision above; no backend source changed between review and commit.

## Scope and controls

- `DeleteManagerMe` decodes the documented `confirm` and `supervisor_handoffs` fields using the strict JSON decoder and derives the account identity from the authenticated principal. It remains unregistered in the production router.
- Missing or `null` `supervisor_handoffs` is rejected. An explicit empty array is accepted only when the account is currently eligible as a manager and has no owned active circles. The student deletion handler rejects manager-only fields.
- For owned active circles, the transaction locks accounts and circles, validates exactly one active supervisor per circle and rejects duplicate, missing, extraneous, inactive, or non-supervisor selections before notice projection or mutation.
- Circle archival, durable member notice creation, account tombstoning, profile scrubbing, and session revocation share the transaction. Failure rolls back the closure and notices. Firebase identity removal happens after commit; failure leaves cleanup pending for retry.
- The request selections are used only for validation. They are not persisted and do not transfer circle ownership.
- The required notice bypasses ordinary preference only. Quiet-hours checks remain active for each device attempt. Post-commit FCM failure does not reverse closure and leaves the durable intent pending.
- Manager deletion remains disabled. The handler is not registered; T047 target-environment readiness and separate activation authorization remain outstanding.

## Independent review results

| Reviewer | Result | Evidence coverage |
|---|---|---|
| Tech Lead / security reviewer | Accepted; no confirmed findings | 14 Met, 0 Partial, 0 Missing, 0 Can't verify / 14 checks = 100%. T048-specific acceptance: 7/7 Met. |
| Senior Go backend reviewer | Ready for T044; no findings | 7 Met, 0 Partial, 0 Missing, 1 Can't verify / 8 checks = 88%. The reviewer did not personally execute PostgreSQL tests; the final combined gate below ran those tests successfully. |

The independent reviewers checked authenticated request identity, strict decoding, absent/null versus explicit-empty behavior, manager eligibility, exact supervisor-set validation, validation ordering, transaction and lock boundaries, rollback, request-only selections, absence of ownership transfer, post-commit retry behavior, preference override, per-device quiet hours, and the disabled route boundary.

## Verification

All Go checks below ran against the reviewed source tree. PostgreSQL was a fresh, uniquely named disposable PostgreSQL 16 container. Migrations reached v23; the container was removed afterward. The shared local `halaqaty` database was not used.

- `go test -count=1 -short ./internal/auth ./internal/api ./internal/notifications` — passed.
- `go test -short ./...` — passed.
- `make coverage` with the disposable PostgreSQL database — passed; combined `backend/internal/` coverage was **80.64%** (80% required), including contract, integration, and performance packages.
- Focused manager-closure integration cases, including invalid handoffs, zero-owned-circle manager eligibility, notice rollback, and post-commit FCM failure — passed against disposable PostgreSQL.
- `golangci-lint run ./...` — passed.
- `gofmt -l .` — no files reported.
- `git diff --check` — passed.

## Remaining boundaries

- T047 target-environment operational readiness remains open.
- No manager-deletion route was registered, and no deployment or activation occurred.
- This acceptance does not imply exactly-once push delivery; notification delivery remains at least once.
