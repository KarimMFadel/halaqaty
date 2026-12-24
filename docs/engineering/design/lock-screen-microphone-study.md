# Lock-screen microphone study

**Status:** draft, not approved. Nothing new is built. Corrected after an attack review (section 11).
**Date:** 2026-12-24. Describes the app at `9d1c39b`. No phone or emulator was used; section 9 lists what a phone must still show.
**Sample:** [lock-screen-microphone-sample.html](lock-screen-microphone-sample.html) (draft pictures, Arabic, light and dark)

Karim's idea: during a live session, a locked phone shows a clear notification, like a
Quran player's. It says the person is in the session, and a button closes the microphone
and, if possible, opens it, without unlocking the phone.

## 1. Short answer

- **Close from the lock screen: already built** (PR 93). The notification is just hard to see.
- **Why it is hidden:** we post it as a quiet notification. Android 14 and later hide quiet
  notifications on the lock screen by default. A small change should fix this.
- **Open from the lock screen: Android allows it**, because the person taps our
  notification. It still needs proof on phones.
- **It needs Karim's decision.** F-020 FR-017a says "Nothing opens a microphone in the background".
- **Recommendation:** make the notification visible first. Then add opening with two taps
  ("open", then "yes, open"), normally without unlocking. Some phones need one more touch to
  expand the notification, and a phone may still ask for unlock.

## 2. What exists today

| Fact | Where |
|---|---|
| A foreground service keeps the session heard while the phone is locked | `LiveRoomService.kt` |
| Two texts only: microphone open, or listening | `live_room_service.dart` |
| A close button, only while the microphone is open. Closing removes the button | `LiveRoomService.kt`, `build` |
| Text readable on the lock screen; it names no circle and no person | `VISIBILITY_PUBLIC` |
| Quiet channel | `IMPORTANCE_LOW` |
| The Android microphone right is taken only while the microphone is open | `display` |
| Closing stops the recording itself, not only the sending (read in LiveKit 2.15.0; not measured) | `stopAudioCaptureOnMute` |

**Gap found:** while the room shows "reconnecting", the notification still says "people in the
session can hear you". The sound may still work then, but nobody knows, and the room avoids
saying it. Step 1 should use the neutral "your microphone is open".

## 3. Why it did not show on the lock screen

| Phone | Reason | Can the app change it? |
|---|---|---|
| Android 15 emulator | Android 14 to 17 hide quiet notifications on the lock screen unless the person allows them [S1]. This matches what was seen | **Yes.** Post it at normal importance with no sound and no vibration |
| Galaxy J7, Android 9 | Most likely Samsung's "icons only" lock-screen style. Samsung's code is closed, and the only source is a news article [S2], so this is not proven | **No.** The person changes it: Settings, Lock screen, Notifications, View style, Detailed |

- The importance of an existing channel cannot be raised in code [A5], so the app needs a new channel. Two traps: Android 12 and later refuse to delete a channel while its notification is showing [S1], so the old one goes before the service starts; and if the person had blocked the old channel, the new one must stay blocked.
- `VISIBILITY_PUBLIC` decides what the text shows, not whether the notification appears.
- The person always has the last word: they can hide lock-screen notifications or block ours.
  On Android 13 and later, a refused permission leaves no notification at all [A6].

## 4. Can a button open the microphone while locked?

**Yes, by the documentation.** Normally an app in the background gets no microphone.
Android lists exceptions, and one is a service that "starts by interacting with a notification" [A1].

| Android | What the rules say |
|---|---|
| 9, 10 | A foreground service may record |
| 11 to 13 | Also needs the microphone service type and the right to use it |
| 14 to 16 | The same, but a missing right causes an error, which our code already catches |
| 17 | Its page also counts a notification tap as the person's own action [A7]. Its service code was not read |

- **The right is there twice.** That page speaks of *starting* a service, and ours is already
  running. In Android's source (11 to 16), our service gets the right when it starts on screen and
  keeps it until it stops; a tap on the notification gives it too [S1]. This is a reading of code, not a test.
- **So Android will not protect the person from our own mistakes.** A bug in our code could open
  the microphone while the phone is locked. Our rules and tests are the protection.
- **A silent failure is possible.** LiveKit only logs some failures, so the app could say
  "open" while sending silence. Tests must listen on a second phone.
- **Unlock can be required** for one button from Android 12 [A2]. On 9 to 11 the button must
  open the app instead, which asks for unlock. Even when we do not require it, the phone may decide to ask [A2].

## 5. Options

