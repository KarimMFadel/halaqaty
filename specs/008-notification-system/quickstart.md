# F-008 Quickstart and Verification

F-008 owns recipient-scoped notification history, read state, preferences, and background/closed-app FCM delivery. F-003 owns queue prompt facts and eligibility; F-008 must use `Repository.ResolvePromptOccurrence` and `Repository.PromptOccurrenceEligible`, not queue storage directly. F-007 remains postponed: a grade tap marks read and does not navigate.

Manager deletion remains disabled and its HTTP path unwired. T047 target-environment readiness and separate activation authorization are outstanding. Current T048 acceptance is in [REVIEW-2026-12-03-F008-manager-deletion.md](../../docs/engineering/security/REVIEW-2026-12-03-F008-manager-deletion.md) for reviewed backend revision `d1bdea8a7b86a148102ec268459dc90e192f9bb5`, accepting the named T044/T048 security scope; [REVIEW-2026-12-02-F008-manager-deletion.md](../../docs/engineering/security/REVIEW-2026-12-02-F008-manager-deletion.md) is historical only for reviewed backend revision `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2`. Neither acceptance replaces T047 operational readiness, route activation, or release approval. FCM acceptance is not proof of device receipt.

## Run and release checks

1. Read `plan.md`, `data-model.md`, `contracts/service.md`, ADR-027, ADR-028, and the source-specific handoff notes. Set `SPECIFY_FEATURE_DIRECTORY=specs/008-notification-system` when running Spec-Kit scripts.
2. Run migration and database checks only on a fresh disposable PostgreSQL database. Never run `migrate-fresh` on valued data.
3. From `backend/`, run the applicable unit, contract, integration, coverage, lint, and format gates. From `mobile/`, run Flutter tests, integration and visual suites, analyze, and Dart format. Follow `AGENTS.md` and the local environment runbooks; record unavailable gates as untested, not passed.
4. Verify the event/recipient matrix, preference and quiet-hours behavior, stale F-006 reminder suppression, unread reconciliation, invalid-token removal, and that payloads/logs exclude chat bodies, grade details, media credentials/endpoints/room refs, and raw tokens. Confirm queries remain recipient-scoped.
5. Keep the manager-deletion route unwired and disabled until T047 readiness and separate activation authorization are complete. Validate the full supervisor-handoff set and transaction behavior before any future activation.

## Current continuation verification (2026-12-03)

1. **Backend:** From `backend/`, `go test -short ./...` passed; `make coverage` passed against a fresh disposable PostgreSQL 16 DB with 80.64% combined `backend/internal/` coverage, including contract and integration/performance packages; `golangci-lint run ./...` passed.
2. **Formatting:** Repository-wide `gofmt -l .` returned no files.
3. **Migrations/database isolation:** Fresh disposable PostgreSQL migrations and migration integration checks passed through v23. The disposable container was removed after verification; the shared `halaqaty` DB was not used.
4. **Flutter:** The full unit/widget suite passed 820 tests with `flutter test test --no-pub --reporter compact`; `flutter analyze --no-pub` passed; Dart formatting passed.
5. **Android/device:** On emulator `emulator-5554`, `flutter test integration_test/notification_history_flow_test.dart -d emulator-5554 --reporter compact` passed 2 focused tests using fake repository/realtime fixtures. This does not test OS-level FCM or real device delivery.
6. **Remaining Flutter gates:** Android full functional integration/visual suites and real-FCM gates remain unrun. localhost:8080 API health is unavailable. iOS native/device delivery is deferred, not validated, and is not an Android validation blocker; see [Platform Testing Limitations](../../docs/engineering/development/PLATFORM_TESTING_LIMITATIONS.md).
7. **Manager deletion implementation/review:** The dormant `DeleteManagerMe` handler parses the documented request but is not registered. `CloseManagerAccount` in `backend/internal/auth/manager_deletion.go` validates the full selected set before projections/mutations, rejects missing/nil arrays, accepts explicit `[]` only for a currently eligible manager with no owned active circles, and commits closure, circle archive, member notices, and session revocation atomically. Selections are neither persisted nor ownership-transferred; activation remains disabled.
8. **Manager deletion tests/review:** `backend/internal/auth/handler_test.go` has `TestDeleteManagerMeRequiresExplicitHandoffRequest` covering missing/null/invalid/explicit-empty/exact UUID request shapes. `backend/internal/auth/session_repository_integration_test.go` has atomic-notice, full-handoff-validation, no-owned-circles-role, rollback, and locking coverage. The 2026-12-03 independent review [`docs/engineering/security/REVIEW-2026-12-03-F008-manager-deletion.md`](../../docs/engineering/security/REVIEW-2026-12-03-F008-manager-deletion.md) is the current acceptance for the named T044/T048 security scope at reviewed backend revision `d1bdea8a7b86a148102ec268459dc90e192f9bb5`. The 2026-12-02 review [`docs/engineering/security/REVIEW-2026-12-02-F008-manager-deletion.md`](../../docs/engineering/security/REVIEW-2026-12-02-F008-manager-deletion.md) is historical only for reviewed backend revision `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2`. Both T044 HTTP activation and T047 operational readiness remain outstanding, and separate activation and release approval are still required.
9. **Operational state:** T047 remains open because target-environment operational readiness is not demonstrated. T052 is complete, T053 remains open for Android full functional/visual and real-FCM gates, and T054/T055 remain complete as recorded in `tasks.md`.
10. **Rollout state:** No rollout, deployment, or activation occurred. Manager deletion remains disabled, and notification delivery remains at least once.
11. **Contract/traceability evidence:** Docker Spectral runbook lint passed. Local `make api-lint` could not start because Spectral is absent. Redacted gitleaks returned no leaks with PDF xref warnings, and `git diff --check` passed. Source traceability compared F-008 queue-notification requirements/source-handoffs with F-003 canonical and feature-local wire contracts; event names and payload shapes remain unchanged.
12. **Opt-out contract evidence:** An existing contract test initially contradicted the accepted replacement `queue.next_soon` prompt after opt-out. It now asserts targeted replacement delivery and passed `go test -count=3 -tags=contract ./tests/contract -run '^TestRecitationQueueOptOut_TargetedManagerEventDelivery$'`.

