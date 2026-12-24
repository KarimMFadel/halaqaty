# Lock-screen session notification study

**Status:** Approved by Karim on 2026-12-24: the behaviour, the texts and the rules of sections 4 and 5. Built as an amendment to F-020 (`specs/020-live-circle-room/`), which now decides.
**Date:** 2026-12-24. Describes the app at `9d1c39b`. "Today" below means before the build. No phone or emulator was used; section 8 lists what a phone must still show.
**Short reading:** sections 1, 2, 4 and 5, and the sample. The rest is for the build.
**Sample:** [lock-screen-microphone-sample.html](lock-screen-microphone-sample.html) (the approved texts in drawn pictures, Arabic, light and dark)

## 1. What Karim decided

During a live session, a locked phone shows a notification that tells the person where they stand:
in the session, next, or their turn.

- **Touching it** asks for the phone's usual unlock (fingerprint, face, pattern or PIN) and opens the
  **session page**, not the phone's home screen.
- **Expanding it** shows one button: "open microphone" or "close microphone". Pressing it asks for the same
  unlock, opens the session page, and does it at once, with no second press.
- **On a locked phone, nothing happens to the microphone before the unlock.** If the unlock is cancelled, nothing changes.

**Why:** somebody can hold the phone or touch it by mistake. A Quran player can act from outside
because its user only listens; here the button sends the person's own voice. The microphone
also opens while the app is on screen, so we depend less on what phones allow in the background.

**What it costs:** closing takes a few seconds longer than today, and people still hear the person until the
unlock succeeds. A phone with no screen lock, or one kept unlocked by a watch or a trusted place, goes straight in.

## 2. Questions, both answered yes by Karim on 2026-12-24

1. **The texts and rules in sections 4 and 5.** "Open" also shows when it is not the person's turn, and teachers see no turn states. One text, "the teacher asks you to speak", can be read by anyone near the phone. It names nobody. Recommended: approve all.
2. **Start building,** as an amendment to F-020? Recommended: yes.

## 3. How other apps do it

Read on 2026-12-24 in the apps' own public code, not tried on a phone.

| App | Buttons during a call or room | Microphone button? | A touch opens |
|---|---|---|---|
| Element X [O1] | None. It says "Tap to return to the call" | No | The call |
| Telegram voice chat [O2] | Leave. Its icon shows whether the microphone is muted | No | The voice chat |
| Signal [O3] | Hang up, on phones with Android's call style | No | The call |
| Nextcloud Talk [O4] | Return to the call, End | No | The call |
| Jitsi Meet [O5] | Hang up, and mute or unmute | **Yes, at once from outside** | The meeting |

- **Touch to return is what all five do.** Four of the five have no microphone button outside the app.
- **Karim's shortcut** (unlock, then act) is not used for a microphone in any of them. The closest is Signal's "answer" button, which opens the call screen and answers there.
- **Zoom, Google Meet, Teams, WhatsApp and Discord:** not known. Their code is closed, and no official page describing these buttons was found.
- **Ordinary phone calls are a different case.** The phone manages them itself, so a person can answer from the lock screen or a headset. Nothing here changes that. A session is not a call that rings:
  the person is already in it, so opening the microphone waits for the unlock.
- No "Leave" button. A touch by mistake would take the person out of the session.

## 4. What the notification says (approved)

It never shows the circle, a name, a surah or a grade. It makes no sound.

| State, first match wins | Title | Text when the microphone is closed |
|---|---|---|
| 1. Reconnecting, only after a first connection | جارٍ إعادة الاتصال | ميكروفونك مغلق. |
| 2. Reconnecting failed | انقطع الاتصال | المس هنا لفتح الجلسة. |
| 3. Asked to speak (20 seconds) | المعلم يطلب منك التحدث, or المشرف | ميكروفونك مغلق. افتحه لتتحدث. |
| 4. Reciting | دورك الآن | ميكروفونك مغلق. افتحه لتبدأ التلاوة. |
| 5. Chosen by the teacher | استعد، جاء دورك | ميكروفونك مغلق. افتحه عندما تكون جاهزًا. |
| 6. Next | أنت التالي | استعد، دورك قريب. |
| 7. Muted by a teacher or supervisor | تم كتم ميكروفونك | يمكنك فتحه مرة أخرى. |
| 8. A call or another app took the audio | تم إغلاق ميكروفونك | مكالمة أو تطبيق آخر استخدم الصوت. |
| 9. Listening | أنت في الجلسة | ميكروفونك مغلق، والاستماع مستمر. |

