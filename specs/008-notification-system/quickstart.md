# F-008 Quickstart and Verification

The notification foundation, recipient history, preferences, and lifecycle parts are implemented; manager-deletion HTTP activation and the T047/T048 gates remain pending. Use these checks after the corresponding tasks land; they do not replace full repository gates in `AGENTS.md`.

1. Read `plan.md`, `data-model.md`, `contracts/service.md`, ADR-027, and source-specific handoff notes before implementation.
2. Set `SPECIFY_FEATURE_DIRECTORY=specs/008-notification-system` in the current PowerShell process for Spec-Kit scripts.
3. Apply migration 000021 to a fresh PostgreSQL database, verify down/up rollback behavior, and test account closure cleanup. Never use `migrate-fresh` on valued data.
4. Run focused Go package tests for each changed domain, then unfiltered backend unit and contract suites. Run integration and combined coverage only with configured PostgreSQL per `DEVELOPMENT.md`.
5. Run Flutter format, analyze, widget/unit, integration, and visual suites using the local runbooks; record unavailable device/backend gates as blocked, not passed.
6. Verify OpenAPI and WebSocket contracts, notification matrix coverage across app foreground/background/terminated states, F-006 stale reminder suppression, preference/quiet-hours transitions, unread reconciliation, and invalid token removal.
7. Test manager deletion with no/missing supervisor, transactional intent failure, successful atomic commit, and post-commit FCM outage. Keep the route disabled until operational readiness evidence and Karim's required security review.
8. Confirm no push payload or logs contain chat bodies, grade details, media credentials/endpoints/room refs, or raw tokens; confirm all queries are recipient-scoped.

The paired migrations exist at `backend/migrations/000021_notification_system.up.sql` and `backend/migrations/000021_notification_system.down.sql`; fresh-schema application and down/up rollback verification remain open because no evidence is established that they passed.

## T047 Operational Evidence (2026-11-29, local)

- Focused dispatcher backoff/parking and cleaner-retention unit/integration tests passed.
- The local API `/health` endpoint returned HTTP 200, and the local PostgreSQL container was up.
- The live `/metrics` endpoint returned HTTP 404 because `METRICS_TOKEN` was not configured in that process.
- Live dispatcher counters, parked work, and target-environment readiness are not established by this local evidence.
- T047 remains open. Manager deletion remains disabled.
