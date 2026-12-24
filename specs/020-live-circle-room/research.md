# Research: F-020 Live Circle Room

Read from the code on `007-completion` at `130561f` on 2026-12-21. Nothing was run on a phone.

## 1. Finishing a round

- **Decision:** a new finish command that names the round. Reset only gains its missing version check.
- **Why:** reset always creates a round, so it cannot mean "only finish". A separate path keeps older apps working.
- **Rejected:** an optional body on reset, because one command would then have two meanings; prepare followed by reset, because it leaves an extra round.
- **Fact:** `ResetQueue` validates `expected_version`, but `prepareInput` drops it.

## 2. Preparing after every turn has ended

- **Decision:** "Prepare a new round" only prepares. The main button then becomes "Start round *n*".
- **Why:** the first round stays active until finished (FR-013), and two clear steps need no extra command.
- **Rejected:** calling reset here, because another teacher may have just prepared a round, and an extra one would appear.

## 3. Skip requests and the start of a recitation

- **Decision:** Start declines a pending request, using the existing `declined` status and event.
- **Why:** the student already sees "your turn is kept" for that event, and no new status means no migration.
- **Fact:** `Request` reads the entry before it locks the session policy, so a start can slip between. The new check reads the entry after the session and round locks, in the order used by `Start` and `decide`.

## 4. Telling a rejoined student why their turn ended

- **Decision:** compare two existing timestamps (see [data-model.md](data-model.md)).
- **Why:** finishing sets both in one transaction, so they are equal. No column is needed.
- **Limit:** once the next round runs, the queue state no longer returns the old round. The student then sees their new place, which is what they need.

## 5. Full screen

- **Decision:** push on the root navigator.
- **Rejected:** a go_router route, because a deep link into a live room is not wanted, and `go` would remove the room; hiding the bar with a flag, because other tabs would still be reachable by Back.

## 6. Leaving by a tapped notification

- **Decision:** callers ask the room first. `PopScope` cannot help, because `router.go` replaces the pages without a pop. Record notices use `router.push`, which would leave a dead room underneath, so the room is removed first.
- **Since 2026-12-24:** a notice about the same session returns to the session page instead (item 12).

## 7. Detecting a call

| Phone | Signal |
|---|---|
| Android | A focus request of our own, made after the room connects. Loss of focus closes the microphone. On Android 12 or newer, a change of audio mode to ringing or in a call is a second signal |
| iPhone | `AVAudioSession.interruptionNotification` |

- **Why:** LiveKit and flutter_webrtc take audio focus on Android with an empty listener. A phone-state permission is excluded by FR-017.
- **Not proven:** that our focus request leaves LiveKit's playback alone. The first task of that phase tests it on a phone, and the design changes if it fails.
- Short notification sounds ask others only to lower their volume. That signal is ignored.
- `just_audio` and `record` take permanent focus, which ends our own request. It must be made again afterwards.
- LiveKit already sets the in-communication mode, so that mode alone does not prove an internet call.
- **Phone result, 2026-12-23 (Android 14):** a ringing and a declined mobile call closed the microphone with the reason. Playback of the others went on in the session. While in the room, this mode also makes other apps refuse to record. An answered call and iPhone were not tried.

## 8. Voice messages in the room

- **Decision:** an app-wide gate with a default that does nothing, replaced while a room is live.
- **Rejected:** chat importing the sessions feature, because it would tie the two together.
- **Risk:** `just_audio` activates its own audio session, which on iPhone falls back to a playback-only mode. The microphone may then fail to reopen. Recording changes the iPhone session as well.
- **Phone result, 2026-12-23 (Android 9):** the microphone reopened after recording and after playing, and was heard. iPhone was not tried.

## 9. New message sign

- **Decision:** open the group chat controller when the room goes live, and count messages from others since the chat was last visible.
- **Fact:** `GroupChatController.open` and its live updates call `markGroupMessageRead` for every message. Opening it for the sign alone would mark unseen messages as read, so reading must follow visibility.

## 10. The circle drawing

- **Decision:** seats are the round's students and the teachers present. Up to 12 seats are drawn; beyond that, the current person, those nearest in order, and a count.
- **Why:** 12 seats of 36 dp fit a 216 dp ring. The full order stays in the list.

## 11. The microphone while the phone is locked (FR-017a, 2026-12-23)

- **Decision:** one Android foreground service of our own. It has the media playback type while the person only listens, and adds the microphone type while their microphone is open. It holds a partial wake lock, at most six hours, because nothing else keeps a locked phone awake when nobody speaks.
- **Order:** the microphone type is taken before the capture starts, while the app is on screen. Android refuses it to a hidden app, so a refusal closes the microphone when the app is hidden, as before.
- **Rejected:** a foreground-service package, because one small Kotlin file is enough; the phone-call type, because the room is not a call and other rules would follow; one service type for both states, because it would claim a microphone that is closed.
- **Blocked notifications:** the microphone stays open all the same (Karim, 2026-12-23). Android does not need the notification to keep it. Only Android's own microphone icon then shows it, on Android 12 and later.
- **Audio mode, not changed here:** LiveKit holds Android's call mode for the whole session, so WhatsApp refuses to record a voice message even with the microphone closed. LiveKit 2.15.0 can change the mode only by handing over all of its audio session: focus, speaker routing, and release on leaving. A trial of that caused races that could leave a microphone open under a notification saying it is closed, so it was removed. It needs its own work, on a phone with WhatsApp and Bluetooth.
- **This replaces** the plan's answer that closing when the app is hidden stays.

## 12. The lock-screen notification (FR-017a, 2026-12-24)

- **Decision:** the state on the lock screen, and one button that unlocks, opens the session page, then acts. Evidence, other apps and sources are in the [study](../../docs/engineering/design/lock-screen-microphone-study.md).
- **Replaces** in item 11: the notification's direct mute. The internal path that closes a microphone Android refuses stays.
- **Rejected:** acting from outside without an unlock, because anyone holding the phone could send the person's voice; a plain "open" command, because any app can start `MainActivity`; a media or call style, because they bring other buttons.
- **Rejected:** Robolectric for the Android tests. It is a large dependency for one file; plain JUnit covers the rules that hold decisions.
- **Known limit:** an app the person allowed to read notifications can press their buttons, here as in any app. The microphone then opens only on screen, on an unlocked phone.
- **iPhone:** unchanged; the check for a call that holds the audio is Android only for now.