- **While the microphone is open,** the text in states 1 to 6 is "ميكروفونك مفتوح." In state 9 the title is "ميكروفونك مفتوح" and the text "المشاركون في الجلسة يسمعونك." States 7 and 8 end when it opens.
- **While a voice message is recording or playing,** the text in states 3 to 9 is "الميكروفون مغلق أثناء الرسالة الصوتية."
- **First entry,** before the first connection: state 9, not "reconnecting".
- **One button rule for every state:** "إغلاق الميكروفون" if it is open. "فتح الميكروفون" if it is closed, the room is connected, and no voice message is recording or playing. Otherwise no button.
- "Open" also shows when it is not the person's turn, because the queue never controls the microphone (OQ-054).
- Teachers and supervisors see no turn states.
- When the session ends, or the person leaves, is removed, or loses the sound for good, it disappears at once, as today.
- "Next" is the first waiting student in a round that has started, not counting the chosen one, even if the chosen one is later in the order. The server counts it this way. The student's card in the room counts differently today, so one student can get the push "you are next" while the card says one student is before them, or see "next" on the card before the round starts. The card, and its count of students before the person, should follow the same rule.

**Language.** Everything follows the language the person chose in the app: Arabic for Arabic, English for English (Karim, 2026-12-24). A change of language changes the notification too.
The table above is the Arabic; the English texts are written in the Spec-Kit plan with the same meaning.

**Sound for the turn.** The app already sends a separate push for "you are next" and for "your turn", the second only when recitation starts.
Being chosen has no push, and quiet hours (10pm to 7am by default, in the time zone saved in the profile, UTC until it is set) stop both; a stopped push is not sent later. The person still hears the teacher call them, so no new sound is proposed.

## 5. After the unlock (approved)

1. The app opens on the session page. A small dialog over the session, such as a half-written note or grade, stays, and the result shows above it. A full page of the app over the session is closed.
   If that page holds typed text, it asks first; if the person stays on it, the press is dropped. The Spec-Kit plan lists the pages that can cover the session.
2. "Close" closes the microphone, also when the connection is down.
3. "Open" opens it once, under the room's own rules. It never waits and never tries again later.
4. **The result is always clear,** on screen and for screen readers. Otherwise the person could recite unheard.

   | What happened | Text |
   |---|---|
   | Opening | جارٍ فتح الميكروفون… |
   | Not connected | لم يُفتح ميكروفونك لأن الاتصال انقطع. افتحه بعد عودة الاتصال. |
   | A voice message is recording or playing | لم يُفتح ميكروفونك أثناء الرسالة الصوتية. يمكنك فتحه بعدها. |
   | A call or another app holds the audio | لم يُفتح ميكروفونك لأن مكالمة أو تطبيقًا آخر يستخدم الصوت. افتحه بعد ذلك. |
   | Permission refused, or another failure | The room's existing texts |

   The last-but-one row is a gap in today's room: F-020 story 5 allows opening only once the phone gives the audio back, but the room does not check it. The amendment adds the check for the room's own button and this one.

5. After a press that did not open the microphone, the button works again.
6. **The first time ever,** the room's own permission steps run: the explanation, agreement, Android's question, then it opens. Going back, leaving the app, or refusing cancels it.
   The press on the notification is not consent. The explanation is not built yet. It is not part of this amendment, but the app cannot be released without it (SP-013).

A touch on the "your turn" push during the session must reach the session page too. Today both touches show the app where it was left.

If notifications are blocked, nothing can show. A message in the room about that is separate work (SP-013, item 3).

## 6. Google Play and Apple

