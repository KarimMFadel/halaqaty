# Implementation Plan: F-008 Notification System

**Branch**: `008-notification-system` | **Date**: 2026-10-17 | **Spec**: [spec.md](spec.md)

## Summary

Implement one recipient-scoped notification history record per approved source event and recipient, with durable idempotent push work, global event preferences, quiet-hours gating, read state, and an authoritative unread count. PostgreSQL remains authoritative. Existing feature transitions and eligibility remain owned by F-001–F-007; F-008 adds narrow durable handoffs and uses FCM only for background/closed-app projections. Manager deletion must atomically persist required member history and delivery intents with archive and closure.

## Technical Context

**Language/Version**: Go 1.26; Dart/Flutter 3.47.4 (repo currently targets CI Flutter 3.44.0)  
**Primary Dependencies**: pgx, existing Firebase Admin Go SDK, Firebase Auth client; add `firebase_messaging` per ADR-027 and lock compatible platform versions  
**Storage**: PostgreSQL only; paired golang-migrate migrations  
**Testing**: Go unit, contract, integration, migration-up/down; Flutter unit/widget and platform/integration flows  
**Target Platform**: Go modular monolith; Android, iOS, and web FCM clients  
**Project Type**: Existing backend + mobile monorepo  
**Performance Goals**: Match MVP scale in constitution (50 concurrent users, ≤10 simultaneous live sessions); page history and bound dispatcher batches  
**Constraints**: FCM acceptance is not receipt; source eligibility rechecked; UTC API timestamps; no message-body/grade/private content in lock-screen payloads; 30-day display retention; user profile IANA timezone governs quiet hours; deletion requires transactional durable intent  
**Scale/Scope**: Existing Halaqaty MVP; no new broker, Redis, or standalone service

## Constitution Check

- Spec-first: approved F-008 scope exists and all seven lifecycle phases are being followed. PASS.
- PostgreSQL-only persistent state, Go/Flutter stack, FCM: preserved. PASS.
- New library/platform integration requires ADR: ADR-027 authorizes Firebase Messaging dependency/platform setup. PASS after ADR approval within this plan.
- AuthZ from source membership and authenticated user identity; payload privacy and no media secrets: preserved. PASS.
- Paired migrations and tests: required; no applied migration edits. PASS.
- Test-first and CI gates: required in tasks. PASS.
- MVP restraint: no generic broker, no new service, no duplicate source event owner. PASS.

## Phase 0 and 1 Decisions

See [research.md](research.md), [data-model.md](data-model.md), [contracts/](contracts/), [quickstart.md](quickstart.md), and [ADR-027](../../docs/engineering/architecture/adr/ADR-027-notification-history-and-fcm-delivery.md).

