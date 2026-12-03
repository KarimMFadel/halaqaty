# F-008 Quickstart and Verification

The notification foundation, recipient history, preferences, and lifecycle parts are implemented; T044's manager-deletion HTTP path remains unwired and manager-deletion activation remains disabled. T047 target-environment operational-readiness evidence is not established. T048 review acceptance is recorded in [REVIEW-2026-12-02-F008-manager-deletion.md](../../docs/engineering/security/REVIEW-2026-12-02-F008-manager-deletion.md) for reviewed backend revision `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2`; this acceptance is not release/activation approval. A separate explicit activation authorization is still required. Use these checks after the corresponding tasks land; they do not replace full repository gates in `AGENTS.md`.

1. Read `plan.md`, `data-model.md`, `contracts/service.md`, ADR-027, and source-specific handoff notes before implementation.
2. Set `SPECIFY_FEATURE_DIRECTORY=specs/008-notification-system` in the current PowerShell process for Spec-Kit scripts.
3. Apply migration 000021 to a fresh PostgreSQL database, verify down/up rollback behavior, and test account closure cleanup. Never use `migrate-fresh` on valued data.
4. Run focused Go package tests for each changed domain, then unfiltered backend unit and contract suites. Run integration and combined coverage only with configured PostgreSQL per `DEVELOPMENT.md`.
5. Run Flutter format, analyze, widget/unit, integration, and visual suites using the local runbooks; record unavailable device/backend gates as blocked, not passed.
6. Verify OpenAPI and WebSocket contracts, notification matrix coverage across app foreground/background/terminated states, F-006 stale reminder suppression, preference/quiet-hours transitions, unread reconciliation, and invalid token removal.
7. Test manager deletion with missing, duplicate, extraneous, inactive, or non-supervisor selections; transactional intent failure; successful atomic commit; and post-commit FCM outage. Confirm the full `supervisor_handoffs` set is validated inside the closure transaction, request selections are not persisted, and ownership is never transferred automatically. FCM acceptance is not proof of receipt. Keep T044's HTTP path unwired and manager deletion disabled pending T047 target-environment operational-readiness evidence and separate explicit activation authorization/requirements. T048 review acceptance is recorded in [REVIEW-2026-12-02-F008-manager-deletion.md](../../docs/engineering/security/REVIEW-2026-12-02-F008-manager-deletion.md) for reviewed backend revision `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2`; this acceptance is not release/activation approval.
8. Confirm no push payload or logs contain chat bodies, grade details, media credentials/endpoints/room refs, or raw tokens; confirm all queries are recipient-scoped.

The paired migrations exist at `backend/migrations/000021_notification_system.up.sql` and `backend/migrations/000021_notification_system.down.sql`. On 2026-12-02, fresh-schema application, down-up rollback, and guard tests passed on disposable database `codex_f008_commit_verify_20261202` using `go test -count=1 -tags=integration ./tests/integration -run '^TestNotificationSystemMigration_'` (run from `backend/`). This focused command did not run the entire integration suite.

## T047 Operational Evidence (2026-11-29, local)

- Focused dispatcher backoff/parking and cleaner-retention unit/integration tests passed.
- The local API `/health` endpoint returned HTTP 200, and the local PostgreSQL container was up.
- The live `/metrics` endpoint returned HTTP 404 because `METRICS_TOKEN` was not configured in that process.
- Live dispatcher counters, parked work, and target-environment readiness are not established by this local evidence.
- T047 remains open. Manager deletion remains disabled.

## T056 Queue Prompt Handoff Verification

ADR-028 is accepted and authorizes T056 implementation; paired migration
000023 exists, and implementation is in progress. This remains a verification
checklist: no T056 verification or rollout gate is complete unless evidence is
recorded here. Before considering T056 complete, verify:

1. Transaction rollback and concurrent/retried mutations keep queue state,
   versioned immutable facts, precise source time, explicit empty prompt arrays,
   indexed source IDs, and next-soon invalidation atomic and idempotent. Verify
   reset invalidates the old occurrence in its first finalization transaction
   and creates no new occurrence until a later successful activation.