T030 remains complete: Flutter unit/widget and Android emulator evidence passed; iOS native/device delivery is deferred and not validated, and is not an Android gate. T043 remains complete as a disabled/dormant guard. T044 is complete for implementation, tests, and dormant implementation/review only; route activation remains prohibited. T047 remains open. T048 current acceptance is the 2026-12-03 independent review at exact backend revision `d1bdea8a7b86a148102ec268459dc90e192f9bb5`; the 2026-12-02 review applies only to historical backend revision `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2`. T048's current acceptance does not substitute for T047, activation, rollout, or release approval.

## T056 queue-prompt matrix — remaining actions

Record evidence against each owning subtask in `tasks.md`; implementation presence or focused tests alone do not close the matrix.

1. Verify mutation rollback, concurrency/retry atomicity, source-time capture, explicit empty prompt arrays, indexed identities, and monotonic invalidation. Verify reset invalidates the old occurrence in its first transaction and creates a replacement only after later successful activation.
2. Cover every mutation that changes next, unchanged-next, transition to no next, and re-entry by the same student; assert fresh UUIDv5 identity on re-entry and no reuse of invalidated occurrences.
3. Pin the UUIDv5 URL namespace and exact UTF-8 bytes `parentEventID + "|" + promptEventType + "|" + recipientID`; verify the session `source_ref` and unchanged targeted `queue.your_turn`/`queue.next_soon` names and payload fields.
4. Verify direct indexed resolution and reject wrong parent, ordinal, type, recipient, entry, session, and derived ID. Test versioned prompt-list CHECK failures (missing, NULL, non-array, SQL UNKNOWN) and valid v1/legacy rows.
5. Verify NO ACTION cleanup ordering and rollback: referenced rows cannot be deleted while index rows remain; index-first cleanup succeeds atomically and rollback restores references.
6. Verify original-recipient history is retained independently of volatile push eligibility; source time anchors the 24-hour ceiling across replay/retry; eligibility is rechecked at projection, token wake, dispatch, and every device attempt.
7. Verify membership loss suppresses push without invalidating history/occurrence; ordinary preference is checked once, quiet hours before every send, no DB lock spans FCM, and the check-to-send race is covered.
8. Verify legacy/corrupt sources never infer recipients or facts and preserve existing history/read state. Then perform and record the coordinated rollout/drain below; T056 and T056.12 stay open until the complete matrix and rollout evidence exist.

## Required rollout and rollback drill — not performed

1. Quiesce old queue writers using deployment/traffic controls. Keep the shared old dispatcher running while pending, parked/replayable, and in-flight outbox work drains to zero.
2. Quiesce and fence the old F-008 dispatcher; record and finish in-flight FCM outcomes. Stop and verify every old F-008 process before enabling legacy-source push suppression.
3. Stop and verify all old queue writers, readers, and dispatchers, including startup replay; prove none can restart. Include the shared dispatcher/WebSocket outage scenario.
4. Apply only the additive forward-compatible migration and deploy a fully v1-aware/compatible backend set. Resume queue traffic only after all old processes are absent.
5. For rollback, retain additive schema, facts, index, and history; use only a known-compatible v1 build. Never run a down migration or restore pre-v1 readers/writers. Verify traffic and replay recovery, and record the drill and results.

No rollout, deployment, or activation has been performed.
