# Independent review of the first part (T039, PR 103)

**Date:** 2026-12-24. **Code:** `d6d00bdd`. An independent agent review. It does not replace Karim's own review of access and erasure (T007, T010).

**Verdict:** accept after two fixes in the app. The review found no defect in the server, access, migration, or erasure.

## Findings

| Finding | Fix | Status |
|---|---|---|
| F1 (medium): a grade notification tapped while My progress is open shows the assignment loaded earlier under the new grade | `notification_destination.dart` drops the loaded assignments before it opens the grade. Test: `recitation_detail_screen_test.dart` | Fixed |
| F2 (low to medium): opening a second part drops the range being chosen in the first, and saving then says "Assignment saved" | While a part is open, the other parts cannot be opened, and a line above Save says to use the range or close it. Tests: both `next_assignment_test.dart` files | Fixed |

"Suggestion: the rest" had the F2 fault on its own row: accepting it dropped the range being chosen for that part. It is now off while its part is open. Accepting the rest of another part keeps the open range and is still allowed.

The reviewer re-checked the fixes at `12138106` and accepted them, with no new defect. Removing each of five pieces of the fixes made a test fail.

That re-check covers `12138106`. `main` was merged after it, and no code of this feature was changed by hand since.

## Differences from the plan and sample

The reviewer judged each of these five "accept".

- Save stays off while a range is open and not confirmed. In the sample, Save closes it.
- In My progress, the card is below the circle filter, with one section for each circle.
- The suggested rest is a solid outlined button; it is dashed in the sample.
- A part without a range starts at Al-Fatihah 1–7; the sample uses Al-Mulk.
- The API has its own `AssignedRange` schema instead of `RecitedRange`.

Teacher assessments also share their access check with this feature. Their rule is unchanged: teachers only.

## `TestChatDeliveryPerformance_SC006`

This chat speed test had failed on the laptop. As far as the review could tell, it is not related to this pull request. It passed on the merged tree, with a p95 of 52 ms against a limit of 2 s. The cause of the earlier failures was not proven.

## Not run by the review

- Full test suites, coverage, and lint
- A phone or emulator, and a real screen reader
- A visual comparison with the sample, and dark mode
- Erasing again after a backup is restored

## Still open

- T038: the quickstart was walked through on the emulator on 2026-12-24 ([results](walk-through-2026-12-24/README.md)). The grading screen and the (ROOM) steps are left. Go coverage on `801a4a31` is 81.35%, from the unit, contract and integration suites run one after another with their profiles merged. No test failed; the ones that need `ffprobe` or `qpdf` were skipped.
- T007 and T010: Karim's own review of access and erasure.