2. Queue tests cover each mutation that changes next, unchanged-next mutations,
   transition to no next, and a later transition back to the same student.
   Assert the prior occurrence stays invalidated and the later occurrence gets
   a fresh UUIDv5 identity.
3. Pin the current UUIDv5 URL namespace and exact
   `parentEventID + "|" + promptEventType + "|" + recipientID` bytes; validate
   `source_ref` remains `session` plus the session UUID, and targeted
   `queue.your_turn` / `queue.next_soon` names and payload fields are unchanged.
4. Prove direct indexed derived-ID resolution without outbox scans or F-008
   direct outbox/index access. Reject wrong parent, occurrence ordinal, type,
   recipient, entry, session, or recomputed derived ID. CHECK tests reject a
   missing/null/non-array versioned prompt list and SQL UNKNOWN while accepting
   valid v1 and legacy rows.
5. Test NO ACTION cleanup order: deleting a referenced outbox parent, recipient,
   or queue entry fails while an occurrence-index row remains; deleting
   dependent index rows first then referenced rows succeeds atomically. Verify
   rollback restores the complete reference set and no cascade occurs.
6. On projection, authenticate immutable source identity and create history
   for the original recipient even if the occurrence is stale for push.
   Evaluate volatile push eligibility separately at source registration, then
   recheck exact eligibility at token-registration wake, dispatch, and before
   every device attempt/retry. Verify source time—not replay/attempt time—
   anchors the approved 24-hour maximum. A stale authentic occurrence keeps
   history but cannot push; provider submission already in flight cannot be
   recalled.
7. Verify next-soon invalidation occurs only when the F-003 queue mutation
   makes the student cease to be next. Membership removal blocks an ineligible
   push but does not permanently invalidate the occurrence/history or mutate
   `invalidated_at`; each eligibility check uses current membership. Check
   ordinary preference only before first push and quiet hours before each
   device send. Confirm no
   database lock spans an FCM call and cover the unavoidable check-to-send race.
8. Legacy/unversioned and corrupt sources never produce inferred recipients or
   reconstructed facts; existing history/read state remains. Drill the rollout:
   quiesce old queue writers first, drain pending/parked/in-flight outbox work
   while the shared old dispatcher runs, stop/verify old F-008 push dispatchers
   after in-flight outcomes are recorded and before legacy suppression, then
   stop/verify all old queue writers/readers/dispatchers (including startup
   replay) before additive migration/deployment. Use deployment/traffic controls,
   not an assumed application flag. Include the shared dispatcher/WebSocket
   outage. Rollback retains additive schema/data and uses only a fully
   v1-compatible build; verify traffic and replay recovery.

### Focused Evidence (2026-12-03)

- Verified `9a9a786` adds paired migration 000023, `7ef3121` captures immutable
  queue prompt occurrences, and `2c13576` rechecks queue prompt eligibility
  before notification delivery.
- On disposable PostgreSQL, queue integration passed:
  `go test -tags=integration ./internal/queue -run 'TestOccurrence|TestPromptOccurrence|TestAutoOptOutInvalidates' -count=1`.
  Queue unit tests also passed. Auth device-token, external queue fixtures, and
  reliability/convergence focused PostgreSQL tests passed on disposable
  PostgreSQL.
- Focused notification PostgreSQL scenarios passed for token deletion during a
  provider call (acceptance and retry), invalid-token replacement,
  backoff/exhaustion, concurrent acceptance/replay, and final-gate preference.
  The exact notification test command is unavailable and is not inferred.
- `go test -short ./...` and focused Go lint passed. An independent reviewer
  accepted the code but did not run database tests.
- Limitation: an accepted push may repeat on a replacement token if the
  original token is deleted during the provider call. Delivery is at least
  once, not exactly once.
- These results do not complete T056: full repository gates, security and
  operational evidence, and rollout/drain remain open. No deployment is
  claimed. Run migration/database checks only against a disposable test
  database.

### Coordinator Verification (2026-12-03)

