# Feature Specification: Live Circle Room

**Feature Branch**: `020-live-circle-room`, cut from `007-completion` and merged back into it (Karim, 2026-12-21)
**Created**: 2026-12-21
**Status**: Approved by Karim on 2026-12-21, with the four behaviour changes under Clarifications
**Input**: Joining a session does not feel like entering the circle: the main bar stays and people wander off. Karim chose option B of the [live room study](../../docs/engineering/design/LIVE_ROOM_FOCUS_STUDY.md) on 2026-12-21.

## Scope

The live session becomes a room of its own that covers the whole phone. It shows
what matters at this moment, keeps the main controls at the bottom, and gives the
teacher one next step at a time.

The visual reference is [live-room-focus-sample.html](../../docs/engineering/design/live-room-focus-sample.html).
It is a sample, not product behaviour; this specification decides behaviour.

It amends the queue panels of F-003, the room screen of F-005, and the F-019 rule
for when the main bar shows. It changes journey steps T-10 to T-17 and S-03.

"Teacher" below means a current teacher or supervisor of the circle. Both have the
same rights in the room (OQ-037). It also amends F-003 FR-001, FR-004, and FR-006, and OQ-007.

**Already solved before this feature, and kept:** the teacher answers a skip request
beside the student's name, also after rejoining; the student sees a refusal; ending
a session asks for confirmation; a finished turn reads "Completed" or «تمت التلاوة».

**Not included:** shrinking the room to browse the app (option C), opening a microphone
while the app is in the background, reactions (OQ-014), video (OQ-015), showing other people's
microphone state, editing or cancelling a prepared round (not possible today either), and grading by Juz, Hizb, or Surah (ADR-034).

## Clarifications

### Session 2026-12-21

- Q: Which live room? → A: Option B, a dedicated full-screen room without minimising. (Karim)
- Q: Is a student asked before leaving? → A: Yes, from both Leave and Back, with no reason
  and no permission needed. (Karim)

- Q: Are the four behaviour changes below accepted? → A: Yes, after the attack review of the
  study and sample was run and its findings corrected. (Karim)

These changes came with option B, in the wording corrected after the
[attack review](evidence/attack-review-2026-12-21.md):

| # | Today | From F-020 |
|---|---|---|
| 1 | Opening the chat closes the microphone | It may stay open while reading or writing, because its button stays visible. Recording **or playing** a voice message closes it first |
| 2 | The microphone closes only when a call hides the app | It closes as soon as the phone reports that a call or another app took the audio, and at the latest when a call is answered. It never reopens by itself. A silent phone may not report ringing |
| 3 | A student can ask to skip after starting to recite | Only before the recitation starts. Starting the recitation closes a request that is still waiting, and the turn is kept. The teacher can still skip a student who cannot continue, after one confirmation |
| 4 | Finishing a round early always creates another round from a form | Nothing is created. If a round is prepared, one button finishes this round and starts that one; if not, the round is only finished |

### Session 2026-12-24: the lock-screen notification

The behaviour and every text come from sections 1, 4 and 5 of the
[study](../../docs/engineering/design/lock-screen-microphone-study.md), with
[pictures](../../docs/engineering/design/lock-screen-microphone-sample.html).

- Q: What does a locked phone show? → A: Where the person stands: in the session, next, or their turn. (Karim)
- Q: What does its button do? → A: It asks for the phone's unlock, opens the session page, and opens or closes the microphone at once, with no second press. Nothing happens before the unlock; a cancelled unlock changes nothing. (Karim)
- Q: Are the study's texts and rules accepted, including "the teacher is asking you to speak" readable on a locked phone, "open" shown when it is not the person's turn, and no turn states for teachers? → A: Yes, and building starts as an amendment to this feature. (Karim)
- Q: Which language? → A: The one the person chose in the app. (Karim)

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Enter and leave the circle (Priority: P1)

A member joins and the room covers the phone, with no main bar. They always know they
are in the circle, and leaving is a deliberate choice.

**Why this priority**: This is Karim's original complaint.

**Independent Test**: Join from Home, the circle page, and the calendar; confirm that no
main bar shows; leave by button and by Back.

**Acceptance Scenarios**:

