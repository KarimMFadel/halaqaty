# ADR-028: F-003 Queue Prompt Occurrence Handoff

**Status:** Accepted — T056 design and implementation are authorized within this scope; acceptance does not attest implementation, verification, or deployment/release approval

**Date:** 2026-12-02

**Decider:** Karim explicitly authorized T056 implementation after independent architecture review and reconciliation of findings

## Context

F-003 owns queue state and the transactional `queue_event_outbox`. The shared queue dispatcher currently reconstructs targeted `queue.your_turn` and `queue.next_soon` prompts from mutable queue state. F-008 owns notification history and FCM delivery, and ADR-027 prohibits it from consuming or mutating F-003 outbox storage directly.

The approved 2026-12-02 clarification requires immutable original prompt facts, a fresh identity when a student later becomes next again, and permanent ineligibility of the earlier `queue.next_soon` occurrence when they cease to be next. Existing notification history is preserved, and unverifiable legacy occurrences must not cause recipient inference or push.

The current UUID construction is implemented in F-003 as UUIDv5 (`uuid.NewSHA1` with `uuid.NameSpaceURL`) over the exact UTF-8 bytes `parentEventID + "|" + promptEventType + "|" + recipientID`. The parent ID and recipient are the existing canonical UUID strings, and the prompt type is the exact event name. The existing session source reference is `type=session` and the originating session UUID.

## Decision

1. **Capture original facts with queue truth.** Every newly created queue outbox row stores a once-captured PostgreSQL `source_event_at TIMESTAMPTZ` and version-1 `event_metadata.prompt_occurrences` array in the same serialized mutation transaction. Capture the source instant after acquiring the existing mutation serialization lock and applying the logical state change, before outbox insertion, using PostgreSQL `clock_timestamp()` once per mutation. Keep the UTC instant at PostgreSQL microsecond precision; never substitute retry/dispatch time or mutable `available_at`.
2. **Versioned metadata is minimal and redacted.** Each occurrence records only prompt type, original recipient, original queue entry, and the approved prompt facts (`position` for next-soon; `round_type`, `surah_id`, and ayah range for your-turn). Parent outbox fields provide parent event ID, session, round, and version. Every new row has an explicit array, including `[]`. No rendered payload, names, grades, notes, or media/provider data is persisted. Keep the existing catalog lookup for `surah_name`.
3. **Use an F-003-owned primary-key resolver.** Add `queue_prompt_occurrence_index` with derived `projected_event_id` as primary key; parent outbox FK and array ordinal; prompt type, recipient, queue-entry ID; and nullable `invalidated_at`. Constrain ordinal non-negative, prompt type to the two targeted queue event types, and `(parent_event_id, occurrence_ordinal)` unique. Use NO ACTION foreign keys. A partial unique index permits one active next-soon occurrence per queue entry. The parent row, facts, and index rows are inserted atomically. F-003 resolves by derived ID, validates the referenced facts and recomputed identity, and returns a typed result. F-008 does not query or mutate queue outbox/index storage. Any separately authorized cleanup deletes dependent index rows first, then the referenced parent outbox, recipient, or queue-entry rows in the same transaction; it does not cascade or authorize deletion of queue history.
4. **Invalidate next-soon monotonically.** Under the existing queue/session serialization, compare next-waiting identity before and after each mutation that can affect it. If the previous student ceases to be next, set that occurrence's `invalidated_at` in the same transaction with a guarded one-way update. Never clear or reuse it. If a different entry becomes next through an ordinary active-queue mutation, persist a new occurrence and fresh parent/derived ID in that transaction; if the next entry did not change, do not create a duplicate occurrence. Reset is two transactions: its first finalization transaction invalidates the old occurrence and creates no new one; only a later successful activation transaction may create a fresh occurrence. A later transition back creates a distinct occurrence.
5. **Preserve event and notification contracts.** Construct both projected WebSocket event ID and F-008 `source_event_id` using the exact existing UUIDv5 namespace and input bytes; add no queue state to the identity. Keep notification primary key generation separate, retain `(recipient, type, source_event_id)` idempotency, and preserve `source_ref: session/<originating session UUID>`. Existing targeted WebSocket names and payload fields remain unchanged; prompt projection/replay uses captured facts and original source time.
6. **Separate authenticated history facts from volatile push eligibility.** At source projection, F-003 authenticates the immutable occurrence identity and original recipient; F-008 uses those facts to create history for that original recipient even if the occurrence is now stale for push. Never infer a recipient or create replacement history from mutable queue state. At notification/source registration, evaluate volatile eligibility for push separately from history creation. Recheck exact source eligibility when token registration wakes pending work, at dispatch, and immediately before every individual device attempt (including retries). F-008 verifies the existing `source_ref` against the resolved parent session and checks current session, active membership, and event-specific queue state. A stale but authentic occurrence retains its history/read state but cannot push while ineligible. Membership removal is a volatile eligibility failure, not permanent occurrence/history invalidation; a failed check follows existing F-008 push-suppression behavior without mutating occurrence facts or `invalidated_at`. Do not add a media-presence requirement to F-008 delivery; F-005's WebSocket topic subscription retains its existing presence authorization. Check ordinary preference only before the first push; check quiet hours before each device send. Release database locks before each FCM network call. Eligibility can change after the final check and before provider submission; an already in-flight send cannot be recalled.
7. **Do not backfill legacy source facts.** Existing outbox rows remain unversioned with NULL source time. An absent/unsupported index/fact set is not an empty prompt and cannot be reconstructed from current queue state. Suppress push for an unverifiable legacy source, retain any existing notification and read state, and never infer a recipient. If no verified recipient exists, create no replacement history row.
8. **Coordinate deployment and rollback.** There is one shared queue dispatcher/projector for WebSocket delivery, notification projection, and startup replay; no prompt-only switch exists. First quiesce old queue mutations using deployment/traffic controls, not an assumed application flag, while leaving the old shared dispatcher running. Drain pending, parked/replayable, and in-flight queue work to zero and record all projection outcomes. Then quiesce the old F-008 push dispatcher, let in-flight FCM calls finish and record outcomes, and stop/verify every old F-008 push-dispatcher process before the new legacy-source suppression can run. Stop and verify all old queue writers/readers/dispatchers, including startup replay, only after the drain; ensure none can restart. Apply the forward-compatible additive migration with nullable legacy source time, the versioned-metadata check constraint, and the new table/index; deploy the v1-aware build to every backend before resuming queue traffic. Stopping the shared dispatcher delays all queue WebSocket projection and replay. Retain the additive schema/data on rollback and never restore a pre-v1 reader/writer; use only a complete compatible build, or keep queue traffic/dispatch stopped until a compatible forward fix is available.

