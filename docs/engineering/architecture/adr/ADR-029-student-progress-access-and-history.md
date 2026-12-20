# ADR-029: Student Progress Access, Assessment, and History

**Status:** Accepted by Karim (2026-12-19), as matching the approved product rules. Built, not released.
**Date:** 2026-12-19
**Decider:** Karim (product owner)

## Context

F-007 needs facts the schema does not hold:

- `circle_members` keeps only the current role. Removal deletes the row and a role change overwrites it, so former staff and their departure time are unknown.
- A grade correction overwrites `memorization_progress` and `recitation_queue_entries`. The previous value is not stored anywhere, and the ADR-012 log omits it.
- Memorization is now a teacher decision, but only recitation grades exist.
- Excuse requests may target a recurring occurrence that has no `sessions` row yet (ADR-026).

F-007-SPEC also proposed a materialized Quran Map that derives `memorized` from grades. That rule is superseded.

## Decision

1. **Staff periods.** Add `circle_staff_periods`. A trigger on `circle_members` opens and closes periods, so every writer is covered in its own transaction. Former-staff access ends at the latest `ended_at`.
2. **Departures before release.** Backfill one closed period per former staff member from recorded activity: sessions created, turns resolved by someone other than the student, and attendance corrections. No activity means no period and no access.
3. **Grade changes.** Add append-only `recitation_grade_changes`, written in the F-003 correction transaction. Progress rows keep the latest value. This amends the ADR-018 statement that audit preserves prior correction values, which the log never did.
4. **Assessments.** Add append-only `surah_assessments`. Status is computed from assessments and recitations; nothing writes a derived status.
5. **Excuse requests.** Add `attendance_excuse_requests` and append-only `attendance_excuse_decisions`. A request is keyed by session, or by `(schedule_id, original_local_date)` for a recurring occurrence. A decision that changes attendance appends to `attendance_corrections`, so one ordered history decides the effective status. Finalization repeats, so it applies an earlier approval only the first time. A student may replace the reason while pending or after a rejection; replaced text is not kept.
6. **Live reads.** Compute the map and statistics with indexed queries. Do not add `mv_student_surah_status`, the two history views, or an asynchronous refresh. This replaces FEATURES AC-004.
7. **Quran divisions.** Seed `quran_divisions` with one row per Surah segment of each Rub'. A Rub' crossing Surahs has several rows, so the table holds more than 240 rows.
8. **Central authorization.** One resolver in `backend/internal/progress/` returns the caller's scope (self, current staff, or former staff with a cutoff). Every progress query takes that scope as input. Former staff see only students with a visible record up to the cutoff.

## Consequences

- Access and grade history become provable from release onward. Former staff with no recorded activity stay denied.
- Excuse reasons may be health data. They are never logged, pushed, copied into corrections, or shown to former staff, and a trigger erases them on account closure.
- The trigger adds work to rare membership writes only.
- Live reads avoid stale maps. If the 500 ms target fails at 500 recitations, a cache needs a new decision.
- All new history tables use `NO ACTION` foreign keys (ADR-019).

## Alternatives considered

| Option | Rejected because |
|---|---|
| Soft-delete `circle_members` rows | Every existing membership query would need a new filter; one miss grants access. |
| Write periods from Go | Three writers exist today; a later writer could skip the history silently. |
| Use ADR-012 logs for grade history | Logs omit values and are not a queryable store. |
| Materialized view refreshed after each grade | Adds staleness and refresh failure for a pilot of 50 users. |
| Store excuse decisions separately from corrections | Two sources would compete to define the effective status. |

## References

- [F-007 plan](../../../../specs/007-student-progress-tracking/plan.md), [data model](../../../../specs/007-student-progress-tracking/data-model.md)
- [ADR-012](ADR-012-audit-logging-persistence.md), [ADR-018](ADR-018-configurable-session-queue-policy.md), [ADR-019](ADR-019-no-cascade-student-history.md), [ADR-024](ADR-024-account-deletion-tombstone-and-firebase-cleanup.md), [ADR-025](ADR-025-schedule-policy-and-session-lifecycle-boundary.md), [ADR-026](ADR-026-schedule-occurrence-and-attendance-persistence.md), [ADR-027](ADR-027-notification-history-and-fcm-delivery.md)
