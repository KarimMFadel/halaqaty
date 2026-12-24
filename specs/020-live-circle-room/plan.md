# Implementation Plan: F-020 Live Circle Room

**Branch**: `020-live-circle-room` | **Date**: 2026-12-21 | **Spec**: [spec.md](spec.md)

## Summary

The live session becomes a full-screen room with fixed controls and one next step for the
teacher. Most of the work is in the Flutter app. The server gains one command (finish a
round), closes a waiting skip request when the recitation starts, and tells teachers which
round is prepared. Decisions and rejected options are in [research.md](research.md).

**Status:** Built and merged (PR 45). The lock-screen notification below was added on 2026-12-24.

## Technical Context

- **Language/Version**: Go 1.26; Flutter 3.47.4
- **Dependencies**: existing Riverpod, go_router, dio, livekit_client, record, just_audio; nothing new
- **Storage**: PostgreSQL, no migration
- **Testing**: Go unit, contract, integration; Flutter unit, widget, integration, visual
- **Platform**: Android first; the iPhone code stays and must compile, and its phone checks come after the first Android release (Karim, 2026-12-23). Arabic RTL first
- **Constraints**: no new phone permission; LiveKit stays in its adapter (ADR-015); audio processing stays off (constitution V)
- **Scale**: 30 students per circle; the server allows 50 entries per round

## Constitution Check

| Gate | Before design | After design |
|---|---|---|
| Approved spec | Pass: Karim, 2026-12-21 | Pass |
| Stack and dependencies | Pass | Pass: call detection uses platform channels, like the microphone permission |
| Roles from PostgreSQL | Required | Pass: finish uses the same manager check as the other queue commands |
| Schema change needs an ADR | Required | Pass: none ([data-model.md](data-model.md)) |
| Contract before code | Required | Pass: [proposal](contracts/queue-changes.md), merged first in the server phase |
| Queue never changes audio | Required | Pass: finish and start touch no media code |
| Test-first, ≥80% Go coverage | Required | In [tasks.md](tasks.md) |
| YAGNI | Required | Pass: no minimising and no new app package. Listening and an open microphone go on while the phone is locked since FR-017a |

## Design: app

New widgets go in `mobile/lib/features/sessions/presentation/room/`.
`session_room_screen.dart` (1,652 lines) keeps the entry point; what remains of the old
layout is deleted when its replacement lands.

1. **One way in.** `openSessionRoom` pushes the room on the root navigator. The four places
   that push `SessionRoomScreen` today use it: create and join in
   `circle_sessions_section.dart`, `calendar_screen.dart`, `circle_retirement_screen.dart`.
2. **One way out.** The room offers `requestLeave()`. The Leave button, Back, and a tapped
   notification all use it.
   - The question is chosen from the participant list. The server is told only after the person
     says yes, because the existing check (`othersLeftWithoutManager`) already records the
     departure of anyone who is not the last teacher. Its answer then settles a race: if they
     have just become the last teacher, the second question appears.
   - Two requests at once share one answer.
   - A tapped notice closes what covers the room, asks, leaves, and removes the room before it
     opens anything. On "Stay" the notice is kept as read in the list and nothing opens.
     Today a record notice inside a room is dropped (`heldByLiveRoom`); that result goes away.
3. **States.** Not started, joining, join failed, live, reconnecting, ended, and removed. Only
   live and reconnecting ask before leaving. Ended keeps Review attendance for teachers.
   The server sends no event for removal or a changed role. Removal is read from the media
   disconnect reason, through the neutral media interface. A role is refreshed whenever the
   room reconnects and after a `403`.
4. **One layout.** Header, one scrolling view, one notice area, then the next step and the
   fixed bar. The bar uses the Scaffold's bottom slot with the keyboard's inset, so floating
   messages from anywhere in the app appear above it and never cover it. The view is one of turn, people, or chat; Back order lives in one function.
5. **Next step.** A pure function maps the queue state to one main button and one beside it
   (spec story 3). It holds every rule, so the widget only draws it.
6. **Student view.** A pure function gives the student's state, how many are before them, and
   whether they can ask to skip.
7. **Chat.** Split `GroupChatScreen` into a page frame and a body. The room shows the body and
   keeps it alive after it first opens, so a draft or a recording survives a change of view.
   The room opens and closes the chat controller, which gives the "new message" sign.
   Messages are marked as read only while chat is visible; today loading them marks them read.
   The page keeps its search and its own exit; the body gets its exit from its parent.
   The composer moves with the body; the normal chat screen does not change.