No rule read forbids this. Google asks that the person can stop the service, by closing the microphone or leaving; it does not ask for that to happen from the notification itself [G1].

**Before release, Android** (most were already open in SP-013):

- The explanation before the first microphone use, shown once also to people who already gave the permission [G2].
- The privacy policy and Data safety form. The button adds no new kind of data. Proposed policy sentence: "Your microphone may stay on while the phone is locked, until you close it, leave, or the session ends."
- The declaration and its two videos. Proposed microphone text: "In a live Quran circle, the user opens the microphone in the app to recite to the group. It stays open when the screen is
  locked or another app is open, until the user closes it, leaves, or the session ends, or it is muted or interrupted. When notifications are allowed, an ongoing notification shows its state. Its button opens the session page,
  after the phone's unlock if it is locked, and opens or closes the microphone there. The app never opens the microphone without the user's press."
- The microphone video in SP-013 replaces its last step, turning it off from the notification, with: lock, expand, close, unlock, closed on the session page; lock again, open, unlock, and a second phone hears.

How Google's reviewers will judge it cannot be known in advance.

**iPhone, later.** It looks possible: a Live Activity can show the state, and its button can ask for unlock and open the app. First it needs a separate decision: keeping the session's sound
running while locked uses Apple's background audio mode (guideline 2.5.4). Today the iPhone closes the microphone when the app is hidden. Live Activities can be turned off and end after eight hours.
It also needs: consent and a clear sign while the microphone is on (2.5.14, applied to live voice as the safe reading); a permission text that mentions the locked phone (5.1.1); working without push, and no private data in a push (4.5.4);
and a button that states that it needs the unlock. That button needs iOS 17. iOS 16.1 and later can show the state and open the app by touch. iOS 15 and 16.0, which the app also supports, have no Live Activity.

## 7. Technical part

**Why it was hidden.** Android 14 and later hide quiet notifications on the lock screen by default [S1]. This matches the Android 15 emulator. The fix is normal importance, with no sound and no vibration.
On the Galaxy J7 (Android 9) the likely reason is Samsung's "icons only" style. The only source is a news article [S2], and only the person can change it: Settings, Lock screen, Notifications, View style, Detailed.

**Unlock first.** Android's code from 9 to 16 asks for unlock before a notification button opens a screen of the app, and a cancelled unlock sends nothing [S1]. Samsung's version needs a phone test.

**Rules for the build**

1. **No other app may use the button's command.** The app's main screen can be started by any app, so a plain "open microphone" command could be sent by another one.
   Each button carries a random code that is kept only in memory, works once, and belongs to one session. Anything else only opens the app. This also stops an old press from acting again.
   After a code is used, whatever the result, the notification is posted again with a new code, even if the words are the same. A change of words alone does not cancel a press that is waiting for the unlock.
2. Act only when the app is really on screen and the phone is not locked. This check is the real protection. `setLocalOnly` also asks Android not to send the notification to a watch. On Android 12 and later also set `setAuthenticationRequired`.
3. "Open" and "close" are two separate commands, with `FLAG_IMMUTABLE` and `FLAG_UPDATE_CURRENT`. The intent uses `NEW_TASK`, `CLEAR_TOP` and `SINGLE_TOP`, or a second copy of the app could start.
4. Call `openMicrophone()` once, after the app has resumed and the session page is on screen.
5. **A change of text must not touch the microphone.** Today every update asks Android again for the microphone, and a refusal closes it. Ask only when the microphone changes; otherwise update only the words, and only when they differ, the language changes, or rule 1 needs a new code.
6. **The channel.** Its importance cannot be raised in code [A1], so a new one is needed. Delete the old one before the service starts; Android 12 and later refuse later [S1].
   If the person had blocked or changed the old channel, keep using it: Android unblocks a new channel when a service first uses it [S1]. Then it may stay hidden on the lock screen; that is the person's choice.
7. Remove only the button's direct mute. The internal path that closes the microphone stays, but only for when Android refuses the microphone service, not for a change of words or a return after a swipe.
8. After a swipe it comes back at once, as today, but without asking Android for the microphone again.