- Reconcile the existing architecture sketches with implementation reality: device-token registration is documented but not implemented; migration 000021 provides it under the F-001 auth boundary.
- Use `notifications` as both recipient history/idempotency ledger and durable delivery state; keep one row per logical notification and per-device attempt rows only for device-level outcomes.
- Use source-event ID + recipient + notification type uniqueness. Source transitions create the durable F-008 row in their own transaction or through the existing source-owned outbox; F-008 does not take ownership of queue/chat outboxes.
- Persist only approved generic content, typed source reference, timestamps, read state, preference override marker, and bounded dispatch state. Fetch authorized detail from source feature on open.
- Check recipient/source eligibility at creation and recheck volatile eligibility at dispatch, especially F-006 occurrence/revision eligibility and circle membership.
- Preference OFF is checked for foreground alert presentation and immediately before first push attempt; history/unread stays. Once suppressed, that occurrence is terminal and re-enabling does not replay it. Quiet hours use the profile IANA timezone, suppress push and F-008 foreground alert sound, and preserve history/unread and foreground in-app history; a quiet-hours-suppressed push is dropped for that occurrence.
- F-008 owns realtime notification-history invalidation/update using the existing authenticated user-targeted hub. The in-app unread count is exact and server-authoritative. Where app-icon badges are supported by the platform and launcher and enabled in user settings, synchronize the native badge to that exact authoritative unread count after successful read-state/count updates and on reconciliation. Do not derive badge counts from push delivery or receipt; unsupported or disabled native badges fall back to the exact in-app count.
- Under FR-014, required manager-deletion notices bypass ordinary circle-archive preference, remain subject to quiet hours, and must be transactionally durable before deletion/archive commits. Validate the complete request-only `supervisor_handoffs` set inside the closure transaction; do not persist selections or transfer ownership automatically. Post-commit FCM failure retries and does not roll back closure; FCM acceptance is not evidence of handset receipt. For this named F-008 scope only, Karim's personal manual security review is replaced by the documented independent final attack/security re-review. T048 review acceptance is recorded in [REVIEW-2026-12-02-F008-manager-deletion.md](../../docs/engineering/security/REVIEW-2026-12-02-F008-manager-deletion.md) for reviewed backend revision `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2`. This acceptance is not release/activation approval. T044's manager-deletion HTTP path remains unwired. Manager deletion remains disabled pending T047 target-environment operational-readiness evidence and a separate explicit activation authorization/requirements; activation remains a separate explicit Karim-controlled release action.
- When no token exists, retain the intent pending registration. Ordinary events expire after 24 hours from source event; required manager-deletion push expires after 30 days. Apply earlier source-validity cutoffs only where already approved. Recheck current preference, quiet hours, and source eligibility at registration and immediately before dispatch. For F-006, each reminder expires when the next closer configured offset becomes due; the final offset expires at occurrence start.
- F-002 owns authorized named-invitation sends and their recipient-scoped transactional notification projection. F-008 consumes the committed projection to create history and apply approved delivery channels; it does not own the invitation transition or infer an event from code sharing or joining. T023 remains limited to the approved handoff under F-002's source authorization.
- A grade-notification tap marks that notice read only and does not navigate while F-007 is postponed. A circle-invitation tap opens authenticated My Invitations, where the server response determines the invitation shown; notification-provided data does not select it.

## Project Structure

```text
backend/
  cmd/api/                         routes and wiring
  internal/notifications/          repository, policy, dispatcher, handlers
  internal/auth/                   FCM token registration and closure cleanup
  internal/{chat,queue,sessions,scheduling,circles,grades}/ source handoff seams only
  migrations/000021_notification_system.up.sql
  migrations/000021_notification_system.down.sql
  tests/contract/ and integration tests in owning packages
mobile/lib/features/notifications/ API, providers, history/settings screens, FCM routing
mobile/test/                       unit/widget coverage
mobile/integration_test/           end-to-end notification journeys
specs/008-notification-system/      this plan and contracts
```

**Structure Decision**: Extend the existing Go modular monolith and Flutter feature-first layout. Reuse auth, realtime, source repositories/outboxes, scheduling eligibility, route/deep-link patterns, logging, and migration/test conventions. No new service or event bus.

## Rollout and Safety

1. Add schema/contracts and source handoffs; deploy backend with dispatcher and token persistence while manager deletion remains disabled.
2. Add mobile permission/token lifecycle, history/settings, and deep-link reconciliation.
3. Verify source event coverage, retry/parking operations, retention, quiet-time behavior, invalid-token cleanup, and deletion transaction rollback/readiness in the target environment.
4. Keep T044's manager-deletion HTTP path unwired and manager deletion disabled pending T047 target-environment operational-readiness evidence and separate explicit activation authorization/requirements. T048 review acceptance is recorded in [REVIEW-2026-12-02-F008-manager-deletion.md](../../docs/engineering/security/REVIEW-2026-12-02-F008-manager-deletion.md) for reviewed backend revision `0ea34ea9251b77f7c55d07329f4d7ca7fd15c7f2`. This acceptance is not release/activation approval. A separate explicit Karim-controlled release action is required for activation; do not treat FCM acceptance as proof of receipt.