1. **Given** a live session, **When** a member joins from any entry point, **Then** the room covers the whole screen and the microphone is off.
2. **Given** a student in the room, **When** they press Leave or Back, **Then** they are asked once, and choosing to stay changes nothing.
3. **Given** an open menu, chat, or people list, **When** the person presses Back, **Then** the menu closes first, then the chat or people list, and only then does the leave question appear.
4. **Given** the last teacher present, **When** they leave, **Then** they get the approved question: end for everyone, or leave only.
5. **Given** the session ends or the person is removed, **When** the room closes, **Then** they return to the page they came from, with the reason shown.
6. **Given** a person who has not joined yet, or whose join failed, **When** they press Back, **Then** they go back without a leave question. A failed join says why and offers Try again.
7. **Given** the session has ended, **When** a teacher sees the ended state, **Then** they can open Review attendance, as today.

### User Story 2 - The student knows their turn (Priority: P1)

The student sees who is reciting, how many are before them, and what to do now.

**Why this priority**: Students are most of the people in the room.

**Independent Test**: Follow one student through waiting, chosen, reciting, and finished.

**Acceptance Scenarios**:

1. **Given** a student with two waiting before them, **When** they look at the room, **Then** they read that two are before them.
2. **Given** the student is chosen, **When** their microphone is off, **Then** the room tells them it is their turn and highlights the microphone button; it never opens it.
3. **Given** a waiting or chosen student, **When** they look at their own row, **Then** they can ask to skip; once recitation starts, ends, or is skipped, the action is gone.
4. **Given** a request is waiting for the chosen student, **When** the teacher starts the recitation, **Then** the request closes, the student sees that the turn was kept, and nobody can accept it later.
5. **Given** the teacher finished the round early, **When** a student who had not recited looks at the room, **Then** they read that the teacher finished this round, not that they were skipped, and then their place in the next round if one started.
6. **Given** no round, **When** the student enters, **Then** the room says their turn will appear when the teacher prepares a round.

### User Story 3 - The teacher has one next step (Priority: P1)

The teacher sees one main button that fits the moment, instead of nine equal ones.

**Why this priority**: The teacher runs the circle while listening.

**Independent Test**: Run a round of three students, grade one, skip one, and start the
prepared second round using only the main button and the one beside it.

**Acceptance Scenarios**:

| Moment | Main button | Beside it |
|---|---|---|
| No round | Prepare a round | |
| Nobody chosen | Next: *name* | |
| Student chosen | Start recitation | Skip |
| Reciting | Finish recitation | Skip |
| Grading | Save grade | Back |
| Every turn ended, another round prepared | Start round *n* | |
| Every turn ended, or no round running, and none prepared | Prepare a new round | |

1. **Given** each moment in the table, **When** the teacher looks at the room, **Then** they see exactly those buttons.
2. **Given** a recitation just finished, **When** the round needs a grade, **Then** grading opens in the same place, and Back returns without finishing the turn.
3. **Given** a round without grades, **When** the recitation is finished, **Then** the turn completes with no grading step. Exception (F-021 Q7, approved 2026-12-24): when the student has a matching assignment, the teacher first confirms the range recited, with no grade.
4. **Given** the round is running, **When** the teacher finishes it early, **Then** the room first names the round and any student reciting or being graded, gives the number still waiting, says what happens to them under the session's policy, and says that grades are kept and this cannot be undone. The button reads "Finish round 1 and start round 2" when one is prepared, otherwise "Finish round 1".
5. **Given** round 2 is prepared and every turn of round 1 has ended, **When** the teacher presses Start round 2, **Then** round 1 is finished and round 2 starts in one action, with no extra round.
6. **Given** two teachers finish the same round, **When** the second request arrives, **Then** it is refused and round 2 keeps running.
7. **Given** a student is reciting, **When** the teacher presses Skip, **Then** they are asked once, by the student's name. Before the recitation starts, Skip needs no confirmation.
8. **Given** a chosen student who has not started, **When** the teacher picks "Choose the next student" under Manage round, **Then** the next student is chosen and the first one keeps their turn, as today.

### User Story 4 - Fixed controls, chat, and people (Priority: P2)

Microphone, hand, chat, and people stay at the bottom, whatever is open above them.

**Why this priority**: It keeps people inside the room, but the round can run without it.

**Independent Test**: Open the microphone, read and send a chat message, view people,
and return, without leaving the room.

**Acceptance Scenarios**:

1. **Given** an open microphone, **When** the person opens chat or people, **Then** it stays open and the room keeps saying that everyone hears them.
2. **Given** an open microphone, **When** they record or play a voice message, **Then** the microphone closes first, the room says why, and it does not reopen by itself.
3. **Given** a recording is running, **When** a teacher asks them to speak, **Then** the microphone cannot open until the recording is stopped or cancelled.
4. **Given** a teacher, **When** they open More, **Then** they find raise hand, mute everyone, and lock; the per-person actions stay in the people list.
5. **Given** raised hands, **When** the teacher looks at the bottom bar, **Then** they see how many.
6. **Given** a new chat message while the chat is closed, **When** it arrives, **Then** the chat button shows it.