| | On the lock screen | Buttons while locked | Google Play | Effort | Side effects |
|---|---|---|---|---|---|
| **Ordinary notification** (recommended) | Yes, at normal importance | Yes, but it may need to be expanded first | No ban found; needs the section 8 work | Small | None found |
| **Media player** (`MediaStyle` with a media session) | In the media area | Yes, but the first button is always play/pause [A3] | No ban found; a play button that moves the microphone would mislead | Medium to large | Sits beside the Quran player and may take its headset buttons |
| **Phone call** (`CallStyle`) | Follows importance, like the others | Yes, with a forced "Hang up" [A4] | Not banned; meant for calls. The `phoneCall` type would be false for us | Medium | Looks like a phone call |
| **Quick Settings tile** | In the pull-down panel, if the phone allows it | Yes | Allowed | Medium | The person must add it by hand |

**Why not copy the Quran player exactly.** Its look comes from a media session. That puts
us in the same place as the Quran app and could disturb it, against Karim's wish.

**What we lose.** Only media-style notifications can show buttons while collapsed [A8].
Ours may need one touch to expand. If phones show that this is a real problem, the
fallback is `MediaStyle` as a layout only, with no media session. Android 15 then does not
treat it as a player [S1]. Its collapsed buttons are icons without words, which is worse
for clarity, so it is not the first choice.

**Other apps recording.** None of these options changes this. WhatsApp still refuses to
record during a session, even with our microphone closed, because LiveKit holds Android's
call mode (`specs/020-live-circle-room/research.md`, section 11). It stays separate work.

## 6. Preliminary design

### Step 1: visible, with close (small)

Normal importance, no sound, no vibration, and the neutral text while reconnecting. It changes
no rule, but it still needs an F-020 task, tests, and an update to `research.md` section 11.

### Step 2: open (medium, only if Karim agrees)

1. "Open microphone" appears only when opening is allowed. Otherwise there is no such button,
   and a tap on the notification opens the app.
2. The first tap changes the notification to "Open the microphone? People in the session will hear you."
3. "Yes, open" opens it. "Cancel", or 20 seconds without a tap, goes back. The time is longer
   if the person asked Android for more time.
4. After the buttons change, taps are ignored for one second. Without this, a quick double tap
   could open the microphone, because the new button appears under the finger.
5. Any change cancels the question: a teacher mutes, the connection drops, a voice message
   starts, a call comes, or the session ends. A late "yes" is refused.
6. It shows "opening" until the microphone is really open, and says so if it failed.

**Opening is allowed only when all of these are true:**

- the room is connected, and no voice message is recording or playing (FR-017, FR-019);
- the room is the screen on show in the app. If the person left another page of the app over it, FR-017 keeps the microphone closed;
- this account, on this phone, accepted the explanation that mentions this button. Android's permission alone is not enough, because voice notes ask for the same one;
- Android's permission is still given. The button only checks it and never asks for it.

**Work in the code:** `LiveRoomService.kt`, `MainActivity.kt`, `live_room_service.dart`,
`session_room_controller.dart`, `session_room_presence.dart` and tests. The rules stay in Dart,
because there are no Kotlin tests today. The app takes the microphone right before opening and shows
"open" at the same moment; these two must be separated. When Android refuses, today's
code returns silently to "listening"; it must say that opening failed. "Open" and "close" are two
separate commands. No LiveKit file changes, so ADR-015 is untouched.

**Tests to write:** a late "yes" after a mute, an end, or a new session; the time limit; the
double tap; another page over the room; a voice message; lost connection; refusal; "opening"
never says "open"; and the new channel, also when the old one was blocked.

### What it says

| State | Title | Text | Button | Step |
|---|---|---|---|---|
| Microphone open | ميكروفونك مفتوح | المشاركون في الجلسة يسمعونك. | إغلاق الميكروفون | exists |
| Listening | أنت في الجلسة | ميكروفونك مغلق، والاستماع مستمر. | none today; فتح الميكروفون in step 2 | exists, 2 |
| Reconnecting | جارٍ إعادة الاتصال | ميكروفونك مفتوح. / ميكروفونك مغلق. | إغلاق الميكروفون, only if open | 1 |
| Reconnecting failed, sound may still work | انقطع الاتصال | افتح التطبيق للمحاولة مرة أخرى. | إغلاق الميكروفون, only if open | 1 |
| Question | فتح الميكروفون؟ | سيسمعك المشاركون في الجلسة. | إلغاء · نعم، افتح | 2 |
| Opening | جارٍ فتح الميكروفون | لحظة من فضلك. | إلغاء | 2 |
| Opening failed | تعذر فتح الميكروفون | حاول مرة أخرى. | فتح الميكروفون | 2 |
| Explanation or permission missing | أنت في الجلسة | افتح التطبيق لتشغيل الميكروفون. | none | 2 |
| Muted by a teacher or supervisor | تم كتم ميكروفونك | يمكنك فتحه مرة أخرى. | فتح الميكروفون | later |
| A call or another app took the audio | تم إغلاق ميكروفونك | مكالمة أو تطبيق آخر استخدم الصوت. | فتح الميكروفون | later |
| Your turn | دورك الآن | ميكروفونك مغلق. / ميكروفونك مفتوح. | open or close | later |
| Asked to speak (20 seconds) | المعلم / المشرف يطلب منك التحدث | ميكروفونك مغلق. | فتح الميكروفون | later |
| Session ended, left, removed, or sound lost for good | the notification is removed at once | | | exists |
| Notifications blocked | nothing can show; the room says so (SP-013, item 3) | | | before release |

