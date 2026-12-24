# Independent review of the live-room part (T039, PR 117)

**Date:** 2026-12-24. **Code:** `a344888e`. An independent agent review.

**Verdict:** accept after three fixes (F1 to F3). F6 and F7 were fixed with them. The reviewer has not re-checked the fixes yet, so T039 stays open.

## Findings

| Finding | Fix | Status |
|---|---|---|
| F1 (medium): while assignments are loading, "Finish recitation" in a round without grades recorded the round's range with no message. A recorded range cannot be corrected (ADR-033), and it could close a part that was only partly recited | Finish then opens the confirmation, which fills in when the part arrives. The turn and the confirmation say that the assignment is loading. No button waits for it. Tests: `next_assignment_step_test.dart` | Fixed |
| F2 (medium): at 320 dp and 200% text, staff could confirm a range they could not see | The button names the range it sends: "Confirm: Al-Mulk 1–15". Tests: `queue_grading_panel_test.dart`. Added to `wave2_sessions_visual_test.dart` | Fixed |
| F3 (medium): the step shared its unsaved choices with the student's progress page kept alive in another tab, so a forgotten "Clear" there was saved from the room | The step starts without them, and "Not now" drops its own. Tested with the real page kept alive in `next_assignment_step_test.dart` | Fixed |
| F4: a slow save holds the teacher in the step until the request times out | None | Follow-up |
| F5: unsaved choices are lost without a message when the session ends or the teacher leaves | None | Follow-up |
| F6 (low): a double tap on "Finish recitation" also pressed the confirm button that appears in its place | A tap within half a second of a new range is ignored. The button stays enabled, and a tap made with a screen reader always counts | Fixed |
| F7: no test for a far revision round, or for "Not now" during a save | Both tests added; the code was already right | Fixed |

The tests for F1, F2, F3, and F6 failed before their fixes.

A side effect of F3: opening the step also drops unsaved choices left on that student's progress page.

## Still open

- The reviewer's check of these fixes
- T028, T032, and T038: the emulator pictures, and the walk-through with a working audio server
