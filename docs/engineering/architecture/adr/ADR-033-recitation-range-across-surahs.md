# ADR-033: Recitation Range Across Surahs

**Status:** Proposed. Karim decided the product rule on 2026-12-20; this design awaits the plan attack review. Not implemented.
**Date:** 2026-12-20
**Decider:** Karim (product owner)

## Context

An F-003 round stores one `surah_id` with `from_ayah` and `to_ayah`, so a teacher cannot assign Juz Amma as one round. In real circles a turn may be a Surah, a Juz, a Hizb, a Rub', or any start and end Ayah. Karim removed the one-Surah limit and placed the change in F-007. One turn gets one grade, for the student's performance on what they recited.

`memorization_progress` holds one row per turn (`UNIQUE (queue_entry_id)`). Completion, grade correction, grade history, and recitation counts all rely on that.

## Decision

1. **One continuous range.** A round runs from a start Surah and Ayah to an end Surah and Ayah. Every choice above is such a range. A round made of separate pieces is out of scope.
2. **One nullable column per table.** Migration `000028` adds `to_surah_id` to `recitation_queue` and `memorization_progress`, with a foreign key to `quran_surahs`. `surah_id` and `from_ayah` are the start; `to_surah_id` and `to_ayah` are the end. Null means the same Surah, so existing rows and code rolled back to the previous version stay valid without a backfill.
3. **Checks.** Both tables require `from_ayah > 0`, `to_ayah > 0`, and either a later end Surah or the same Surah with `to_ayah >= from_ayah`. The service checks each end against its own Surah's length and returns `422` otherwise.
4. **One progress row and one grade per turn.** The unique key, correction, and `recitation_grade_changes` are unchanged. A turn across 37 Surahs is one recitation.
5. **Recorded end.** When completing a turn, the teacher may record the Ayah where the student stopped. The progress row then ends there; the round does not change. Without it, the turn ends at the round's end, as today. The end cannot be changed after completion.
6. **Expand when reading.** Progress queries join `quran_surahs` to split a range into one part per Surah, for coverage, Surah status, and recited Ayahs. Recitation lists and counts use the unsplit row. The split exists in one shared query only, taken from `scoped_recitations`, so the former-staff cutoff and withheld grades apply before it.
7. **Contract.** Requests accept an optional `to_surah_id`. Responses and events always return it, with the end Surah's name wherever they already return the start Surah's name. The your-turn prompt facts gain it too, which amends ADR-028.
8. **Unchanged rules.** Memorization assessments stay per Surah. A correction changes only the grade and note, never the range or recorded end. Access stays tied to the turn: all of its Surahs are visible or none.
9. **`surah_name`.** This deprecated column keeps the start Surah's name. Reads take both names from `quran_surahs`, so no end-name column is added.

## Consequences

- The turn's grade applies to every Surah it covers. A weak grade on a Juz marks each of those Surahs as needing review until a newer recitation or a teacher's assessment changes it.
- An app version without `to_surah_id` can still create rounds inside one Surah, but shows a wrong range for the others: An-Naba 1 to An-Nas 6 reads as An-Naba 1–6. Release the app and backend together, and do not create ranges across Surahs before the app supports them.
- A rollback after such ranges exist leaves the old code reading them incorrectly. The down migration refuses to run while any exist.
- The 500 ms target must be measured again with ranges that cover many Surahs.

## Open point

The circle's weak-Surah insight would list up to 37 Surahs from one weak grade. Recommended: count only grades from turns inside one Surah there. Karim has not decided this.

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
