# F-008 manager-deletion security review acceptance

**Date:** 2026-12-02
**Reviewed revision:** `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2` (`fix(notifications): enforce quiet hours on every push`)
**Status:** Independent security-agent final acceptance for the review scope described below.

This records the Tech Lead reviewer's acceptance of the current backend scope as T048 review evidence. It is not release approval, does not activate manager deletion, and does not retrospectively approve work committed before this review under the user's explicit permission.

## Accepted review scope

The reviewer accepted these current-source properties:

- Complete supervisor-handoff validation occurs before mutation; account and circle locks are sorted, and recipient foreign-key locks use `NOWAIT`.
- Circle archive, durable member notice creation, account tombstoning, and backend-session revocation are one atomic transaction.
- Handoff selections neither transfer ownership nor persist selected-handoff state.
- The first delivery attempt evaluates preferences; a required manager-deletion notice overrides the ordinary preference only.
- Current quiet hours are evaluated before every send. Quiet-hours suppression is terminal for that occurrence, preserving the earlier acceptance.
- A post-commit FCM failure leaves the closure committed and the durable work pending for retry.
- Invitation creation serializes against closure by locking the inviter.

## Evidence reviewed

The reviewer ran:

```text
go test -count=1 -short ./internal/auth ./internal/rbac ./internal/notifications
```

Earlier implementers had run focused isolated-PostgreSQL tests. The reviewer inspected that evidence and the source; those PostgreSQL tests were not rerun during this review.

## Boundaries that remain

- **T044:** the manager-deletion HTTP path remains unwired.
- **T047:** operational-readiness evidence remains outstanding.
- A separate, explicit activation authorization remains required before any manager-deletion rollout.
