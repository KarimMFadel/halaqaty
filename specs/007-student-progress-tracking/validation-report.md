# F-007 Validation Report

**Date:** 2026-12-20. **Code checked:** app `2741689`, backend `cea3e2e`. **Result:** built and checked on the emulator. Not released.

## Passed

| Check | Result | Code checked |
|---|---|---|
| Go unit, contract, and integration tests | Pass; coverage 82.34% (floor 80%). One test had an incomplete setup in the full run; it was fixed and its package passed again | `cea3e2e` |
| `make release-check` | Pass | `cea3e2e` |
| Go lint with CI's version, 2.12.2 | 0 issues | `cea3e2e` |
| Go format | Pass | `cea3e2e` |
| OpenAPI lint | 0 errors | this commit |
| Flutter unit and widget tests | 1,465 passed | `2741689` |
| `flutter analyze` and `dart format` | Pass | `2741689` |
| Device journeys on `emulator-5554`, with a disposable backend, PostgreSQL, MinIO, LiveKit, and real Firebase sign-in | 54 of 54 in 30 files, 0 skipped | `2741689`; the later backend fix is covered by integration tests, not by another device run |
| Firebase accounts left over after the device runs | 0 | counted after the last run |

Automated tests cover 70 of the 75 scenarios in [quickstart.md](quickstart.md). The other five need real phones.

## Found by the device runs and fixed

- Inside the new room cards, the student's opt-out button had no name for a screen reader. Every room and chat button built the same way was fixed.
- The attendance correction dialog overflowed with large text, and its text controller was used after it was disposed.

## Found by the last attack review and fixed

Independent review of `467e879`, with no must-fix findings. Before the fixes it rated access 85%, data integrity 85%, concurrency 70%, and tests 75%.

- A student closing their account at the same moment could still enter a round or an attendance list.
- A supervisor removed while their request waited could still complete a turn with a grade.
- A prepared order could not be changed after one of its students left the circle or closed their account.

Two small limits remain. A role is read without locking the membership, so a removal that commits at the same moment can follow the last action. Starting or advancing a turn does not recheck the role after waiting.

## Decided after the review

Karim decided on 2026-12-20 that nobody gives or changes the grade or note of their own recitation, for example after becoming a supervisor. The server returns `403`, and the app offers neither action on one's own turn. A turn in a round without grades can still be finished. A second attack review found no way around it.

## Not checked

- Real phones: scenarios 24, 28, 29, 30, and 65, which cover what others hear, the permission prompts, sound quality, a network drop, and leaving the room (T015).
- The Android audio source comparison, and LiveKit refusing a server-side unmute (T015).
- iOS, and delivery of a real push notification.
- A person using a screen reader. Automated tests check names, roles, and live regions only.

## Known limits

- At 320 dp wide with 200% text, "Mark all read" hides the Notifications title, and participant names wrap inside a word for staff. Both screens still work.
- A grade on a long range counts for every Surah in it until [ADR-034](../../docs/engineering/architecture/adr/ADR-034-grading-level-and-surah-grades.md) is built.

## Before release

1. Done 2026-12-21: Karim looked over the changed files and accepted the independent agent reviews of PR 35 in place of a line-by-line deep review. The 30-day erasure code came later and is not covered.
2. The phone checks above.
3. Run migrations `000025` to `000029`, with `make release-check` passing, before the new backend starts. Replace every server, then release the app.
