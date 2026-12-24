# Quickstart walk-through on the emulator (T038, PR 103)

**Date:** 2026-12-24. **Phone:** the project emulator, Android 15, against a temporary local server, with new test accounts in the Firebase test project, deleted afterwards.

**Result:** every step that does not need the live-room screens passed, with one limit: the grading in step 4 was sent to the server directly, not tapped in the app. T038 stays open for that and for the (ROOM) steps.

Steps 1 and 2 and the first F2 check ran on `12138106`, before `main` was merged. Everything else ran on the merged build `d1afb7b8`. `main` was merged once more after that; that merge changed no file of this feature.

| Step | Result |
|---|---|
| 1. The supervisor sets Al-Mulk 1–15 and Nuh 1–28 | Pass. Far revision was also set, changed and cleared |
| 2. Student A sees both parts under the circle's name; student B sees nothing | Pass |
| 3. Turn filled in from the assignment | Not in this pull request (ROOM) |
| 4. Student A recites only to Ayah 10 and is graded | Pass on the server: 1–15 stays open and 11–15 is left. The grading screen was not used, because the temporary server did not expose its audio port |
| 5. After a skipped turn, 1–15 is still set and 11–15 is suggested. Changing Nuh alone keeps 1–15. Accepting the suggestion saves 11–15 | Pass, as the teacher |
| 6. The grade notification opens the grade 1–10 with 11–15 under it | Pass, with a real push |
| 7. A round without grades in the same session leaves 11–15 open | Pass on the server. The turn screen is (ROOM) |
| 8. Map and statistics are the same before and after setting an assignment | Pass: the server's answers were identical around steps 1 and 5 |
| 9. After the student is removed and added again, the assignment is empty | Pass. The removal was sent to the server directly; the empty card was seen in the app |
| 10. English, dark mode, and 320 dp with 200% text | Pass for student A's view, the grade, and the staff card, open and closed. English was tried in dark mode and Arabic in light mode |

## The two review findings

- **F1:** My progress stayed open in the background while the teacher graded and then changed Nuh. After a tap on the notification, the grade screen and My progress both showed the new range. Done twice on the merged build, with real pushes.
- **F2:** while a range is open, the other parts cannot be opened, Save is off, and the hint shows. "Clear" on another part stays on; it kept the open range, and both changes were saved.
- The suggested rest is off while its own part is open, and on again after closing it.

A turn graded "Repeat" left the part open. The notification and the app's texts followed the language chosen in the profile.

## Pictures

All names are made up.

- [Staff, Arabic](staff-arabic.png): choosing a range, the suggested rest, accepted, saved
- [Student, Arabic](student-arabic.png): My progress, the grade with the next assignment; then the staff card after the student was removed and added again
- [English, dark](english-dark.png): staff card, open range, My progress, grade
- [320 dp with 200% text](large-text.png): staff card in Arabic and English, open range, My progress, grade

They were compared with the sample. The only differences are those listed in the [review record](../first-part-review-2026-12-24.md).

## Seen on the way, not part of this feature

- If the app is opened without internet, it stays signed in but does not know who the person is, and does not ask again when the connection returns. A teacher then misses the staff rows, such as "Circle progress", until the app is restarted (`AuthController._init`).
- The "not available yet" message after a tap on Appearance stays until it is dismissed.
- With 200% text in English, a range can break across two lines ("11–" and "15"). It stays readable.

## Not tried

A real phone, TalkBack, an iPhone, and student B's empty view in English.