**Kind of notification.** An ordinary one. A media player style may take the headset buttons from a Quran player, and a call style forces "Hang up" [A2].

**Size: medium.** `LiveRoomService.kt`, `MainActivity.kt`, `live_room_service.dart`, `session_room_controller.dart`, `session_room_presence.dart`, `student_turn.dart`, `queue_student_panel.dart`, `main.dart`, and tests.
The project has no Android unit tests yet, so the plan must either add them for rules 1 to 6 or make those phone checks. No server change.

**Where it belongs: an amendment to F-020 FR-017a, through Spec-Kit.** Proposed text for its notification part:

> On Android a lasting, silent notification MUST show the person's state and whether their microphone is open, also on the lock screen where the phone allows it. Students also see next, chosen and reciting.
> Touching it MUST return to the session page. Its one button, open or close, MUST act only on the session page, after any unlock the phone requires, once, and only for that session.
> A cancelled unlock changes nothing. Open MUST follow the room's own rules (FR-017, FR-019); if they refuse, only the page opens and the reason is shown. A request to speak names only the asker's role.

Only the sentence about the lasting notification is replaced; every other sentence of FR-017a stays, and so do FR-018, OQ-038, OQ-054, ADR-015 and ADR-020.

| Documents to update | Where |
|---|---|
| F-020 | FR-017a, FR-008 ("next"), story 5, the edge case about a tapped notification, "not included", plan, research 6 and 11, SC-006, `quickstart.md` step 7, tasks |
| Journey, English and Arabic | `JOURNEY.md` T-11 "Phone locked" and "Request to speak"; `JOURNEY_AR.md`, student step 3 |
| Others | Decision register and its Arabic copy, `FEATURES.md` and `FEATURES_AR.md`, SP-013, `MOBILE_TEST_SCENARIOS.md`, `TASK_TRACKER.md` "phone locks" row |

**Acceptance checks**

1. The state changes while locked: the right text shows, silently, with no name.
2. A student who was muted earlier becomes next: "next" shows. After another student is chosen, the first one waiting sees "next" in the notification and on the card.
3. An open microphone is said in every state.
4. Open, unlock: it opens once, on the session page. Close, unlock: it closes, and stays open until then.
5. Unlock cancelled: nothing changes, then or later. An old press after the session ended does nothing.
6. Another app sends the command: the microphone does not open.
7. Connection lost or voice message playing: only the page opens, with the reason. The next press works.
8. First use: the room's permission steps run, then it opens. Back, Home or refusal cancels, and the next press works.
9. Unsaved text in a dialog survives. A second session in the same run works.
10. Changing the text while locked never closes an open microphone.
11. A channel the person blocked stays blocked, and the microphone stays open as Karim decided.
12. While a call holds the audio, "open" does not open, from the room or the notification, and the reason shows. This is a new check in `openMicrophone()`, covered by automated tests.
13. Teachers and supervisors see no turn states. First entry does not say "reconnecting".
14. Leaving, removal or the end of the session removes the notification at once.
15. With the phone's settings page open over the app, a press returns to the same session and starts no second copy.
16. Changing the app language changes the notification.
17. With another page of the app over the session, touching the notification or this session's turn push shows the session page, asks no leave question, and does not change the microphone.

**Separate work, already started: pushes in the person's language.** Pushes that arrive while the app is closed, in the background, or the phone is locked are in English for everybody, because the decision of 2026-10-25 kept the server's text in English. Inside the app, the notification list and the in-app alert already follow the person's language.
Karim replaced that rule on 2026-12-24: everything follows the person's own settings. A separate session corrects the documents, the pushes and anything similar. Texts in both languages stay generic: no name, circle, message text or grade.

**Known limits, not part of this work:** being chosen has no push. A touch on a turn push when the person is not in the session does not open that session.

## 8. Open checks (need a phone; none was run)

