# ADR-033: Recitation Range Across Surahs

**Status:** Proposed. Karim decided the product rule on 2026-12-20. The design passed its attack review and is built, but not released. Later the same day Karim decided that the grader chooses the grading level and progress is counted per Surah (see the [decision register](../../../management/product/MVP_DECISION_REGISTER.md)). The grading parts of this ADR, mainly decision points 4, 6, and 9, must be revised before it is accepted.
**Date:** 2026-12-20
**Decider:** Karim (product owner)

## Context

An F-003 round stores one `surah_id` with `from_ayah` and `to_ayah`, so a teacher cannot assign Juz Amma as one round. In real circles a turn may be a Surah, a Juz, a Hizb, a Rub', or any start and end Ayah. Karim removed the one-Surah limit and placed the change in F-007. One turn gets one grade, for the student's performance on what they recited.

`memorization_progress` holds one row per turn (`UNIQUE (queue_entry_id)`). Completion, grade correction, grade history, and recitation counts all rely on that.

## Decision

1. **One continuous range.** A round runs from a start Surah and Ayah to an end Surah and Ayah. Every choice above is such a range. A round made of separate pieces is out of scope.
2. **One nullable column per table.** Migration `000028` adds `to_surah_id` to `recitation_queue` and `memorization_progress`, with a foreign key to `quran_surahs`. `surah_id` and `from_ayah` are the start; `to_surah_id` and `to_ayah` are the end. It is null whenever the range stays in one Surah, and the service stores null if a client sends the same Surah twice. Existing rows need no backfill.
3. **Checks.** Both tables require `from_ayah > 0`, `to_ayah > 0`, and either `to_surah_id > surah_id`, or a null `to_surah_id` with `to_ayah >= from_ayah`. The service checks each end against its own Surah's length and returns `422` otherwise.
4. **One progress row and one grade per turn.** The unique key, correction, and `recitation_grade_changes` are unchanged. A turn across 37 Surahs is one recitation.
5. **Recited range.** When completing a turn, the teacher can change both the start and the end, prefilled from the round, as `JOURNEY.md` T-13 already says. Any valid range is accepted, because a student may recite less or more than assigned. It is stored on the progress row only; the round does not change. Without it, the row takes the round's range, as today.
6. **Split when reading.** Progress queries split a range into one part per Surah for coverage, Surah status, and recited Ayahs. Only rows with a `to_surah_id` are split; the others take today's path. Recitation lists and counts use the unsplit row. One shared query does this, taken from `scoped_recitations`, so the former-staff cutoff and withheld grades apply before it.
7. **Contract.** The new fields appear in requests, responses, events, and prompt facts only when the range ends in another Surah. A range in one Surah keeps today's payload, apart from the Surah names below. The optional prompt field amends ADR-028; facts without it stay valid.
8. **Names and Ayah counts.** `QueueState` returns Arabic and transliterated names for the start Surah, and for the end Surah when it differs. The round and completion forms take names and Ayah counts from a constant list of the 114 Surahs in the app, so manual entry works when divisions fail to load. A test compares that list with the `quran_surahs` seed. The server still validates every range.
9. **Unchanged rules.** Memorization assessments stay per Surah. A grade correction changes only the grade and note; it never replaces the recited range with the round's. Access stays tied to the turn: all of its Surahs are visible or none.
10. **`surah_name`.** This deprecated column keeps the start Surah's name. Reads take both names from `quran_surahs`, so no end-name column is added.

## Consequences

**Old app, new server.** It can still create and complete rounds inside one Surah. It would show a long round as a wrong range: An-Naba 1 to An-Nas 6 reads as An-Naba 1–6. Completing one from it records the whole round.

**New app, old server.** The old server rejects requests with the new fields, so a long round cannot be created. Rounds inside one Surah still work.

**Old server, long rounds in the database.** This is unsafe, not only a display problem:

- Completing a Juz Amma turn would record An-Naba 1–6 permanently.
- Completing An-Naba 30 to An-Nazi'at 20 would fail, because the old code writes a start after the end.
- It drops your-turn prompts that carry the new field.

**Rollout.** Apply the migration, replace every server, then release the app. Never run old and new servers together once long rounds can be created.

**Rollback.** First block new long rounds, then finalize every active or prepared long round, and let pending prompts be delivered. Only then roll back the server. Long rows already recorded stay stored, but old code shows and counts them wrongly until the new version returns. The down migration refuses to run while any long range exists, because the old columns cannot hold it.

**Performance.** The 500 ms target is measured again with many Juz-long turns. If it is missed, phase 6b is not released: improve the query and indexes first. A cache needs a new decision, as ADR-029 says.

## Open points (Karim)

The lead session is asking these. The first one changes the grading rules above.

1. **Answered 2026-12-20:** the grader chooses the level, the choice is recorded, and progress is counted per Surah, so a weak grade on one Surah does not affect the others. No grade marks a Surah as needing revision; only a teacher does. A partly recited Surah gets a preliminary grade. The design is in [ADR-034](ADR-034-grading-level-and-surah-grades.md). Until that is built, the split carries the turn's single grade to every Surah.
2. **Answered 2026-12-20:** correcting a wrongly recorded range is deferred; a later correction would update the same row.
3. That progress covers only what the student recited when they stop early.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Child table with one row per Surah | Adds a table and ordering rules to store what two endpoints already say. |
| One progress row per Surah | Breaks the one-row-per-turn key, and one turn would count as up to 37 recitations. |
| Ayah numbers 1 to 6,236 | Replaces every stored range and contract field. |
| One round per Surah | The limit Karim removed. |

## References

- [F-007 plan](../../../../specs/007-student-progress-tracking/plan.md), [data model](../../../../specs/007-student-progress-tracking/data-model.md)
- [ADR-018](ADR-018-configurable-session-queue-policy.md), [ADR-028](ADR-028-f003-queue-prompt-occurrence-handoff.md), [ADR-029](ADR-029-student-progress-access-and-history.md)