Until the "later" rows are built, those moments show the ordinary listening text.
"Your turn" already has its own push from F-008. Saying why the sound was lost for good is also later.
New wording is a proposal for Karim, approved together with step 2.

### Reading it easily

- The title carries the state, so cut-off text at large sizes loses only the explanation.
- The state is in words and in the icon shape, never only in colour.
- Each button names its action in full, because TalkBack reads it aloud.
- Text follows the app's language. The place of the buttons probably follows the phone's language.

## 7. Privacy and safety

- **May show:** in a session, microphone state. **Never:** circle, names, surah, grades, or that someone was removed.
- **Pocket or accidental taps:** the second tap, the one-second pause and the time limit protect against most of them.
- **Someone else holding the phone** could open the microphone. It stays open until somebody
  closes it. The whole circle, which may include people aged 13 to 17, would hear that person or a private family
  conversation, and it would look like the owner did it. Two taps do not stop this. Only
  unlocking does, and only on a phone that has a screen lock.
- **Children** at home may also hold the phone, although accounts are 13 and over (OQ-069).
- We never ask for unlock to close.

| How to open | Protects from | Costs |
|---|---|---|
| One tap | Nothing | Accidental opening is likely |
| **Two taps, normally no unlock** (recommended) | Accidents | A stranger holding the phone can still do it |
| Unlock first | Accidents and strangers | Hard for a student holding a mushaf; not what Karim asked for |
| Unlock first, with a setting to skip it | Strangers, unless the person chose to skip | One more setting to build and explain |

**The agents disagreed.** Store compliance prefers unlock, for safety; it found no written
rule that requires it. UX prefers two taps, because a reciting student often holds a mushaf.

## 8. Google Play and iPhone

- No rule found forbids opening by the person's own tap. Closing alone also passes. Step 1 adds no new duty.
- **Already missing before any release** (SP-013, SP-008): the explanation screen before the first microphone use, the declaration with two videos, the privacy policy, the Data safety form (voice recordings, collected, for the app to work), the message in the room when notifications are off, and the battery (wake lock) check.
- **If opening is added:** the explanation, declaration, privacy policy and video must include it. Proposed words for the explanation: "You can also turn it on from the session notification, normally without unlocking. Anyone holding your phone could do this, and your circle would hear people nearby." Everybody accepts this text once inside the app before the button appears. The question in the notification does not count as consent.
- Do not hold the microphone right while the microphone is closed: store compliance reads that as a break of the "only as long as needed" rule.
- The notification comes back today after a swipe. No ban was found, but bringing it back only while the microphone is open respects the person more. Decide this in planning.
- How Google's reviewers will judge a lock-screen open button cannot be known in advance.
- **iPhone, later:** a Live Activity button or PushToTalk may do something similar. Neither was studied for a group room.

## 9. Open checks (need a phone; none was run)

1. Android 14 or later, default settings, screen lock on: the notification shows, makes no sound, and closes the microphone without unlocking.
2. Galaxy J7: before and after changing the Samsung view style. Is the button visible without expanding?
3. After closing: Android reports no recording.
4. Step 2, on Android 9, 11 to 13, and 14 or later: enter muted, lock for 10 minutes, open, and **listen on a second phone**. Repeat five times. Does any phone ask for unlock?
5. Step 2: after the first tap, does the notification stay expanded so "yes" is visible? A quick double tap must open nothing.
6. Step 2: permission removed, reconnecting, voice message, and Android's microphone switch turned off.
7. TalkBack: the question is announced, and there is time to answer. Arabic app on an English phone: order of the buttons.
8. A Quran player keeps its own controls and headset buttons.

Karim asked for no more phone-call tests, so none is listed.

## 10. Where it belongs, and where else

