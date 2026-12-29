# Independent reviews (T028, PR 128)

**Date:** 2026-12-26. Independent agent reviews. On 2026-12-29 Karim accepted them in place of his own review of access (T007), and PR 128 was merged. One reviewer covered all the areas, twice.

| Code | Verdict | Score |
|---|---|---|
| `ea56bd7f` | Accept after fixes. Access is sound | 90 |
| `4ab1946e` | Accept. Nothing that must be fixed | 95 |

## Findings

| Finding | What became of it |
|---|---|
| Must fix: a report could be opened while an attendance correction was being saved, or after a load that failed, and still show the old value | Fixed in `4ab1946e`: a report opens only from current records, and "Retry" shows after a failure. Tests: `session_summary_test.dart`, `attendance_controller_test.dart` |
| The privacy text left out the circle's name, the session's day, and the words that staff add | Fixed in `4ab1946e`, in both languages and in SP-014 of the store review |
| iPhone: "Save Image" in the share list would probably close the app | Left out of the list in `4ab1946e`. Seeing it on an iPhone waits with the other iPhone checks |
| The ten-minute deletion may not run while another app is in front | Fixed in `4ab1946e`: old pictures are also deleted when the app comes back. FR-016 and SC-005 say what is guaranteed |
| Second review: a correction for another student, made while one was being saved, was dropped without a word | Fixed after `4ab1946e`: nobody can be corrected until the save ends. Test: `session_summary_test.dart` |

## Accepted for now

- The new request also returns the teacher's stored notes, to staff who can already read them elsewhere.
- A very long report is drawn narrower, to stay inside the size limit for a picture.

## Left for later

- The line about a failure is at the top of the summary, so it can be off screen in a long list.
- The ten-minute deletion can run late after the phone slept.