### User Story 5 - Interruptions are clear (Priority: P2)

**Why this priority**: Privacy: nobody should be heard without knowing it.

**Independent Test**: Receive a call, and separately turn the network off, with the
microphone open, on two real phones.

**Acceptance Scenarios**:

1. **Given** an open microphone, **When** the phone reports that a call or another app took the audio, **Then** the microphone closes, the room says that the phone's audio was interrupted, and only its owner can reopen it, once the phone gives the audio back.
2. **Given** a student is reciting, **When** a call closes their microphone, **Then** the turn stays "Reciting", and the teacher can ask them to speak or skip them.
3. **Given** a lost connection, **When** the person looks at the room, **Then** they are still in it, see one message with Try again, and cannot open the microphone or change the queue. An open microphone can still be closed.
4. **Given** the connection returns by itself, **When** the room recovers, **Then** the queue matches the server and the microphone is as it was (XF-005). After Try again it is off.
5. **Given** a call or another app still holds the audio, **When** the person presses open, in the room or in the notification, **Then** the microphone stays closed and the reason is shown.
6. **Given** a locked Android phone, **When** the person's state changes, **Then** the notification says the new state without a sound, and an open microphone stays open.
7. **Given** a locked phone, **When** the person presses open or close in the notification and unlocks, **Then** the session page shows and the microphone opens or closes once. If they cancel the unlock, nothing changes, then or later.
8. **Given** a press on open that the room refuses, **When** the session page shows, **Then** it says why, and the next press works.
9. **Given** a small dialog over the room, such as a half-written grade, **When** the person comes back from the notification, **Then** the dialog keeps what was written and the result shows above it.

### Edge Cases

- **Thirty students:** the drawing shows the current person and those nearest in order, plus a count. The full order stays in the list.
- **A notification is tapped while in the room:** the leave question comes first. If it is about this session, the session page shows, without a question and without changing the microphone; a small dialog over it stays.
- **A student starts and cannot continue:** they say so or raise a hand, and the teacher skips them. No grade or recitation is recorded.
- **A student joins after every turn has ended:** they are added at the end, the main button returns to "Next: *name*", and a late press on Start round *n* is refused.
- **A round with nobody in it:** it does not count as finished; the teacher can finish it or wait for students.
- **An older app:** it keeps using the existing finish-and-create operation. Its late skip request is refused with the existing error. The server is released before the app.
- **Two teachers act at once:** the second gets the existing conflict message and the current state, and nothing runs twice.
- **A skip request arrives while grading:** it waits visibly and does not interrupt the grade.
- **A teacher changes a saved grade:** they tap the finished student, as they can today. Nobody can do it for their own recitation.
- **The person's role changes during the session:** the controls follow the new role.
- **A policy that marks unfinished students differently:** the text in story 3, scenario 4 states the real result, not a fixed sentence.

## Requirements *(mandatory)*

### Functional Requirements

**Room**

- **FR-001**: The room MUST cover the whole screen with no main bar, from every entry point.
- **FR-002**: The room MUST NOT offer minimising. Leaving the room leaves the session.
- **FR-003**: Leave and Back MUST ask everyone once before leaving. The last teacher present gets the approved end-or-leave question instead.
- **FR-004**: Back MUST close, in order: the open menu, then chat or people, then ask to leave.
- **FR-005**: The circle name, the live state, the number present, and the lock MUST always be readable.
- **FR-006**: Menus MUST be small floating menus that close on an outside tap, never popups. Only leaving, ending, finishing a round, and removing a person, and skipping someone who is reciting, ask for confirmation.

**Turn and round**

- **FR-007**: The room MUST show the current person and their state, the round and its range, and the order.
- **FR-008**: A student MUST see their own state and how many are before them. The chosen student is not counted. "Next" is the first waiting student of a started round, as the server counts it.
- **FR-009**: A student MUST be able to ask to skip only while waiting or chosen. The server MUST refuse a new request afterwards, checked together with the start of the recitation so the two cannot cross. Starting MUST close a waiting request with the turn kept.
- **FR-010**: A teacher MUST see one main button per moment, as in story 3.
- **FR-011**: Changing the order, preparing a round, finishing a round, and the queue settings MUST be under one "Manage round" menu, open only to teachers, together with choosing the next student without skipping the current one. Each action MUST say which round it changes.
- **FR-012**: A teacher MUST be able to finish the running round without creating another. Grades are kept, and unfinished turns follow the session policy.
- **FR-013**: Rounds MUST keep starting in number order and automatically when the previous one is finished; there is no separate start command. While every turn has ended, the round stays open until a teacher presses Start round *n*, which finishes it. Teachers MUST see that a round is prepared while another runs, also when a different teacher prepared it. Every app MUST show a new round as soon as it starts.
- **FR-014**: Retrying or double-tapping any round action MUST have one effect. Finishing names the round it means; if that round changed or is no longer running, the server refuses and changes nothing. The existing reset MUST follow the same rule.

