# Live-room walk-through on the emulator (T028, T032, T038, PR 117)

**Date:** 2026-12-24. **Phone:** the project emulator, Android 15, against a temporary local server with a working audio server, with three new test accounts in the Firebase test project, deleted afterwards.

**Result:** every step below passed through the real screens, with one small fix (the loading line). The reviewer accepted it at `0df979ed`.

**Build:** `main` was merged first (`93d5a56c`, with the logo motion of PR 113), so no step ran on the older code. Session 1 (steps 3 to 6, and the first half of 7) ran on `93d5a56c`. Everything after it ran with the loading-line fix. On 2026-12-25, after the last merge of `main` (`0df979ed`), the teacher opened a room, left it and opened it again, before a round and during a student's turn: the turn and the student's assignment came back. Only one emulator was used: when the teacher was in the app, the students were connected to the audio server by a helper, and the other way round.

| Step | Result |
|---|---|
| 3. Round of new memorisation, Al-Mulk 1–30 | Pass. Student A's turn shows 1–15 by name; student B, with no assignment, has the round's range |
| 4. A recites only to Ayah 10 | Pass on the real grading screen. The step opens with 11–15 filled in and Nuh unchanged. "Not now" changed nothing on the server |
| 5. Second round in the same session | Pass. A's turn shows 11–15. After a skip, A's page still has 1–15 set and 11–15 suggested. Changing Nuh alone kept 1–15; accepting the suggestion saved 11–15 |
| 6. The grade notification, as A | Pass from the notification list: 1–10 with 11–15 and Nuh under it. The phone's own push was not tapped this time |
| 7. Round without grades | Pass. In the same session 11–15 does not count yet: the turn ends at once and 11–15 stays open. In the next session it is filled in, the button says "Confirm: Al-Mulk 11–15", and nothing is graded |
| 10. English, dark mode, 320 dp with 200% text | Pass for the turn, grading, the step, the student's turn, and the grade page, all three together. Arabic was tried in light mode at normal size, and at 320 dp with 200% text in the pictures only |

## Other cases

| Case | Result |
|---|---|
| Finishing while the assignment loads, without grades | Pass. The screen says it is loading and the button names the round's range. When the assignment arrives, both change to it |
| The same in a graded round | Pass |
| Saving the rest, changing, clearing, "Not now" | Pass, each checked on the server |
| Failed load | Pass. The turn says that the round's range is shown. Retry failed again while the server failed, then showed 11–15 |
| Failed save | Pass. A plain message, the choices stay, and saving again works |
| Near and far revision rounds | Pass. Each uses its own part, and only from the session after it was set |
| What a student sees | Pass. A sees "Your assignment: Al-Mulk 11–15" on his own turn and nothing on B's turn. The server refuses A the circle's list (403) |
| Microphone, people, chat, More and Leave while the step is open | Pass. The microphone opened and closed, and the step stayed |
| Entering, joining again, and a failed entry, after the merge of PR 113 | The new pictures and words show, and Leave works. See the first two notes below |

## Fixed on the way

With a mobile-like delay, "Loading the student's assignment…" showed for about a quarter of a second at each turn and moved the order list down and back. It now appears only after 300 ms (`queue_manager_panel.dart`; the test failed first). A load that takes between 300 ms and about half a second still shows it briefly.

## Pictures

All names are made up.

- [The teacher's turn](teacher-turn.png): turn, grading, the step, after "Not now", after saving
- [Loading and failures](loading-and-failures.png): failed load, failed save, finishing while loading, the assignment arrived, a graded round while loading
- [Without grades](without-grades.png): near revision, new memorisation, a changed range, the rest
- [The student](student.png): B's turn as A sees it, then A's own turn
- [English, dark, 320 dp with 200% text](english-dark-large-text.png): the last picture is at normal size
- [The new pictures of `wave2_sessions_visual_test.dart`](room-pictures.png): Arabic and English, light and dark. They use fixed test data, so "nobody present" is not a fault

**Beside the approved sample:** the same content, order, colours and buttons. The differences come from the room as it already was: the circle of names on the turn, the reciting student's name above the grading, and «تخطي» where the sample says «تجاوز». The step uses the student's full name, and the "rest" tag has a check mark.

## Kept as approved

- **After a failed load, a round without grades records the round's range at once.** The turn says that the load failed and offers Retry, but Finish does not ask. FR-009 approves this. Asking there too is a possible later improvement.

## Seen on the way, not fixed

- If starting a session fails because the server does not answer, Retry tries to join instead of starting, so it keeps failing. Leaving and starting again works. This is older than the feature and is now in `TASK_TRACKER.md`.
- For about two seconds after joining again, the room says that no round has started, and "Prepare a round" can be pressed, before the running round shows. This is older than the feature and is now in `TASK_TRACKER.md`.
- At 320 dp with 200% text, "Save assignment" can be pressed before the range has been scrolled into view. The assignment can still be changed at any time.
- At that size, the list that opens after "Change" was missing from what the phone offers to a screen reader, because its field is behind the buttons. The list is older than the feature. TalkBack itself was not tried.

## Not tried

A real phone, an iPhone, TalkBack, switch access, two phones in one room, and speech between people (the microphone opened, but nobody listened).
