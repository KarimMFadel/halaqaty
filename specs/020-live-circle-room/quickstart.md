# Quickstart: F-020 Live Circle Room

Local setup is in `docs/engineering/development/LOCAL_ENVIRONMENT_RUNBOOKS.md`. Read its
environment inventory before starting a container or an emulator.

## Automated

| Check | Command | Folder |
|---|---|---|
| Room widgets and controllers | `flutter test test/widget/sessions test/features/sessions` | `mobile/` |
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
7. Tap a notification while in the room. The leave question comes first.
8. End the session. The teacher can open Review attendance.

## Real phones only (SC-006)

Calls that ring, ring silently, are declined, and are answered, by mobile network and by one
internet calling app; one network drop; playing a voice message and then reopening the
microphone; the whole session with a screen reader. On Android 11 or older and Android 12 or
newer; iPhone after the first Android release. Record what was not tested.