8. **Voice messages.** A small gate in `mobile/lib/core/audio/` lets chat ask to use the
   sound without knowing about sessions. In the room it closes the microphone, waits until it
   is confirmed closed, and blocks opening until the recording or playback ends. Outside the
   room it does nothing. Each recorder and player holds its own token, and the microphone
   unlocks when the last token is released, also on failure and dispose. Hiding the app stops
   playback too.
9. **Calls.** `AudioInterruptions` is a neutral interface over an event channel in
   `MainActivity.kt` and `AppDelegate.swift`. The room closes the microphone on the first
   event. Playback of our own voice messages is ignored through the gate in item 8, and focus is
   requested again when the gate is released and before the microphone opens.
10. **Queue controller.** Compare versions only within one round, so a new round shows at once
   and an event about a prepared round never replaces the running one. Read the queue again
   after changing a prepared order. Register `queue.round_prepared`. Call finish
    with one idempotency key per confirmation, reused on retry. Stop calling reset.

## Design: the lock-screen notification (FR-017a, 2026-12-24)

The [study](../../docs/engineering/design/lock-screen-microphone-study.md) governs: section 4
for states and Arabic texts, 5 for what happens after the unlock, 7 for the build rules.
No server change.

1. **One notice, computed once.** `liveRoomNotice(state)` is a pure function in `application/`.
   It gives the standing, whether the microphone is open, whether a voice message holds the
   sound, and the button. `studentTurn` moves beside it, because both the card and the notice
   read it, and gains the server's rule for "next".
2. **Two calls to the phone.** `show` asks Android for the session, and for the microphone when
   it is open. `update` changes only the words. The controller calls `show` when the microphone
   changes and `update` when only the notice differs. The words live in `core/audio/`, in both
   languages, and are sent again when the app language changes.
3. **A press.** The notification's touch and its button start `MainActivity` with a random code
   kept in memory. The code gives the command and its session, once; an unknown code does
   nothing. The press waits up to five seconds until the activity
   is resumed and the phone is unlocked. Leaving the app drops it, but being hidden while the phone
   is still locked does not, because Android 15 does that for a moment as the lock goes away.
   Then it goes to the room of that session.
4. **The room.** `SessionRoomPresence` first shows the session page, then closes or opens the
   microphone through the room's own controller. Opening gives a reason when it is refused.
   The result shows in the room's notices, in the room's own dialogs, which have the microphone
   button, or on a card above any other dialog, and a screen reader says it once.
5. **Pages that can cover a live room:** none today, only dialogs, sheets and small menus.
   Attendance opens only after the session ended. A page that covers it later is closed through
   its own Back handling; if it stays, the press is dropped.
6. **A call holds the audio.** Before opening, the app asks Android: a ringing or answered call,
   an audio loss not given back yet, or a refused request for the audio means no.
   After a lasting loss, such as a music app, Android never tells when it is over, so the press
   asks for the audio, and Android then stops the other app. **Known limit against FR-017:** Android
   may also give the audio during an internet call that started before the person joined, during
   a voice message, or that took the audio for good. The microphone then opens and the call may
   lose its sound. A phone check decides whether more is needed.
7. **Channel.** A new one at normal importance without sound or vibration, because Android 14
   hides quiet ones on the lock screen. The old one is deleted, unless the person changed it.

| English | Title | Text when the microphone is closed |
|---|---|---|
| Reconnecting | Reconnecting… | Your microphone is off. |
| Reconnecting failed | Connection lost | Tap here to open the session. |
| Asked to speak | The teacher is asking you to speak, or The supervisor | Your microphone is off. Turn it on to speak. |
| Reciting | It is your turn now | Your microphone is off. Turn it on to recite. |
| Chosen | Get ready, it is your turn | Your microphone is off. Turn it on when you are ready. |
| Next | You are next | Get ready, your turn is coming up. |
| Muted | Your microphone was muted | You can turn it on again. |
| Audio taken | Your microphone was turned off | A call or another app used the audio. |
| Listening | You are in the session | Your microphone is off. You can still listen. |