- Passed: backend `go test -short ./...`, `make test-contract`, and full `golangci-lint`.
- Passed: fresh migration to version 23 using the migrate CLI on disposable PostgreSQL.
- Failed: `make migrate-fresh` on Windows because of its Unix test command.
- Passed: gofmt verification on 41 changed Go files and Spectral.
- Passed: gitleaks found no leaks; PDF xref warnings were emitted.
- Passed: 11 Flutter logout tests and 81 notification tests; Flutter `flutter analyze` and Dart format.
- Not run: focused Android integration test; `Medium_Phone` failed to boot, and ADB/QEMU hung.
- Not tested: real FCM and iOS.
- Not run by user direction: full integration and coverage.
- These results do not close remaining full-suite, rollout, security, or operational gates. No deployment or activation is claimed.

### 2026-12-03 Continuation Verification

- From `backend/`, after applying the migration chain to an initially empty
  disposable PostgreSQL 16 database, this focused notification command passed:

  `go test -tags=integration ./internal/notifications -run '^(TestQuietSuppressionPreservesAcceptedDeviceAndTerminatesRetry|TestDispatcherPerDeviceTransitionsAndInvalidTokenDeletion|TestDispatcherPreferenceSuppressionIsTerminalAndNotReplayed|TestInvalidTokenReplacementPreservesFirstPreferenceVerdict|TestDispatchRecordsOutcomeWhenTokenDeletedDuringSend|TestQueueReplayRejectsMismatchedSessionReference|TestQueueReplayWaitsForConcurrentAcceptance|TestSourceSuppressionPreservesPriorAcceptedDevice|TestWakeQueueIntentChecksEligibility|TestCreateQueueHistorySuppressesStalePush)$' -count=1`

  The initial empty database lacked pgcrypto/base tables; migration setup was
  completed before the passing rerun.
- On a separate disposable PostgreSQL 16 database with migrations applied,
  this passed:

  `go test -tags=integration ./internal/notifications -run '^TestConcurrentDispatchersCanProcessAnotherIntentDuringSlowSend$' -count=1`

- No shared DB was used between these two PostgreSQL 16 runs. These focused
  cases do not prove the complete per-device/race matrix or the full T056
  regression matrix.
- Clean-code and test-guard self-review found no issues in the test-only
  change. Docs-guard self-review is recorded below.
- Delivery remains at least once, not exactly once. Manager deletion remains
  disabled.
- From `backend/`, passed: `go test -short ./...`, `make test-contract`, and
  `golangci-lint run ./...`.
- Focused disposable PostgreSQL 16 queue integration tests passed for resolver
  corruption/mismatches, occurrence reentry, unchanged-next, reset and mutation
  cases, concurrent Start occurrence (also repeated count=5), and notification
  delayed replay.
- `TestOccurrenceMigration` and
  `TestOccurrenceMigration_DownWaitsForConcurrentWriter` passed against
  disposable PostgreSQL.
- Gofmt on the three changed Go tests was clean; `git diff --check` passed.
- Independent Tech Lead review findings on parent corruption/affected rows,
  monotonicity, replay eligibility, and concurrent loser handling were fixed
  and re-reviewed.
- Remaining limits: full Go integration and combined coverage were not run;
  Android/iOS/real FCM and full Flutter integration/visual gates remain
  unverified; the focused tests do not prove concurrent next-soon mutation
  retries, per-device FCM races, query-plan performance, operational readiness,
  or rollout/drain.
- Delivery remains at least once, not exactly once. No deployment or activation
  is claimed.
- Docs-guard self-review (2026-12-03) verified the changed Spec-Kit evidence
  statements against current source-tree status, committed history, the exact
  test commands/results recorded in this continuation, and F-008
  acceptance/task statuses. The test commands were cross-checked against the
  recorded continuation, not rerun during this docs-only review. No API or
  WebSocket contract changed in this continuation, so OpenAPI/WebSocket
  surfaces were not modified. T056, T056.12, T030, T043, T044, T047, and
  T052-T055 remain open; T048 remains complete only for reviewed backend
  revision `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2`, not as release or
  activation approval. Manager deletion remains disabled; delivery is at
  least once, not exactly once.
