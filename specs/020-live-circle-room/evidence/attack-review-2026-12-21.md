# Attack Review: the four behaviour changes

**Date:** 2026-12-21 | **Mode:** plan | **Spec reviewed:** commit `68b7fe8`

**Verdict on that text: NOT READY.** All four directions are sound. The wording had gaps
that would have caused bugs. The spec was corrected the same day; the correction has not
been reviewed independently. Everything is from reading code; no tests or phones were used.

| Reviewer | Met | Partial | Missing | Can't verify | Score |
|---|---|---|---|---|---|
| Architect and backend | 5 | 6 | 5 | 0 | 8 of 16, 50% |
| Flutter and audio | 3 | 6 | 4 | 1 | 6 of 14, 43% |
| UX and QA | 5 | 6 | 5 | 0 | 8 of 16, 50% |

## Must fix, checked in the code and corrected in the spec

| Finding | Evidence | Correction |
|---|---|---|
| The spec said both that a prepared round starts by itself and that the teacher starts it | `round_service.go`, `activateLowest`; F-003 FR-001 | FR-013: one button finishes and starts |
| Existing bug: reset never compares the expected version, so a second teacher can finish the round that just started | `handler.go`, `ResetQueue` | FR-014 covers finish and reset |
| The app ignores a new round's event when its version is lower than the old round's | `queue_controller.dart`, `handleRealtimeEvent` | FR-013: show a new round at once |
| A skip request can be accepted while the student recites, or saved just after the start | `optout_service.go`, `Request` and `decide` | FR-009 |
| No phone can report every ringing call; the app detects none today | LiveKit's audio focus listener is empty; [Android Telecom](https://android.googlesource.com/platform/packages/services/Telecomm/+/refs/heads/main/src/com/android/server/telecom/CallAudioModeStateMachine.java) (reviewer's source) | Row 2, FR-017 |
| Playing a voice message with an open microphone can reach the circle, and the microphone could open while recording | No echo cancellation, by decision; `openMicrophone` does not know about recording | Row 1, FR-017 |
| "Microphone off after reconnecting" contradicted XF-005 | F-007 spec, XF-005 | FR-019 keeps XF-005 |
| The rule that hiding the app closes the microphone was not restated | `session_room_presence.dart` | FR-017 |

## Where reviewers disagreed

- **After a reconnect:** the audio reviewer wanted the microphone closed. XF-005 is Karim's decision, so it stays.
- **A request waiting when the recitation starts:** the backend reviewer would keep it answerable. The other two would close it. Closing it matches change 3 and avoids removing someone mid-recitation.
- **After an early finish:** the audio reviewer preferred a separate start. One button fits the automatic rule in F-003 and adds no new state.

## For planning

- Keep call and interruption detection behind a neutral app interface; LiveKit stays in its adapter (ADR-015).
- The app's own voice-message player also takes audio focus and must not look like a call.
- Add the register rows, `openapi.yaml`, `ws_events.md`, and the F-003 amendments with the change.
- Recording cancelled during the permission prompt must not start.
- Someone who rejoins after an early finish needs the reason from the server; today it is only in the live event.
- Call detection needs separate Android and iPhone work.
- The current chat screen must be split to open inside the room.

## Second review, of the study and sample

A separate review the same day found the study NOT READY to build from. Checked in the
code and added to the spec: Review attendance is reachable only from the ended room
(`session_room_screen.dart`), choosing the next student without skipping was dropped
(`turn_service.go`, `Advance`), the states before joining were undefined, and the sample
is wrong in three places. A wrongly prepared round cannot be edited or cancelled; that is
a limit today and is left out.
