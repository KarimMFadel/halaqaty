# F-008 Quickstart and Verification

F-008 owns recipient-scoped notification history, read state, preferences, and background/closed-app FCM delivery. F-003 owns queue prompt facts and eligibility; F-008 must use `Repository.ResolvePromptOccurrence` and `Repository.PromptOccurrenceEligible`, not queue storage directly. F-007 remains postponed: a grade tap marks read and does not navigate.

Manager deletion remains disabled and its HTTP path unwired. T047 target-environment readiness and separate activation authorization are outstanding. T048 acceptance in [REVIEW-2026-12-02-F008-manager-deletion.md](../../docs/engineering/security/REVIEW-2026-12-02-F008-manager-deletion.md) applies only to reviewed backend revision `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2`; it is not release or activation approval. FCM acceptance is not proof of device receipt.

## Run and release checks

1. Read `plan.md`, `data-model.md`, `contracts/service.md`, ADR-027, ADR-028, and the source-specific handoff notes. Set `SPECIFY_FEATURE_DIRECTORY=specs/008-notification-system` when running Spec-Kit scripts.
2. Run migration and database checks only on a fresh disposable PostgreSQL database. Never run `migrate-fresh` on valued data.
3. From `backend/`, run the applicable unit, contract, integration, coverage, lint, and format gates. From `mobile/`, run Flutter tests, integration and visual suites, analyze, and Dart format. Follow `AGENTS.md` and the local environment runbooks; record unavailable gates as untested, not passed.
4. Verify the event/recipient matrix, preference and quiet-hours behavior, stale F-006 reminder suppression, unread reconciliation, invalid-token removal, and that payloads/logs exclude chat bodies, grade details, media credentials/endpoints/room refs, and raw tokens. Confirm queries remain recipient-scoped.
5. Keep the manager-deletion route unwired and disabled until T047 readiness and separate activation authorization are complete. Validate the full supervisor-handoff set and transaction behavior before any future activation.

## Current continuation verification (2026-12-03)

1. **Backend:** From `backend/`, full `make coverage` passed on a fresh disposable PostgreSQL 16 database with 80.55% aggregate `backend/internal/` coverage, including unit, contract, integration, and performance packages; `golangci-lint run ./...` passed.
2. **Formatting:** Repository-wide `gofmt -l .` failed because 22 pre-existing unformatted files are outside current changes. The changed contract test is gofmt-clean.
3. **Opt-out contract:** One existing contract test initially failed because its post-opt-out no-extra-frames assertion contradicted the accepted `queue.next_soon` replacement prompt. The test now asserts the targeted event for the replacement student and passed `go test -count=3 -tags=contract ./tests/contract -run '^TestRecitationQueueOptOut_TargetedManagerEventDelivery$'`.
4. **Flutter:** `flutter test test --no-pub --reporter compact` passed 820 tests; `flutter analyze --no-pub` and Dart format passed (`dart format --set-exit-if-changed .`: 216 files, 0 changes).
5. **Android/device:** On emulator `emulator-5554`, `flutter test integration_test/notification_history_flow_test.dart -d emulator-5554 --reporter compact` passed 2 tests using fake repository/realtime fixtures; this does not test real OS-level FCM. Full Flutter integration and visual suites remain unrun, localhost:8080 API health timed out, and real FCM/iOS delivery remain untested.
6. **Migrations:** Fresh disposable PostgreSQL migrations reached v23; migration integration tests passed.
7. **Additional checks:** Docker Spectral runbook lint passed; local `make api-lint` could not start because Spectral is absent. Redacted gitleaks returned no leaks but reported PDF xref warnings; `git diff --check` passed.
8. **Traceability:** Source traceability compared F-008 queue-notification requirements/source-handoffs with F-003 canonical/feature-local wire contracts and code; event names and payload shapes remain unchanged.
9. **Operational state:** Manager deletion remains unwired/disabled; no deployment, activation, or rollout drill occurred. Delivery remains at-least-once.
10. **Database isolation:** The disposable coverage DB container was removed; the shared `halaqaty` DB was not used.

T052 remains open because the repository-wide format gate found 22 pre-existing unformatted files. T053 remains open because full Flutter integration and visual suites, real FCM, and iOS delivery were not verified. T054 is complete for the checks above. T055 is complete as a documentation check only; no rollout drill, deployment, or activation is claimed. T047 remains open.

T030 is complete based on `notification_fcm_controller_test.dart` covering foreground messages, `onMessageOpenedApp` taps, `getInitialMessage` cold starts, and the background handler, plus the Flutter and Android test results above. These tests do not establish real FCM or iOS device delivery. T043 is complete as a guard: manager deletion remains unwired/disabled while T047 and release gates are incomplete. T044 and T047 remain open. T048 remains scoped to the reviewed revision above. T056, T056.10, T056.11, and T056.12 remain open; T056.10's full regression matrix and complete per-device/check-to-send race evidence are not established, so T056.11's dependency and acceptance remain open despite recorded guard and targeted-check evidence. T056.1 remains checked. Do not treat T056 as complete without the full matrix and rollout/drain evidence.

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