Open: "Your microphone is on.", and for listening the title "Your microphone is on" with
"People in the session can hear you." Voice message: "Your microphone is off during the voice
message." Buttons: "Turn on microphone", "Turn off microphone".

After a press: "Turning on your microphone…"; "Your microphone was turned off"; "Your microphone did not turn on because the
connection was lost. Turn it on when you are connected again."; "Your microphone did not turn on
during the voice message. You can turn it on when it ends."; "Your microphone did not turn on because a
call or another app is using the audio. Try again when it ends."

**Tests.** Plain JUnit covers the codes, the waiting press, the choice of channel and whether the
audio is taken; the rest of
the Android side needs a phone or the emulator (`quickstart.md`). Dart covers the rest.

## Design: server

1. **Finish.** `POST /sessions/{id}/queue/rounds/{roundId}/finish`. In one transaction it locks
   the session, checks that this round is active and at the expected version, finalizes it
   under the session policy, and starts the lowest prepared round if there is one. A changed
   or finished round gets `409` and nothing changes. The role and an active session are
   checked after the lock (`lockSessionAsManager`). A repeat with the same key returns the
   current round, and `409` if the key belongs to another round.
2. **Reset.** Compare the version the client already sends, passed apart from the prepare input. Older apps keep using it.
3. **Skip requests.** A new request is accepted only while the entry is waiting, under the same
   session and round locks as Start. Start declines a pending request in its transaction, with
   the teacher as the decider, and emits the existing `queue.opt_out_declined`.
   The decline is audited after commit, like the other outcomes. A repeat with the same key
   returns the first result. Without a key, a pending or approved request is returned, and a
   student whose request was declined may ask again while waiting, as today.
4. **Prepared round.** The queue state for teachers gains `next_prepared_round`. Preparing a
   round while another runs emits `queue.round_prepared` to teachers only.
5. **Early finish.** Skipped entries gain `skipped_by_finish` (see [data-model.md](data-model.md)).

## Delivery order

| Step | Content | Needs |
|---|---|---|
| 1 | Room shell, one way in, one way out, states | Nothing |
| 2 | Student view | 1 |
| 3 | Server: finish, reset check, skip requests, prepared round | The erased-person changes committed on `007-completion` |
| 4 | Teacher's next step and Manage round | 1, 3 |
| 5 | Chat, people, and voice messages | 1, the phone trial (T040), and the main session's chat changes |
| 6 | Calls and lost connection | 1, 5 |
| 7 | Pictures, documents, attack review, merge | All |

The server is released before the app. An older app keeps working with it.

## File ownership while two sessions work

This branch owns `specs/020-live-circle-room/` and `mobile/lib/features/sessions/`. The main
session is changing `backend/internal/queue/`, `backend/internal/sessions/`,
`backend/internal/chat/`, and both canonical contract files. Step 3 starts after those
changes are committed and merged into this branch. The main session also agreed that this
branch edits `main.dart`, `router.dart`, the notification, retirement, and calendar screens,
`core/audio/`, and the two native entry files. The chat screens wait for its message.

## Risks

| Risk | Answer |
|---|---|
| A call is not detected on some phones | On Android, FR-017a replaced closing when the app is hidden (`research.md` section 11). Real phones are tested before the feature is called done (SC-006) |
| Playing a voice message changes the phone's audio mode and the circle goes silent | A throwaway trial on Android comes before step 5 (T040). If it fails, voice messages wait until the person leaves, and Karim decides |
| Splitting the chat breaks the normal chat screen | Its existing tests must pass unchanged |
| 200% text on a small phone leaves little space | The header may shrink to one line while chat is open; pictures at 320 dp decide |
| Many tests change at once | All three Flutter test layers change in the same step as the screen |

**Rollback:** no data changes, so either side can be rolled back alone. A new app on an old
server cannot finish a round, so the server is rolled back only after the app.

## Project Structure

```text
specs/020-live-circle-room/            plan, research, data-model, quickstart, contracts, tasks
mobile/lib/core/audio/                 voice-message gate, call interruptions
mobile/lib/features/sessions/          room widgets, controllers
mobile/lib/features/chat/presentation/ chat body split from its page
mobile/android, mobile/ios             interruption channel
backend/internal/queue/                finish, reset check, skip requests, prepared round
docs/contracts/                        openapi.yaml, ws_events.md
```

## Complexity Tracking

None.