**An amendment to F-020 FR-017a**, through Spec-Kit, not a new feature. Step 1 is a fix inside the
current rule. Step 2 replaces one sentence; proposed: "Nothing opens a microphone by itself. In the
background, only the person's own confirmed action on the session notification opens it, and only
when FR-017 and FR-019 allow it." OQ-038 (only the participant opens their microphone) stays; the
app cannot prove who tapped a locked phone.

| Journey step (both languages) | Change |
|---|---|
| T-11, "Phone locked or another app open" | Yes, in step 2: the notification can also open it |
| T-11, "Request to speak" | Only if the "later" text is built |
| T-11, "Connection", and S-03 | None |

| Other place | Answer |
|---|---|
| Notification shade over other apps | Yes, it is the same notification |
| Android 16 "Live Update" (top of the lock screen) | Later, small. A running session may qualify, but Google says it is not for quick access to app features [A9] |
| Headset button | Later, close only; it may conflict with the Quran player |
| Quick Settings tile, watch | Later, if people ask |
| Home widget, floating bubble | No |

## 11. Attack review

Three agents who did not write the draft reviewed it on 2026-12-24. All three said **NOT READY**
for the first version. All agreed with the direction. Their must-fix points are corrected above.
Nobody has reviewed the corrected version again.

| Reviewer | Met / Partial / Missing / Can't verify | Score of the first version |
|---|---|---|
| Tech lead and architect | 6 / 8 / 3 / 2 | 53% |
| Store compliance | 5 / 9 / 1 / 1 | 59% |
| UX and requirements | 6 / 4 / 0 / 0 | 80% |

What they found, and what changed:

- A quick double tap could open the microphone. Added the one-second pause.
- Nothing cancelled the question when a teacher muted or the session ended. Added rule 5.
- The button could open the microphone while another page of the app covered the room, against FR-017. Added the condition.
- The first draft promised "open" only when really open, but today's code shows it earlier. Listed as work.
- The first draft said the connection states wrongly. Split into two rows.
- Android does not guard against our own mistakes here. Said clearly in section 4.
- Data safety was missing, and the notification question could be taken for consent. Corrected in section 8.
- "Without unlocking" was promised too strongly, and the stranger risk too softly. Both corrected.
- The table was larger than needed. Four rows moved to "later".

One suggestion was not taken: a neutral lock-screen text instead of "your microphone was
muted". That row is "later" and can be decided then.

## 12. Decisions only Karim can make

1. **How may a person open the microphone from a locked phone?**
   - **(a) Two taps, normally no unlock.** Recommended, because it is what Karim asked for and it suits a student holding a mushaf.
     The price: anyone holding the phone can open it, it stays open until closed, and the circle hears the people nearby.
   - (b) Unlock first. Safer, and harder while reciting.
   - (c) Close only, as today.
2. **Start step 1 now,** without waiting for the answer above? Recommended: yes.

## Sources

Read on 2026-12-24.

- [A1] [Background start restrictions](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start)
- [A2] [Notification action builder](https://developer.android.com/reference/android/app/Notification.Action.Builder), `setAuthenticationRequired`
- [A3] [Media controls](https://developer.android.com/media/implement/surfaces/mobile)
- [A4] [Call style](https://developer.android.com/develop/ui/views/notifications/call-style)
- [A5] [Notification channels](https://developer.android.com/develop/ui/views/notifications/channels)
- [A6] [Notification permission](https://developer.android.com/develop/ui/views/notifications/notification-permission)
- [A7] [Android 17 background audio](https://developer.android.com/about/versions/17/changes/bg-audio)
- [A8] [Expanded notifications](https://developer.android.com/develop/ui/views/notifications/expanded)
- [A9] [Live updates](https://developer.android.com/develop/ui/views/notifications/live-update)
- [S1] Android source, `platform/frameworks/base`: `KeyguardNotificationVisibilityProvider.kt` (13 to 17), `Notification.isMediaNotification` (15), `NotificationManagerService.java` (12, 15: channel deletion), `ActiveServices.java` and `PendingIntentRecord.java` (11 to 16)
- [S2] Android Central, 2019, on Samsung's icons-only lock screen. Not an official source.
- Google Play: [foreground services](https://support.google.com/googleplay/android-developer/answer/13392821), [device and network abuse](https://support.google.com/googleplay/android-developer/answer/16559646), [user data](https://support.google.com/googleplay/android-developer/answer/10144311)
- Apple: [Live Activity recording](https://developer.apple.com/documentation/appintents/audiorecordingintent), [PushToTalk](https://developer.apple.com/documentation/pushtotalk)
- In this repository: `STORE_POLICY_REVIEW.md` SP-013, ADR-015, ADR-020, `ROLES.md`, `specs/020-live-circle-room/spec.md`