## Complexity Tracking

No constitution violations. Per-device attempt records are justified by users having multiple devices and independent invalid tokens/partial FCM outcomes; no generalized delivery framework is introduced.

## F-003/F-008 T056 — immutable queue prompt handoff

The approved 2026-12-02 behavior is designed jointly in [F-003 plan](../003-recitation-queue-system/plan.md), [F-003 data model](../003-recitation-queue-system/data-model.md), and [ADR-028](../../docs/engineering/architecture/adr/ADR-028-f003-queue-prompt-occurrence-handoff.md). This supplements only the F-003 queue source handoff and F-008 queue-notification projection; it does not change T043–T048, quiet-hours behavior, history/read state, other notification sources, or F-007.

- F-003 persists the exact prompt facts and immutable source time with its existing serialized outbox mutation, plus an F-003-owned PK lookup from derived UUID to outbox occurrence. Reset uses two transactions: first finalize and invalidate the old occurrence without creating a new one; create a new occurrence only on a later successful activation. F-008 consumes the narrow resolver and never directly reads or mutates queue outbox/index tables.
- Preserve the current UUIDv5 namespace URL and input bytes `parentEventID + "|" + promptEventType + "|" + recipientID`; retain `source_ref` type `session` and the session UUID. Use captured source time for the approved 24-hour ordinary push ceiling; do not extend it on replay or retry.
- Authenticate the immutable source facts and original recipient separately from volatile push eligibility. On source projection, create history for the authenticated original recipient even if the occurrence is stale for push; never infer a recipient or reconstruct facts from mutable queue state. Evaluate exact volatile eligibility separately at source/notification registration, then recheck it at token-registration wake, dispatch, and immediately before each individual device attempt (including retries). F-008 verifies `source_ref` against the returned session ID and checks current session, active membership, and event-specific queue state. A stale but authentic occurrence retains history/read state but cannot push while ineligible.
- Karim approved the source-time 24-hour cutoff; no earlier queue-source cutoff applies. A `queue.next_soon` occurrence is permanently invalidated only when the F-003 queue mutation makes its student cease to be next. External F-002 membership loss does not set `invalidated_at`, permanently invalidate history, or require a cross-feature mutation hook. A failed membership check follows existing F-008 push-suppression behavior without changing occurrence validity or history. T056 adds no separate membership-removal/rejoin policy.
- The current dispatcher rechecks volatile eligibility once per claimed intent for selected source types and does not include queue types; F-008 must wire the queue check at token-registration wake, dispatch, and before each device send rather than rely on a claim-level result. Keep ordinary preference checked only before the first push and quiet hours checked before every device send. Release database locks before FCM network calls; eligibility can change after the final check, and an in-flight send cannot be recalled. Do not add a media-presence requirement to F-008 delivery; F-005's WebSocket topic subscription retains its existing presence authorization.
- Deploy only as a coordinated backend writer/reader change. First quiesce old queue mutations using deployment/traffic controls without assuming an application flag; keep the old shared dispatcher running while pending, parked, and in-flight queue outbox work drains. Then quiesce the old F-008 push dispatcher, record completion of in-flight FCM calls, and stop/verify all its processes before legacy-source push suppression. After the queue drain, stop/verify all old queue writers/readers/dispatchers, including startup replay, before applying the additive migration and deploying v1-aware builds everywhere. Resume queue traffic only after old processes are absent and the new deployment is ready. The shared dispatcher pause delays all queue WebSocket projection/replay; no prompt-only switch exists. Keep additive schema/data on rollback and never restore a pre-v1 writer/reader.

The focused verification matrix and deployment/rollback drill are specified in the F-003 plan and F-008 quickstart. This planning run made no database connections, ran no database operations, and applied no migrations.