## Scope Boundaries

- No additional earlier source cutoff is approved for either queue prompt; the ordinary 24-hour ceiling is measured from the captured source time.
- Permanent occurrence invalidation applies only when F-003's serialized queue mutation makes a `queue.next_soon` student cease to be next. External membership loss does not set `invalidated_at`, permanently invalidate history, or add an F-002/F-003 mutation hook. Each push evaluation checks current-session and active-circle-membership authorization; a failed check follows existing F-008 push-suppression behavior without changing occurrence validity or history. Karim approved the ordinary 24-hour source-time cutoff; no additional earlier queue-source cutoff is used.

These are binding scope constraints. Karim authorized implementation within this scope; applicable quality, security, and operational gates remain mandatory.

## Consequences

- This design follows Constitution §III (PostgreSQL as the sole persistent authority and the existing Go/FCM stack), §IV.2 (authorization through current PostgreSQL circle membership), and §VII (MVP scope restraint); it amends none.
- `ARCHITECTURE.md` and the F-003/F-008 data models specify an additive schema change. Its paired migration number is selected only at implementation after checking the sequence; this plan creates no migration.
- New prompt facts and lookup rows are rollback-safe as additive state. Existing unversioned rows and notification history require no backfill or destructive migration.
- The F-003 resolver boundary prevents F-008 from querying queue-owned storage and permits indexed source validation without scans.
- The full backend deployment is coordinated because old readers can reconstruct from mutable state and startup replay shares the dispatcher. During the cutover, queue WebSocket delivery/replay is delayed along with notification projection.
- This planning work ran no database operations and did not apply a migration.

## Alternatives Considered

| Alternative | Decision |
|---|---|
| Reconstruct original queue prompt facts from current queue state | Rejected; later mutations can change the recipient, entry, and position. |
| Let F-008 scan or query `queue_event_outbox` directly | Rejected by ADR-027 ownership boundary; UUIDv5 is not reversible and scans are unnecessary. |
| Store a complete rendered WebSocket payload or notification body in outbox metadata | Rejected; sensitive/derived fields are unnecessary and risk contract drift. |
| Backfill legacy rows from current state or infer a recipient | Rejected; cannot verify the original occurrence and could change recipient/history semantics. |
| Add a prompt-only dispatcher switch or separate dispatcher | Rejected; no such switch exists, and a new switch/service is outside this minimal plan. |
| Roll back to pre-v1 binaries after versioned writes | Rejected; old readers/writers can bypass occurrence checks or omit immutable facts. |

## References

- [F-003 plan](../../../../specs/003-recitation-queue-system/plan.md), [data model](../../../../specs/003-recitation-queue-system/data-model.md), [WebSocket contract](../../../../specs/003-recitation-queue-system/contracts/recitation-queue.ws_events.md)
- [F-008 plan](../../../../specs/008-notification-system/plan.md), [data model](../../../../specs/008-notification-system/data-model.md), [source handoffs](../../../../specs/008-notification-system/contracts/source-handoffs.md)
- [ADR-027: Notification History and FCM Delivery](ADR-027-notification-history-and-fcm-delivery.md)
- [2026-12-02 approved decision](../../../management/product/MVP_DECISION_REGISTER.md)
