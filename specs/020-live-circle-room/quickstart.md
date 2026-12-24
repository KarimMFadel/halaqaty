# Quickstart: F-020 Live Circle Room

Local setup is in `docs/engineering/development/LOCAL_ENVIRONMENT_RUNBOOKS.md`. Read its
environment inventory before starting a container or an emulator.

## Automated

| Check | Command | Folder |
|---|---|---|
| Room widgets and controllers | `flutter test test/widget/sessions test/features/sessions test/unit/sessions test/core/audio` | `mobile/` |
| Android presses and channel | `./gradlew :app:testDebugUnitTest` | `mobile/android/` |
| Chat unchanged | `flutter test test/widget/chat` | `mobile/` |
| Analyze and format | `flutter analyze`, then `dart format --set-exit-if-changed .` | `mobile/` |
| Queue unit tests | `go test -short ./internal/queue/...` | `backend/` |
| Contract and integration | `make test-contract`, then `go test -tags=integration ./internal/queue/...` | `backend/` |
| Contract file | `make api-lint` | root |

## By hand, one teacher and three students

1. Join from the circle, the calendar, and Home. The main bar never shows.
2. Prepare rounds 1 and 2. Run round 1 with only the main button: grade one, skip one.
3. While a student is chosen, use Choose the next student. The first one keeps their turn.
4. Ask to skip as a student, then start their recitation. The request closes and the turn stays.
5. Press Finish round 1 and start round 2 on two teacher phones together. Round 2 runs, and there is no round 3.
6. Open the microphone, then chat. It stays open. Record a voice message: it closes first.
7. Tap a notification about something else while in the room. The leave question comes first. Tap one about this session: the session page shows, without a question.
8. End the session. The teacher can open Review attendance.

## Real phones only (SC-006)

Calls that ring, ring silently, are declined, and are answered, by mobile network and by one
internet calling app; one network drop; playing a voice message and then reopening the
microphone; the whole session with a screen reader. On Android 11 or older and Android 12 or
newer; iPhone after the first Android release. Record what was not tested.

**The lock-screen notification** (Android 9, and 14 or later, with a screen lock):

1. It shows on the lock screen and makes no sound. On Samsung also with the view style "Detailed".
2. Open from it: unlock, session page, the microphone opens, a second phone hears it. Lock, then close from it: the second phone hears until the unlock, and no longer after it.
3. Cancel the unlock: nothing changes, then or after a normal unlock.
4. Return from the recent apps list: nothing repeats. Swipe it away: it comes back.
5. Locked for 10 minutes with the microphone open, change the turn from another phone: the text changes and the microphone stays open.
6. With the phone's settings page open over the app: a press returns to the same session, once.
7. The "your turn" push beside it. TalkBack reads title, text and button. Large text, and Arabic on an English phone. TalkBack also says the result in the room after the unlock, once.
8. Press open during a call by mobile network, and during an internet call, one that started before joining and one after: it does not open, and the room says why. The same while another app plays sound: that app stops, or the room says why.
9. On the older version, turn the notification's channel off in the phone's settings. Update the app: it stays off.
10. Without the microphone permission, press open: the phone asks on the session page, and agreeing opens it.
11. Leave, join a second session without closing the app: a press acts on the second one.