1. Android 14 or later, default settings, screen lock on: it shows and makes no sound.
2. The button while locked, on Android 9 and on 14 or later: unlock, session page, microphone opens, and **a second phone hears it**. Then close. Then cancel the unlock.
3. Return from the recent apps list: nothing repeats.
4. Galaxy J7, before and after changing the Samsung view style.
5. Lock for 10 minutes, then change the turn from another phone: the text changes, and an open microphone stays open.
6. The "your turn" push and this notification together.
7. TalkBack reads title, text, and the button's full name, and does not read an unchanged state again. Large text, and Arabic with a phone set to English.

## 9. Reviews

All on 2026-12-24, by agents who did not write the text. The score shows how much of each reviewer's checklist was covered, not a grade for the idea.

**First version** (opening without unlock): NOT READY from all three. Karim read it and chose section 1.

**Second version** (section 1, with the button): NOT READY from all five. All five found that Karim's decision can be built.

| Reviewer | Score | Main finding |
|---|---|---|
| Tech lead and architect | 59% | Another app could send the "open microphone" command |
| Flutter engineer | 43% | Changing the text while locked could close an open microphone |
| Store compliance, Google and Apple | 53% | The iPhone paragraph was wrong; declaration text missing |
| UX and Arabic wording | 78% | "Your turn" did not say to open the microphone; no message when it does not open |
| Team lead, rules and scope | 58% | A muted student would never see "next"; "next" differed from the server |

**Third version** (8118392, with the approved session page in the sample): READY from all seven, with no must-fix point.

**Fourth version** (666657b): READY from all seven, with no must-fix point.

| Reviewer | Second version | Third version | Fourth version |
|---|---|---|---|
| Tech lead and architect | 59% | 91% | 97% |
| Flutter engineer | 43% | 80% | 97% |
| Store compliance, Google and Apple | 53% | 75% | 97% |
| UX and Arabic wording | 78% | 89% | 100% |
| Team lead, rules and scope | 58% | 81% | 94% |
| UI designer, the sample | | 75% | 96% |
| Go engineer, server claims | | 86% | 100% |

**This version** adds the last small points they asked for, mostly in their own words, and was not scored again.
From the fourth version on, work that the study hands to the plan, a phone check, or the release list counts as covered. The scores say how complete the study is, not that the feature works.

## Sources

Read on 2026-12-24.

- [A1] Android, [notification channels](https://developer.android.com/develop/ui/views/notifications/channels); [A2] [call style](https://developer.android.com/develop/ui/views/notifications/call-style); [notification actions](https://developer.android.com/reference/android/app/Notification.Action.Builder)
- [G1] Google Play, [foreground services](https://support.google.com/googleplay/android-developer/answer/16559646) and its [declaration](https://support.google.com/googleplay/android-developer/answer/13392821); [G2] [user data](https://support.google.com/googleplay/android-developer/answer/10144311)
- Apple, [review guidelines](https://developer.apple.com/app-store/review/guidelines/), [buttons in Live Activities](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities)
- [S1] Android source, `platform/frameworks/base`: `KeyguardNotificationVisibilityProvider.kt` (13 to 17), `NotificationManagerService.java` (9, 12, 15, 16), and the notification click path (`StatusBar.java`, `StatusBarRemoteInputCallback.java` and their later versions, 9 to 16)
- [S2] Android Central, 2019, on Samsung's icons-only lock screen. Not an official source.
- [O1] [Element X](https://github.com/element-hq/element-x-android), `b77ba32035`, `CallForegroundService.kt`
- [O2] [Telegram](https://github.com/DrKLO/Telegram), `4a0740dc2a`, `VoIPService.java`
- [O3] [Signal](https://github.com/signalapp/Signal-Android), `c05596c69b`, `CallNotificationBuilder.java`
- [O4] [Nextcloud Talk](https://github.com/nextcloud/talk-android), `847c167d71`, `CallForegroundService.kt`
- [O5] [Jitsi Meet](https://github.com/jitsi/jitsi-meet), `73e5027437`, `OngoingNotification.java`
- In this repository: `specs/020-live-circle-room/spec.md`, `STORE_POLICY_REVIEW.md` SP-013, `student_turn.dart`, `queue_queries.go`
