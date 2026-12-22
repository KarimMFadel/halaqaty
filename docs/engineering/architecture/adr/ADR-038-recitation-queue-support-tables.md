# ADR-038: Record of the Recitation-Queue Support Tables

**Status:** Accepted (records what is built; 2026-12-22)
**Date:** 2026-12-22
**Decider:** Karim (product owner), through the plan-vs-code audit (D-23)

## Context

`AGENTS.md` asks for an ADR for every new table. Migration `000017_recitation_queue_system` added four tables during F-003 without one. Their design is in `specs/003-recitation-queue-system/plan.md` and `data-model.md`; ADR-021 and ADR-028 refer to `queue_event_outbox`, and ADR-033 and ADR-034 to `quran_surahs`.

## Decision

The four tables are accepted as built:

| Table | Why it exists |
|---|---|
| `quran_surahs` | Fixed reference list of the 114 Surahs with names and Ayah counts, used to validate recitation ranges. |
| `recitation_queue_preorder` | Order chosen before a session starts, applied when the session opens. |
| `queue_command_receipts` | Remembers each queue command so a retried command is applied once. |
| `queue_event_outbox` | Queue events written in the same transaction as the change, then delivered live. |

## Consequences

- Any further change to these tables follows the normal ADR rule.
- `ARCHITECTURE.md` lists them in its schema section.
