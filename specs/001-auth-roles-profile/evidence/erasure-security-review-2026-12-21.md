# Security review of the 30-day erasure (T123–T131, T142)

**Date:** 2026-12-21. An independent agent review, before T137. It does not replace T137.

| Round | Code | Verdict | Score |
|---|---|---|---|
| First | `2d82cc5..ae6453e` | NOT READY | 14.5 of 18, 81% |
| Re-review | `ae6453e..98210a0` | READY WITH MINOR IMPROVEMENTS | 17 of 18, 94% |

## Findings

| Finding | Fix | Status |
|---|---|---|
| Staff could write notes and reasons about an erased person, and nothing removed them | `249153d`: lock the person's row first, then refuse new text | Fixed |
| Two worker runs close together could clear the UID before a registration checked earlier had finished | `895b54b`: wait 10 minutes by the database clock | Fixed |
| A file stored without its row cannot be found by erasure | `e29fd51`: clean up when the storage call fails | Partly fixed |
| A worker that never finishes a run looked healthy | `5760244`: `LastMeasuredUnix` and its alert | Fixed |

## Known limits

- A crash between storing a file and writing its row leaves a file nothing can find. So can a storage call that finishes saving after it timed out.
- A crash after Firebase removes the identity, but before the time is recorded, lets the next run clear the UID at once.
- Attendance corrections always need a reason, so an erased person's attendance can no longer be corrected. With a kept name it can: Karim decided this on 2026-12-21.

## Not verified

Real Firebase, real two-server timing, the versioned MinIO tests in the reviewer's run, and the full quality gates.
