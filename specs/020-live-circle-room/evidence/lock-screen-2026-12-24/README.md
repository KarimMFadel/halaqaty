# Lock-screen notification: evidence, 2026-12-24

FR-017a and FR-008 as amended (tasks T058 to T066). T067, the phone checks, is open.

## Emulator (Android 15, PIN lock, app in Arabic, phone in English)

A temporary build showed the real room and the real notification over fake media and a fake
server. So these checks prove the notification, the unlock and the room, not that anybody hears.

| Check | Result |
|---|---|
| Shows on the lock screen, without sound (importance 3, no sound, no vibration) | Pass |
| The words change while the phone is locked: "in the session", then "the teacher asks you to speak" | Pass |
| Open: the PIN is asked, then the session page opens the microphone once ([picture](open.png)) | Pass, after the fix below |
| Close: still open until the PIN, then closed, and the room says so ([picture](close.png)) | Pass |
| Cancelled PIN, then a normal unlock: nothing happens to the microphone | Pass |
| A touch from the home screen: the session page, and the microphone does not change | Pass |
| Returning to the app later: nothing repeats | Pass |
| Swiped away: it is there two seconds later | Pass |
| The button with the phone unlocked: opens at once | Pass |
| An emulated ringing call: opening is refused; after the call it opens | Pass |

**Found and fixed here.** While the lock goes away, Android 15 shows the app, hides it for about
60 ms and shows it again. The first build took that for leaving and dropped the press, so the
session page opened but the microphone did not. No earlier test or review saw it. A press now
survives being hidden while the phone is still locked, for up to five seconds.

**Not tried:** a real phone, Samsung, Android 9 to 14 and 16, a second person hearing, a real or
internet call, ten minutes locked, TalkBack, large text, the "your turn" push beside it, the
upgrade over an older channel. They are the steps in `quickstart.md`.

## Attack review

Reviewers who did not write the code; first round, then a second after the fixes.

| Reviewer | First | Second |
|---|---|---|
| Architecture, Android, security | 84% | 93% (20.5 of 22) |
| Flutter | 82% | 91% (15.5 of 17); its one open point was fixed afterwards |
| Requirements and documents | 87% | 100% (27 of 27) |
| UX, accessibility, Arabic | 86% | 96% (13.5 of 14) |
| Google Play and Apple | 92% | 100% (13 of 13) |

The Android reviewer also read the fix above: no must-fix, still 93%.

## Gates

| Gate | Result |
|---|---|
| `flutter test test` | 2233 passed at `8f779100`, with `main` merged |
| `flutter analyze`, `dart format` | 0 issues, 0 changed, at the same commit |
| `:app:testDebugUnitTest` | 13 of 13, with the fix |
| `flutter build apk --debug` | Built, with the fix |
| `gitleaks` on the staged changes | No leaks |
| `flutter test integration_test/`, visual suites | Not run here; CI runs the first. No finder in them reads the changed texts |
| Go and OpenAPI gates | Not run: no server or contract change |

## Samsung phone

Galaxy J7 (Android 9, pattern and fingerprint), 2026-12-24, with the code on `main` after the merge.
A separate trial app ran the real session page and notification over fake audio, so nobody was heard.

| Step | Result |
|---|---|
| Lock screen set to "Icons only" | Only our icon shows. One touch on it shows the words and, expanded, the button |
| Lock screen set to full notifications | The words show at once: [picture](samsung-open-microphone.png) |
| The teacher asks for speech while locked | The words change: [picture](samsung-asked-to-speak.png) |
| Press "open" while locked | The phone asks for the unlock. The microphone stays closed until it, then opens on the session page |
| Press "close" while locked, app behind Home | Pressed and unlocked by hand. The microphone closed 0.06 s after the lock went away, on the session page |

Not tried on this phone: a cancelled unlock, a real voice heard by somebody else, calls, ten minutes
locked, and TalkBack. T067 stays open for them.
