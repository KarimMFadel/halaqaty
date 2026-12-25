# Independent review of the live-room part (T039, PR 117)

**Date:** 2026-12-24. **Code:** `a344888e`. An independent agent review.

**Verdict:** accepted. The first verdict was to accept after three fixes (F1 to F3); F6 and F7 were fixed with them. The reviewer re-checked the fixes at `8f216323` and accepted them with nothing left to fix. To test the tests, the reviewer removed 16 protections one at a time: 12 made a test fail. The merge of `main` at `93d5a56c` left the files of this feature unchanged.

This review covers the app only: the pull request has no server code.

## Findings

| Finding | Fix | Status |
|---|---|---|
| F1 (medium): while assignments are loading, "Finish recitation" in a round without grades recorded the round's range with no message, and a graded round did not say that the assignment was still loading. A recorded range cannot be corrected (ADR-033), and it could close a part that was only partly recited | Finish then opens the confirmation, which fills in when the part arrives. The turn and the confirmation say that the assignment is loading. No button waits for it. Tests: `next_assignment_step_test.dart` | Fixed |
| F2 (medium): at 320 dp and 200% text, staff could confirm a range they could not see | The button names the range it sends: "Confirm: Al-Mulk 1–15". Tests: `queue_grading_panel_test.dart`. Added to `wave2_sessions_visual_test.dart` | Fixed |
| F3 (medium): the step shared its unsaved choices with the student's progress page kept alive in another tab, so a forgotten "Clear" there was saved from the room | The step starts without them, and "Not now" drops its own. Tested with the real page kept alive in `next_assignment_step_test.dart` | Fixed |
| F4: a slow save holds the teacher in the step until the request times out | None | Follow-up |
| F5: unsaved choices are lost without a message when the session ends or the teacher leaves | None | Follow-up |
| F6 (low): a double tap on "Finish recitation" also pressed the confirm button that appears in its place | A tap within half a second of a new range is ignored. The button stays enabled, and a tap made with a screen reader always counts | Fixed |
| F7: no test for a far revision round, or for "Not now" during a save | Both tests added; the code was already right | Fixed |

The tests for F1, F2, F3, and F6 failed before their fixes.

The reviewer accepted three behaviours: confirming while the assignment is loading, because the button names what is recorded; dropping the unsaved choices left on that student's progress page when the step opens; and ignoring a tap within half a second of a new range. Switch access was not tested.

## Last review, at `0df979ed`

**Verdict:** accepted, with nothing that must be fixed. It covers the later merge of `main` and the change that shows "Loading the student's assignment…" only after 300 ms. 228 targeted tests passed. The reviewer removed 10 rules one at a time: 7 made a test fail.

- The new test, for a save from the student's page that is still on its way when the step opens, covers one of the three untested guards in `next_assignment_step.dart`.
- L1 (low, accepted): the 300 ms delay does not start again when the turn moves straight to another student.
- L2 (low): a screen reader was not told about the loading line. Fixed after this review exactly as the reviewer prescribed, with a test that failed first.
- L3 (low, accepted): the loading line disappears for 300 ms after Finish.

## Still open

- F4 and F5, listed in `TASK_TRACKER.md`
- Hiding the parts before the step starts, in `next_assignment_step.dart`, is still not caught by a test

The emulator pictures and the walk-through are in [their own record](room-walk-through-2026-12-24/README.md).