**Controls**

- **FR-015**: Microphone, hand or More, chat, and people MUST stay reachable at the bottom in every view of the room. No banner, such as a request to speak, may cover the microphone button. Being muted by a teacher and a refused microphone permission MUST keep their explanations.
- **FR-016**: The microphone state MUST always be visible. It MAY stay open while reading or writing in chat, or viewing people. Its button stays visible and usable with the keyboard open.
- **FR-017**: The microphone MUST close, with the reason shown, before a voice message is recorded or played, when the phone reports that a call or another app took the audio, and when another screen of the app covers the room. It MUST never reopen by itself, and MUST NOT open while a call or another app still holds the audio. Recording MUST NOT start until the microphone is confirmed closed, and the microphone MUST NOT open while a voice message is recorded or played. Short notification sounds and connecting a headset do not close it. The app asks for no phone permission.
- **FR-017a** (Karim, 2026-12-23, replaces closing on lock): While the phone is locked or another app is on screen, an open microphone MUST stay open and listening MUST go on. On Android a lasting, silent notification MUST show the person's state and whether their microphone is open, also on the lock screen where the phone allows it. Students also see next, chosen and reciting. Touching it MUST return to the session page. Its one button, open or close, MUST act only on the session page, after any unlock the phone requires, once, and only for that session. A cancelled unlock changes nothing. Open MUST follow the room's own rules (FR-017, FR-019); if they refuse, only the page opens and the reason is shown. A request to speak names only the asker's role (Karim, 2026-12-24). The notification names no circle and no person, and follows the language chosen in the app. Nothing opens a microphone in the background. Leaving, removal, and the end of the session MUST stop the microphone and remove the notification at once. If the person blocked the app's notifications, the microphone still stays open (Karim, 2026-12-23). Where the phone refuses to keep the microphone, and on iPhone until its checks are done, it closes when the app is hidden, with the reason shown.
- **FR-018**: Nobody can open another person's microphone, and the queue never changes audio (OQ-038, OQ-054).
- **FR-019**: While disconnected, opening the microphone and every queue action MUST be unavailable, and an open microphone MUST always be closable. An automatic reconnect keeps it as it was (XF-005). Retry limits follow OQ-052.

**Access and presentation**

- **FR-020**: Who may see grades, notes, and requests MUST NOT change. The new information about a prepared round goes to teachers only.
- **FR-021**: The room MUST work in Arabic RTL and English LTR, light and dark, from 320 dp wide, and with 200% text with nothing cut off.
- **FR-022**: Every control MUST state its action and state to a screen reader. A new turn is announced once, and closing a menu returns focus to its button. The drawing is hidden from the reader, which hears the same facts as text.

### Key Entities

No new stored data. The queue state gains, for teachers, the next prepared round, and for each
skipped turn, whether an early finish caused it.

## Success Criteria *(mandatory)*

- **SC-001**: No main bar is visible in the room from any entry point, in all tests and pictures.
- **SC-002**: A teacher runs a round of three students, with grades, using only the main button and grade choices.
- **SC-003**: Starting a prepared round creates zero extra rounds in 100 repeated and concurrent attempts.
- **SC-004**: In every tested interruption, the microphone is never open without the room saying so.
- **SC-005**: Every state has reviewed pictures in both languages and themes, at 320 dp and with 200% text, with no cut text and no control smaller than 48 dp.
- **SC-006**: A student and a teacher each finish a full session on real phones, including one network drop, and calls that ring, ring silently, are declined, and are answered, by mobile network and by one internet calling app, on Android 11 or older and Android 12 or newer; iPhone after the first Android release (Karim, 2026-12-23). The lock-screen notification is checked as in `quickstart.md`.

## Assumptions

- The existing authorization, media boundary (ADR-015), and idempotency rules stay.
- No database change is expected. If planning shows one is needed, it needs an ADR and Karim's approval.
- The round form and the queue settings keep their approved v3 look.
- The three Flutter test layers change together with the screen.
