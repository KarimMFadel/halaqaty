# Live room focus study

**Status:** Karim chose option B on 2026-12-21. It is now feature F-020, and
`specs/020-live-circle-room/spec.md` decides its behaviour. This study is background.
**Date:** 2026-12-21. Section 2 describes the app at commit `8384916`; corrected the same
day after an attack review.
**Sample:** [live-room-focus-sample.html](live-room-focus-sample.html) (option B, the chosen one)

Karim's observation: joining a session does not feel like entering the circle.
The main bar (Home, Circles, Chats, Profile) stays, and people can wander off.
Options A and C stay below as the record of what was considered.

**Fixed in the app since `8384916`:** the teacher sees and answers skip requests, also
after rejoining; the student is told when a request is declined; "completed" has a label;
ending asks for confirmation; "Withdraw" is hidden after finishing; and the teacher who
prepares a round is told it is ready.

## 1. What Zoom, Teams, and Meet do on phones

Official pages, read on 2026-12-21.

| Topic | Zoom | Teams | Meet |
|---|---|---|---|
| Controls | [Toolbar at the bottom](https://support.zoom.com/hc/en/article?id=zm_kb&sysparm_article=KB0062674): mute, video, chat, More. A tap on the screen may be needed to show it. | [Controls at the bottom](https://support.microsoft.com/en-us/office/express-yourself-in-microsoft-teams-meetings-with-live-reactions-a8323a40-3d07-4129-934b-305370a36e21), the rest under More | [Tap the screen](https://support.google.com/meet/answer/10159750?hl=en&co=GENIE.Platform%3DAndroid) to show the controls |
| Raise hand | Under More | Under More, with reactions | Under More controls |
| Chat | Toolbar button opens a chat panel | [Chat icon](https://support.microsoft.com/en-us/teams/personal/meetings-calls/what-can-i-do-during-a-meeting-in-microsoft-teams-personal) (personal Teams page) | [Under More controls](https://support.google.com/meet/answer/9308979?hl=en&co=GENIE.Platform%3DAndroid) |
| Leave or end | Leave on the toolbar; only the host ends for all | Leave; the organizer also gets End meeting for all | [Leave call](https://support.google.com/meet/answer/9303164?hl=en&co=GENIE.Platform%3DAndroid), then "Just leave" or "End the call" |
| Host tools | [Lock and remove](https://support.zoom.com/hc/en/article?id=zm_kb&sysparm_article=KB0061231) under More; [Mute all](https://support.zoom.com/hc/en/article?id=zm_kb&sysparm_article=KB0065566) inside Participants | Not covered for phones | [Host list of raised hands](https://support.google.com/meet/answer/10159750?hl=en&co=GENIE.Platform%3DAndroid) in People |
| Minimise and return | [Back on Android, More then Minimize on iPhone; a floating icon returns](https://support.zoom.com/hc/en/article?id=zm_kb&sysparm_article=KB0062235). Written for the Zoom Phone case only. | No official phone page found | [Help lists picture-in-picture](https://support.google.com/meet/answer/13665919) for Chrome on a computer only |
| Audio only | Not found | Not found | [On-the-Go](https://support.google.com/meet/answer/14000592?hl=en&co=GENIE.Platform%3DAndroid): large mute, raise hand, audio, and end buttons |

No page says in words that the call covers the app's own navigation. That point
rests on Karim's use of Zoom, not on a source.

**Suits a Quran circle:** a separate screen for the call; a few fixed controls at
the bottom; one Leave button that offers leave or end; host tools under More; the
large buttons of Meet's On-the-Go mode, which is the closest match.

**Does not suit it:**

- Controls that hide until a tap. There is no video to uncover, and the
  microphone state must always be visible (XF-005).
- Reactions. They are deferred (OQ-014) and distract from recitation.
- Raise hand under More. For a student it is a main action.
- Video tiles and speaker view (OQ-015).
- Encouraging people to browse elsewhere during the call.

## 2. How our screen works today

**Why the bar stays.** `HalaqatyShell` draws the bar around four tab navigators
([router.dart:83](../../../mobile/lib/app/router.dart)). The room is opened with
`Navigator.of(context).push` from inside a tab
([circle_sessions_section.dart:161](../../../mobile/lib/features/sessions/presentation/circle_sessions_section.dart),
[calendar_screen.dart:141](../../../mobile/lib/features/scheduling/presentation/calendar_screen.dart)),
so it fills the tab and not the phone. Two more places open it: the session tile in the
same section, which is the ordinary way in, and "Go to session" when archiving a circle
([circle_retirement_screen.dart](../../../mobile/lib/features/circles/presentation/circle_retirement_screen.dart)).

This is from reading the code; no phone test was run for this study.

| Action | Audio | Microphone |
|---|---|---|
| Open another tab | Continues. The person is still in the room but sees nothing that says so, except a message if the microphone was on. | Closes, with a message |
| Tap Home when the room was opened from Home or the calendar | Stops. `HalaqatyShell` pops to the first screen, which leaves the room and skips the "last one in charge" question. | Closes |
| Back, student | Stops at once, with no question | Closes |
| Back, teacher or supervisor | Stops. The last one in charge is asked first. | Closes |
| Tap a notification that has no screen of its own, such as "your turn" or a chat message, or a circle invitation | Stops. The app goes to the notifications or invitations page, which removes the room with no question ([main.dart](../../../mobile/lib/main.dart)). A full-screen room does not fix this by itself. | Closes |
| Open chat from the room | Continues | Closes, with a message |
| Phone home button, or another app | Not stopped by our code. The app declares no Android foreground service and no iOS background audio, so the system may stop it. Not verified. | Closes |
| Incoming call | No code of ours handles a call. | Closes only if the call hides the app. A small call banner does not, so the microphone may stay open. Not verified. |

Other facts that shape the design:

- **Skip requests never reach the teacher.** The server sends
  `queue.opt_out_requested` and has a decision endpoint. The app names the event
  but never handles it and never calls the endpoint. No endpoint lists open
  requests, so a teacher who rejoins cannot recover one. A declined request emits
  no event, so the student stays on "awaiting approval".
- **"Reset round" does two jobs.** The server finalizes the current round, always
  creates one more round from the form, then activates the lowest prepared round.
  With round 2 prepared, a reset starts round 2 and leaves an extra round 3. No
  command only finishes a round and starts the prepared one. The app also never
  sees that round 2 exists while round 1 is active.
- **The reset warning is misleading.** Finished turns and grades are kept.
  Unfinished turns are marked skipped or left, according to the session policy.
- **"Withdraw" has no state check.** The student panel shows it whenever a round
  is open, also after the student finished; the server then refuses it.
- **"completed" has no label.** The status falls through to the raw value in both
  queue panels.
- **End session asks nothing.** The teacher's button ends it at once, while
  [JOURNEY.md](../../management/product/JOURNEY.md) T-17 asks for a confirmation.
- **The room is also the page before joining and after ending.** Opening it does not
  join; the person presses Join or Start. After the session ends, it holds the only way
  to "Review attendance".
- **A prepared round cannot be edited or cancelled.** Only its order can change.
- **Finishing a round ignores which round the teacher saw.** The server checks that a
  version was sent but does not compare it, so a late press by a second teacher can end
  the round that just started.
- **Other people's microphone state is unknown** to the app. The sample does not
  show it.

## 3. Options

| | A. Hide the bar | **B. Enter the circle (chosen)** | C. B, plus a small returning strip |
|---|---|---|---|
| Idea | Today's screen, full screen | A room of its own, showing only what matters at this moment | The person may shrink the room and browse the app |
| Student view | As today, with Chat, microphone, and hand moved to the bottom | The circle, whose turn it is, how many are before them, the order | As B |
| Teacher view | As today, with the nine buttons | As B, with one next step above the bottom bar | As B |
| Fixed at the bottom | Microphone, hand, chat | Microphone, hand (teacher: More), chat, people. Teacher: the next step above them | As B; outside the room, a strip with "Return" |
| Queue and people | One long scrolling page | Queue is the main view; people open in its place, with the bar still there | As B |
| Chat | Separate screen; closes the microphone | Opens inside the room; microphone button stays visible | As B |
| Lock and end | In the page | Lock under More; end under Leave, with a confirmation | As B |
| Leave or minimise | Leave or Back. No minimise. | Leave or Back opens a small menu. No minimise. | Leave, or shrink to the strip with the microphone closed |
| Fixes the known problems | No | Yes | Yes |
| Effort | Small, app only | Medium to large: mostly app, with small server additions, call detection for Android and iPhone, and splitting the chat screen | Large: the live connection must move out of the screen |
| Risk | Low, but still crowded | Medium: many screen tests change | High: privacy rules, two rooms at once, sound in the background |

**Why B.** A removes the bar but leaves the teacher in front of nine equal
buttons. C invites people to leave the circle, which is the opposite of the
request, and conflicts with the rule that leaving the room screen leaves the
session. C can be added to B later if people ask for it.

### The same in every option

- **Incoming call:** the microphone closes as soon as a call takes the sound. The
  room says why, and it never reopens by itself. The app cannot detect this today. It
  needs separate Android and iPhone work behind a neutral interface (ADR-015), and a
  check on real phones.
- **Lost connection:** the person stays in the room, sees one message with Try
  again, and cannot open the microphone or change the queue. An open microphone is shown
  as open and can be closed. An automatic reconnect keeps it as it was (XF-005). Retry
  limits stay as in OQ-052.
- **Large text:** nothing is cut. In B the circle drawing becomes one sentence and
  the bottom controls wrap. In A the header scrolls, as today. In C the
  strip shows only the circle name and Return.
- **Screen reader:** each control says its action and state, new turns are
  announced once, and menus return focus to their button. In B the drawing is
  hidden from the reader, which hears "Reciting: Yousef" instead.
- **Languages and themes:** Arabic RTL and English mirror each other; the room uses
  the v3 light and dark colours.

### Option B in detail

**Entering.** The room covers the whole phone. A green area (charcoal in dark)
holds the circle: a seat for each person in the round and each teacher present,
whoever recites is lit, and finished
students get a check mark. The drawing needs a rule for large circles, such as
nearby seats plus a count.

**Before joining and after ending.** The sample shows each state: not started, joining,
joining failed with Try again, ended, and removed. None of them asks "leave?". After
ending, the teacher gets Review attendance.

**One next step for the teacher:**

| Moment | Main button | Beside it |
|---|---|---|
| No round | Prepare a round | |
| Nobody chosen | Next: *name* | |
| Student chosen | Start recitation | Skip, with no question |
| Reciting | Finish recitation, which opens grading in place | Skip, after one confirmation |
| Grading | Save grade | Back |
| Round finished, another ready | Start round 2 | |
| Round finished, none ready | Prepare a new round | |

These buttons show in the recitation view only. In chat and people, a line at the top
says who is reciting, and one tap returns.

**Where today's nine buttons go:**

| Today | In B |
|---|---|
| Select next, Start recitation, Complete turn | The main button, one at a time. While a student is chosen, "Choose the next student" under Manage round passes over them and keeps their turn, as today |
| Skip turn | Beside it, only when a student is chosen |
| Reorder queue, Move student | "Change the order of round 1" under Manage round. These are two operations today: Move works on the running round, Reorder on a prepared one, so planning must cover the order of a prepared round too |
| Prepare round | Main button when none exists; otherwise under Manage round |
| Reset round | "Start round 2" when finished; while running, "Finish round 1 and start round 2" under Manage round, after one confirmation |
| Queue policy | "Queue settings" under Manage round |

Changing a saved grade stays possible by tapping the finished student. The sample
does not show that, and it stands in for the round form and queue settings, which
keep their approved v3 look.

**The four known problems:**

1. Accept and Keep the turn sit beside the student's name, as in the app now. One line
   above the circle gives the number of requests; it does not interrupt grading.
2. When a round ends, the main button says "Start round 2". Finishing early first says
   who is reciting, how many are waiting, and what the session policy does to them. The
   sample shows the "marked skipped" policy.
3. "Skip my turn" sits in the student's own row and disappears once the turn
   starts or ends.
4. Finished turns read «تمت التلاوة» in Arabic and "Completed" in English. The button
   reads «إنهاء التلاوة», so an action never looks like a status.

**Leaving.** Back closes an open menu, then chat or people, then opens the Leave
menu. The last person in charge still gets the approved question. Removing a person asks
once.

**Notices.** All notices share one area at the top, in the scrolling part. Today's "asked to
speak" banner sits at the bottom, where it would cover the microphone.

**Labels that differ from the app** (for review during planning):

| App | Sample |
|---|---|
| انضمام / Join | دخول الحلقة / Enter the circle |
| تسجيل الإتمام / Complete turn | إنهاء التلاوة / Finish recitation |
| تم اختيار الدور / Selected | جاء الدور / Up now |
| قائمة التلاوة | ترتيب التلاوة / Recitation order |
| سياسة القائمة / Queue policy | إعدادات الدور / Queue settings |
| إعادة تعيين الجولة / Reset round | إنهاء الجولة 1، بدء الجولة 2 / Finish round 1, Start round 2 |

**Still open for planning:**

- **Chat inside the room.** The chat screen owns its own page and clears itself when
  closed, so its body must be separated. Decide what happens to a draft or a recording
  when the person switches view, and where the "new message" sign comes from.
- **Keyboard.** The microphone button must stay above an open keyboard. This is untested,
  and the sample has no voice or attach buttons.
- **Voice messages.** Playing or recording one may disturb the circle's sound afterwards.
  Test hearing and reopening the microphone on Android and iPhone.
- **Large text on a small phone.** At 200% on 320 by 640, the fixed parts leave little room
  for content (section 5).
- **Early finish.** A student who rejoins cannot be told that the teacher finished the
  round, because the server gives no reason. Today it is only in the live event.

## 4. What would have to change

Nothing here was changed by this study. The spec may already cover an item.

**Behaviour changes that come with B** (listed to Karim with the option that was chosen; to be
frozen in the decision register during `/speckit.clarify`)

- Leaving asks a student first, from both the Leave button and Back (confirmed by
  Karim, 2026-12-21). It needs no reason and no permission. Today a student leaves
  at once.
- The microphone may stay open while reading chat inside the room, because its
  button stays visible. Today opening chat closes it (F-007 `plan.md`, item on
  leaving the screen). Recording a voice message would close it first.
- The microphone closes on any incoming call.
- A student can no longer ask to skip once recitation has started. The server
  allows it today.

OQ-007 and F-003 FR-001, FR-004, and FR-006 change with the last item and with finishing
a round. OQ-014, OQ-015, OQ-037, OQ-038, OQ-042, OQ-043, OQ-052, OQ-054, XF-005,
XF-006, and ADR-015 stay as they are. Options A and B need no database change.

**Documents**

- `JOURNEY.md` and `JOURNEY_AR.md`: T-10 to T-15, T-17, and S-03.
- F-020, which amends F-003 (queue panels), F-005 (room screen), and
  F-019 (when the main bar shows).
- `openapi.yaml` and `ws_events.md` for these server additions:
  - finish a round and start the prepared one without creating another, for managers
    only, refused when the round has changed, and safe to retry;
  - tell managers which round is prepared next: its number, range, and order.

**Tests expected to break under B** (from reading, not from a run)

| File | Why |
|---|---|
| `test/widget/sessions/session_room_moderation_test.dart` | Lock, mute all, hand, and end move |
| `test/widget/sessions/session_room_leave_test.dart` | Students are asked; Leave moves |
| `test/widget/sessions/session_room_microphone_test.dart` | Chat no longer closes the microphone; no tabs under the room |
| `test/widget/sessions/session_room_chat_entry_test.dart` | Chat opens inside the room |
| `test/widget/sessions/session_room_queue_dialog_test.dart` | Reset, move, and complete change place |
| `test/widget/sessions/session_room_queue_resilience_test.dart`, `session_room_reconnect_test.dart`, `session_room_start_join_test.dart` | Room layout and status texts |
| `test/widget/sessions/queue/` (three files), `queue_grading_entry_test.dart` | Panels are replaced |
| `test/widget/sessions/session_discovery_test.dart`, `test/widget/scheduling/calendar_screen_test.dart`, `test/widget_test.dart` | How the room opens |
| `test/widget/notifications/notification_history_screen_test.dart` | A notice tapped while in the room |
| `test/widget/chat/group_chat_screen_test.dart` | If the chat body is separated |
| `test/features/sessions/application/` (`queue_controller_test.dart`, `session_room_controller_test.dart`, `session_microphone_controller_test.dart`), `test/helpers/fake_session_room.dart` | Calls, voice messages, and prepared round data |
| `integration_test/ux_visual_journey_test.dart`, `teacher_round_journey_test.dart` | Join, microphone, and end buttons; the main bar |
| `integration_test/queue_flow_test.dart`, `queue_late_join_opt_out_test.dart`, `queue_grading_history_test.dart`, `wave2_sessions_visual_test.dart` | Buttons and pictures |

Option A would mainly touch the moderation, chat, microphone, and room-opening
tests, and the pictures.

## 5. How the sample was checked

Checked in a desktop browser, not on a phone, and without a screen reader. A script
rendered 7,176 combinations of role, language, text size, moment, special case, view, and
menu at each of 320 and 360 pixels wide and 640 high, in the light theme.

- No sideways overflow, no cut button text, and no control under 48 pixels.
- "Very large" now doubles every text size in the room, which a second script confirmed.
  An earlier version enlarged some controls by only 150 to 165%.
- At 320 by 640 with very large text, the smallest space left for content is 71 pixels, or
  127 without the options bar above the phone. The Remove menu then needs scrolling.
- A click-through covered the rounds, the confirmations, skip requests, the last one in
  charge, ending, attendance, a lost connection, Escape, and an outside tap. Focus
  returned to a sensible control each time, and turn changes were announced.

To open one view directly, add for example
`?role=teacher&moment=end&lang=en&theme=dark&size=2` to the address.
