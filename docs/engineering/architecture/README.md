# Architecture Documentation

System design, database schema, technical decisions, and architectural decision records (ADRs).

## Key Documents

- [`ARCHITECTURE.md`](ARCHITECTURE.md) — Technical architecture, system overview, database schema, security model
- [`adr/`](adr/) — Architecture Decision Records (one markdown file per decision, `ADR-NNN-title.md`)

---

## Architecture Decision Records (ADRs)

The `adr/` subdirectory records the key architectural decisions made for Halaqaty. Each ADR documents the context, the decision, and the alternatives considered.

**Format:** `ADR-NNN-title.md` (inside `adr/`)
**Status values:** `Proposed` | `Accepted` | `Deprecated` | `Superseded by ADR-NNN`

### Index

| ADR | Title | Status | Date |
|---|---|---|---|
| [ADR-001](adr/ADR-001-modular-monolith.md) | Modular Monolith Architecture for MVP | Accepted | 2026-04-26 |
| [ADR-002](adr/ADR-002-go-framework.md) | Go Web Framework — Echo v4 | Superseded by ADR-031 | 2026-04-26 |
| [ADR-003](adr/ADR-003-flutter-state-management.md) | Flutter State Management — Riverpod 2.x | Accepted | 2026-04-26 |
| [ADR-004](adr/ADR-004-auth-boundary.md) | Authentication and Authorization Boundary | Accepted | 2026-04-26 |
| [ADR-005](adr/ADR-005-feature-flags.md) | Feature Flag Strategy | Accepted | 2026-04-26 |
| [ADR-006](adr/ADR-006-db-migrations.md) | Database Migration Tool — golang-migrate | Accepted | 2026-04-26 |
| [ADR-007](adr/ADR-007-monorepo-structure.md) | Monorepo Structure and CI Strategy | Accepted | 2026-04-26 |
| [ADR-008](adr/ADR-008-webrtc-solution.md) | WebRTC Solution for Live Audio Sessions — LiveKit | Accepted | 2026-07-25 |
| [ADR-009](adr/ADR-009-firebase-device-sessions.md) | Firebase Identity and Backend Device Sessions | Accepted | 2026-07-31 |
| [ADR-010](adr/ADR-010-circle-role-management.md) | Multi-Teacher Circle Role Management | Accepted | 2026-07-31 |
| [ADR-011](adr/ADR-011-circle-retirement.md) | Circle Retirement Uses Archive-Only Semantics | Accepted | 2026-08-07 |
| [ADR-012](adr/ADR-012-audit-logging-persistence.md) | Circle Audit Events Use Structured Application Logs | Accepted | 2026-08-07 |
| [ADR-013](adr/ADR-013-recitation-grade-scale.md) | Canonical Five-Grade Recitation Scale | Accepted | 2026-08-09 |
| [ADR-014](adr/ADR-014-mvp-deployment.md) | Single-Server Docker Compose Deployment for MVP | Accepted | 2026-08-09 |
| [ADR-015](adr/ADR-015-session-media-provider-boundary.md) | Replaceable Session-Media Provider Boundary | Accepted | 2026-08-15 |
| [ADR-016](adr/ADR-016-session-realtime-and-presence-foundation.md) | Shared Realtime Tickets and Session Presence Boundary | Accepted | 2026-08-15 |
| [ADR-017](adr/ADR-017-session-recovery-and-reconciliation.md) | Session Recovery and Reconciliation | Accepted | 2026-08-19 |
| [ADR-018](adr/ADR-018-configurable-session-queue-policy.md) | Configurable Session Recitation Queue Policy | Accepted | 2026-08-23 |
| [ADR-019](adr/ADR-019-no-cascade-student-history.md) | No Cascading Deletes on Student History Tables | Accepted | 2026-08-23 |
| [ADR-020](adr/ADR-020-voluntary-recitation-queue.md) | Voluntary Recitation Queue and Open Student Audio | Accepted | 2026-08-28 |
| [ADR-021](adr/ADR-021-chat-persistence-media-and-delivery.md) | Chat Persistence, Media Revocation, and Delivery Boundaries | Accepted | 2026-09-06 |
| [ADR-022](adr/ADR-022-chat-media-validation-tools.md) | Parse Chat Attachments Before Staging | Accepted | 2026-09-11 |
| [ADR-023](adr/ADR-023-provider-adapter-boundaries.md) | Complete Feature-local Provider Adapter Boundaries | Accepted and implemented | 2026-09-16 |
| [ADR-024](adr/ADR-024-account-deletion-tombstone-and-firebase-cleanup.md) | Account Closure Tombstone and Firebase Cleanup | Accepted for F-001 design | 2026-09-26 |
| [ADR-025](adr/ADR-025-schedule-policy-and-session-lifecycle-boundary.md) | F-006 Schedule Policy and Session Lifecycle Boundary | Accepted | 2026-09-27 |
| [ADR-026](adr/ADR-026-schedule-occurrence-and-attendance-persistence.md) | Schedule Occurrence and Attendance Persistence | Accepted | 2026-09-27 |
| [ADR-027](adr/ADR-027-notification-history-and-fcm-delivery.md) | F-008 Notification History and FCM Delivery | Accepted | 2026-10-17 |
| [ADR-028](adr/ADR-028-f003-queue-prompt-occurrence-handoff.md) | F-003 Queue Prompt Occurrence Handoff | Accepted | 2026-12-02 |
| [ADR-029](adr/ADR-029-student-progress-access-and-history.md) | Student Progress Access, Assessment, and History | Accepted | 2026-12-19 |
| [ADR-030](adr/ADR-030-constitution-idle-timeout-and-progress-records.md) | Align the Constitution With Approved Session and Progress Rules | Accepted | 2026-12-20 |
| [ADR-031](adr/ADR-031-go-standard-library-http.md) | Go Standard Library HTTP Server | Accepted | 2026-12-20 |
| [ADR-032](adr/ADR-032-defer-feature-flags.md) | Defer the Feature Flag Mechanism | Accepted | 2026-12-20 |
| [ADR-033](adr/ADR-033-recitation-range-across-surahs.md) | Recitation Range Across Surahs | Accepted | 2026-12-20 |
| [ADR-034](adr/ADR-034-grading-level-and-surah-grades.md) | Grading Level and Surah Grades | Proposed | 2026-12-20 |
| [ADR-035](adr/ADR-035-account-closure-states-and-circle-transfer.md) | Account Closure States and Circle Ownership Transfer | Accepted | 2026-12-20 |
| [ADR-036](adr/ADR-036-non-profit-funding.md) | Non-Profit Project, No Paid Tiers | Accepted | 2026-12-20 |
| [ADR-037](adr/ADR-037-single-api-instance-in-memory-state.md) | One API Instance Holds Realtime Tickets and Rate Limits in Memory | Accepted | 2026-12-22 |
| [ADR-038](adr/ADR-038-recitation-queue-support-tables.md) | Record of the Recitation-Queue Support Tables | Accepted | 2026-12-22 |
| [ADR-039](adr/ADR-039-circle-join-requests.md) | Circle Join Requests | Accepted | 2026-12-22 |
| [ADR-040](adr/ADR-040-profile-birth-year.md) | Birth Year in the Profile | Proposed | 2026-12-22 |
| [ADR-041](adr/ADR-041-erased-list-export-and-circle-takeover.md) | Erased-List Export and Taking Over a Circle of an Erased Owner | Accepted | 2026-12-23 |
| [ADR-042](adr/ADR-042-chat-reports-and-blocks.md) | Chat Reports and Blocks | Accepted | 2026-12-23 |
| [ADR-043](adr/ADR-043-terms-of-use-acceptance.md) | Terms of Use Acceptance | Accepted | 2026-12-23 |
| [ADR-044](adr/ADR-044-next-assignment-storage.md) | Next Assignment Storage | Accepted | 2026-12-24 |
| [ADR-045](adr/ADR-045-account-moderation.md) | Report Review, Warnings and Accounts Closed by Staff | Accepted | 2026-12-24 |
| [ADR-046](adr/ADR-046-web-app-stack.md) | Web App in React, Served on the API's Origin | Accepted | 2026-12-30 |

---

### How to add a new ADR

1. Create `ADR-NNN-short-title.md` inside the [`adr/`](adr/) subdirectory (next sequential number).
2. Use the structure: **Status**, **Date**, **Deciders**, **Context**, **Decision**, **Consequences**, **Alternatives Considered**.
3. Add a row to the index table above.
4. Reference the ADR from the relevant section of [`ARCHITECTURE.md`](ARCHITECTURE.md) or [`../../management/product/MVP_DECISION_REGISTER.md`](../../management/product/MVP_DECISION_REGISTER.md).
5. If the ADR changes an existing decision, mark the superseded ADR as `Superseded by ADR-NNN`.

---

*For the governing principles behind these decisions, see [`../../../.specify/memory/constitution.md`](../../../.specify/memory/constitution.md). For deployment decisions, see [`../deployment/DEPLOYMENT.md`](../deployment/DEPLOYMENT.md).*
