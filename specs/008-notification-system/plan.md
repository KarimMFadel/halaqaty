# Implementation Plan: F-008 Notification System

**Branch**: `008-notification-system` | **Date**: 2026-12-03 | **Spec**: [spec.md](spec.md)
**Input**: Approved feature specification and existing F-008 implementation, reconciled with ADR-028 and current repository source.

## Summary

F-008 owns recipient-scoped notification history, read/unread state, preferences, and background/closed-app FCM delivery. It consumes approved source transitions without taking over source state or outboxes. PostgreSQL remains the persistent authority; FCM acceptance is provider acceptance, not device receipt or user read.

For queue prompts, ADR-028's F-003-owned occurrence boundary is implemented. `backend/internal/queue/prompt_occurrence.go` exposes `Repository.ResolvePromptOccurrence` for authenticating immutable original facts and `Repository.PromptOccurrenceEligible` for checking volatile eligibility. The queue outbox projector in `backend/internal/queue/outbox.go` uses those methods for prompt projection; `backend/cmd/api/main.go` wires them into queue push wake/rechecks. F-008 must continue using only this boundary and must not directly read or mutate queue outbox/index storage.

Preserve the current queue event names and payload shapes, UUIDv5 URL namespace and exact UTF-8 input bytes `parentEventID + "|" + promptEventType + "|" + recipientID`, and `source_ref: session/<originating session UUID>`. F-003 owns captured immutable facts, index, invalidation, and source timestamp. Authenticated history creation is distinct from volatile push eligibility. Ordinary queue push expires at captured source time plus 24 hours, with no additional earlier T056 cutoff. A membership failure suppresses volatile push only; it does not invalidate the occurrence or history. Keep preference suppression terminal, quiet-hours suppression terminal, and delivery at-least-once. F-007 remains postponed: a grade tap marks read and does not navigate. Manager deletion stays disabled and is not authorized for activation.

## Technical Context

**Language/Version**: Go 1.26; Flutter/Dart as configured by the existing mobile project and CI
**Primary Dependencies**: Existing Go/pgx, Firebase Admin, Flutter/Firebase Auth; existing `firebase_messaging` integration
**Storage**: PostgreSQL only; existing paired golang-migrate history (F-008 migration 000021 and F-003 queue occurrence migration 000023 are present)
**Testing**: Go unit, contract, and PostgreSQL integration tests; Flutter unit/widget and platform/integration tests; migration checks
**Target Platform**: Go modular backend; Android, iOS, and web FCM clients
**Project Type**: Existing Go backend + Flutter mobile monorepo
**Performance Goals**: Constitution MVP target of 50 concurrent users and at most 10 simultaneous live sessions; history is paged and dispatcher work is bounded
**Constraints**: Keep source authorization in owning features; preserve API/WebSocket contracts; UTC API timestamps; 30-day visible history; quiet hours use the stored profile IANA timezone; no sensitive message/grade/media/token data in notification payloads or logs; no queue storage access from F-008; no delivery/receipt guarantee beyond at-least-once provider submission
**Scale/Scope**: Existing Halaqaty MVP; no new broker, service, or database

No unresolved technical-context clarification is required for this plan. Verification and rollout evidence remain outstanding where stated below.

## Constitution Check

*Gate before Phase 0 / re-check after Phase 1 design*

- **Spec-first and approved scope**: PASS — approved F-008 spec and product status exist; ADR-028 authorizes T056 implementation within its scope, not release or verification approval.
- **Approved stack and persistent authority**: PASS — existing Go/Flutter/PostgreSQL/FCM architecture; no new dependency, service, or store is proposed.
- **Security and authorization**: PASS by design — recipient identity and source authorization remain owner-bound; F-008 uses the narrow F-003 resolver/eligibility API and does not access queue storage directly.
- **Migrations and source ownership**: PASS by design — no migration or database operation is part of this planning run; existing migrations remain paired and immutable. No new schema is proposed.
- **Test-first and quality gates**: PENDING evidence — tasks remain authoritative; incomplete T056 verification, full test matrix, full repository gates, and target-environment evidence are not treated as complete.
- **Manager deletion**: PASS by scope constraint — HTTP path remains unwired and deletion remains disabled pending T047 operational evidence and separate explicit activation authorization. Existing T048 review acceptance is not release approval.
- **MVP restraint**: PASS — reuse existing repository, outbox, realtime, and dispatcher boundaries; no generic event bus or new delivery framework.

No constitutional violation requires a complexity exception. The T056 verification, security, operational-readiness, and coordinated deployment/rollback gates remain open; this plan does not mark them passed.

## Phase 0 and Phase 1 Decisions

