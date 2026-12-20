# ADR-034: Grading Level and Surah Grades

**Status:** Proposed. The product rule is Karim's (2026-12-20); this design waits for Karim's review, then the usual attack review. No code exists.
**Date:** 2026-12-20
**Decider:** Karim (product owner)

## Context

After [ADR-033](ADR-033-recitation-range-across-surahs.md), a turn may cover several Surahs but stores one grade, which progress applies to all of them. Karim decided that the grader chooses what to grade (everything recited, a Juz, a Hizb, selected Surahs, or one Surah), that the choice is recorded, and that progress is counted per Surah. See "F-007 flexible grading" in the [decision register](../../../management/product/MVP_DECISION_REGISTER.md).

## Decision

1. **The turn keeps its grade.** `grade` on `recitation_queue_entries` and `memorization_progress` is the grade for everything recited. A grader who wants one grade does what they do today.
2. **One new table for the rest.** `recitation_surah_grades` holds one row for each Surah that was graded below the level of the whole turn:

   | Column | Rule |
   |---|---|
   | `queue_entry_id` | FK to `recitation_queue_entries`; primary key with `surah_id` |
   | `surah_id` | FK to `quran_surahs`; must be inside the recited range |
   | `grade` | One of the five grades |
   | `level` | What the grader chose: `juz`, `hizb`, or `surah` |
   | `level_number` | Juz or Hizb number; null for `surah` |

3. **One result per Surah.** A Surah's result is its own row, otherwise the turn's grade. When the grader grades two parts that share a Surah, the last choice wins, and the form shows the result before saving.
4. **Required grades.** When the round requires a grade, every recited Surah must have a result. The turn's grade may be null if every Surah has its own.
5. **Corrections.** The correction policy and `recitation_grade_changes` still apply. That table gains a nullable `surah_id`, null for the whole turn, so each changed or removed Surah grade leaves its old and new values, who changed it, and when. Saving a new grade for everything recited removes the Surah grades of that turn; the form warns first. It never changes another turn's grades.
6. **Preliminary grade.** It is calculated when reading, not stored: a Surah's result is preliminary while the student's recorded coverage of that Surah is below 100%. The app shows it with the recited Ayahs, for example "Good, preliminary, 10 of 19 Ayahs".
7. **Reading.** `recitation_parts` uses the Surah's own grade, otherwise the turn's. The Surah detail follows from that; the insight also needs the open point below. Recitation counts stay one per turn.
8. **Access.** Surah grades follow the turn's grade everywhere: queue visibility, the student's own view, and former staff, for whom any later change to the turn hides all of its grades.
9. **Contract.** Completion and correction accept an optional `surah_grades` list, and the turn and the recitation return it. Omitted means unchanged, so an older app cannot erase Surah grades; an empty list clears them. A list is refused when the range stays in one Surah, where the turn's grade is enough. Events keep carrying only the turn's grade; clients re-fetch the rest.
10. **Juz and Hizb choices need the division boundaries**, which migration `000029` adds. If the app cannot load them, the form offers everything recited and selected Surahs, which already cover a round of exactly one Juz or Hizb.

The migration takes the next free number. Its down migration refuses to run while Surah grades exist, because the old schema cannot hold them.

## Surah status

Karim decided on 2026-12-20 that a grade never sets a Surah's status to "needs revision"; only a current teacher's assessment does. So a Surah finished over several turns with different grades needs no combined grade: each grade stays on its recitation, the Surah shows its coverage, and at 100% the app suggests an assessment. This is built, in `surahStatus` (`backend/internal/progress/calculations.go`), and does not depend on the new table.

## Open point (Karim)

Whether a weak grade given once for a larger part counts for each of its Surahs in the circle's weak-Surah insight. Recommended: no. Count a weak grade only when the grader graded that Surah itself, or when the turn stayed in one Surah.

## Alternatives considered

| Option | Rejected because |
|---|---|
| A row for every recited Surah | A Juz Amma turn would write 37 rows to repeat one grade. |
| Store grades by Juz and Hizb, and work out Surahs when reading | Overlapping parts need priority rules in every query, and results would depend on the boundary data. |
| One progress row per Surah | Breaks one row per turn, which counts, corrections, and history rely on (ADR-033). |
| Grade Surahs only | Karim wants grading to stay quick and the level to be the grader's choice. |

## References

- [ADR-018](ADR-018-configurable-session-queue-policy.md), [ADR-029](ADR-029-student-progress-access-and-history.md), [ADR-033](ADR-033-recitation-range-across-surahs.md)