See [research.md](research.md), [data-model.md](data-model.md), [quickstart.md](quickstart.md), the existing [service contract](contracts/service.md), [realtime contract](contracts/realtime.md), and [source handoff map](contracts/source-handoffs.md). The source-handoff map is corrected to describe the implemented F-003 API. No new external REST or WebSocket interface is introduced, so no additional contract file or canonical wire-shape change is planned.

- F-008 notification history/read behavior and durable push intents remain independent of provider outcomes. Preference OFF and quiet-hours suppression do not delete history or clear unread state; terminal suppression is not replayed.
- The F-003 queue projector resolves captured prompt identity and original facts through `ResolvePromptOccurrence`; it separately checks volatile eligibility. F-008 creation preserves original-recipient history even if push is suppressed.
- Queue eligibility is rechecked through F-003 at token-registration wake, dispatch, and immediately before each device attempt, including retries. Quiet hours are checked immediately before each individual send; ordinary preference is evaluated before the first push only. These are source/design expectations; the complete matrix and edge-case evidence remain pending.
- Preserve the original UUIDv5 source identity, session `source_ref`, and existing targeted queue WebSocket event names/payload shapes. Do not infer recipients or backfill legacy/corrupt occurrences.
- Captured F-003 source time anchors the ordinary queue push deadline at no later than `source_event_at + 24 hours`; there is no additional earlier T056 cutoff. Replay, token registration, and retries do not reset expiry.
- A current membership failure is volatile push suppression, not permanent occurrence invalidation or history deletion. Only F-003's transactional cease-to-be-next transition invalidates a `queue.next_soon` occurrence.
- Keep manager deletion disabled and the endpoint unwired. T047 operational evidence and separate activation authorization remain prerequisites; neither FCM acceptance nor this plan is authorization.
- Keep F-007 postponed: grade taps only mark the notification read, without navigation.

## Current Implementation and Reconciliation

Repository source inspection confirms the narrow F-003 handoff exists and is consumed:

- `backend/internal/queue/prompt_occurrence.go` defines `ResolvePromptOccurrence` and `PromptOccurrenceEligible`. The resolver authenticates the indexed ID against immutable facts, validates the derived identity, and returns source time/session facts. Eligibility checks the active session, current membership, and event-specific queue state.
- `backend/internal/queue/outbox.go` resolves each captured prompt through that API during projection, checks eligibility separately, and creates the notification with original recipient, source ID, session reference, and captured source time. An ineligible but authentic occurrence suppresses push while retaining the notification/history projection.
- `backend/cmd/api/main.go` wires the same API into the notification dispatcher. `backend/internal/notifications/queue_wake.go` rechecks held queue intents after token registration; the dispatcher rechecks queue eligibility on dispatch/retry and before each queue device attempt.
- No F-008 direct queue outbox/index read or mutation is part of the described integration.

The current mismatch was in planning artifacts, not the approved architecture: `contracts/source-handoffs.md` called the implemented resolver and eligibility boundary “proposed.” The plan setup recopied its template over the existing plan before generation; this plan restores the concrete design and the source-handoff contract now says implemented. Do not silently interpret these as new API or schema proposals.

## Project Structure

### Documentation (this feature)

```text
specs/008-notification-system/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── realtime.md
│   ├── service.md
│   └── source-handoffs.md
└── tasks.md                 # Existing; not changed by this plan
```

### Source Code (repository root)

```text
backend/
├── cmd/api/                         # API wiring and queue eligibility callback
├── internal/queue/                  # F-003 occurrence capture/resolver/projector
├── internal/notifications/          # F-008 history, preferences, dispatch, and wake
├── internal/auth/                   # F-001 device-token ownership
└── migrations/                      # Existing paired migrations; no new migration here
mobile/
└── lib/features/notifications/      # Existing notification client and presentation
```

**Structure Decision**: Extend existing Go modular-monolith and Flutter feature-first areas. Queue source truth stays in F-003; notification history, preferences, and FCM policy stay in F-008; device-token lifecycle stays at the F-001 boundary. Existing external contracts are retained unchanged.

## Verification and Rollout Status

T056 is not complete: the parent task and remaining implementation/verification subtasks are open in the existing `tasks.md`, which this planning run does not modify; T056.1 is checked. Focused historical test notes are partial evidence only; they do not establish the full T056 regression matrix or release gates. The acceptance checks in [quickstart.md](quickstart.md) remain pending/not evidenced unless their required current evidence is recorded by the owning task.

Full repository quality gates, full source-mutation/replay/per-device/race coverage, target-environment operational/security evidence, and coordinated deployment/drain/rollback evidence are not marked passed by this plan. No tests, database operations, migrations, deployment, or activation were performed as part of this planning work.

## Complexity Tracking

No constitution violations. Per-device attempt records and narrow source-owned handoffs are existing approved design boundaries; this plan adds no generalized delivery abstraction.
