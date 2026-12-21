# Feature Specification: Live Circle Room

**Feature Branch**: `007-completion` (Karim asked on 2026-12-21 to build it on the F-007 completion branch)
**Created**: 2026-12-21
**Status**: Draft, waiting for Karim's approval of the four behaviour changes under Clarifications
**Input**: Joining a session does not feel like entering the circle: the main bar stays and people wander off. Karim chose option B of the [live room study](../../docs/engineering/design/LIVE_ROOM_FOCUS_STUDY.md) on 2026-12-21.

## Scope

The live session becomes a room of its own that covers the whole phone. It shows
what matters at this moment, keeps the main controls at the bottom, and gives the
teacher one next step at a time.

The visual reference is [live-room-focus-sample.html](../../docs/engineering/design/live-room-focus-sample.html).
It is a sample, not product behaviour; this specification decides behaviour.

It amends the queue panels of F-003, the room screen of F-005, and the F-019 rule
for when the main bar shows. It changes journey steps T-10 to T-15, T-17, and S-03.

"Teacher" below means a current teacher or supervisor of the circle. Both have the
same rights in the room (OQ-037).

**Already solved before this feature, and kept:** the teacher answers a skip request
beside the student's name, also after rejoining; the student sees a refusal; ending
a session asks for confirmation; a finished turn reads "Completed" or «تمت التلاوة».

**Not included:** shrinking the room to browse the app (option C), sound while the app
is in the background, reactions (OQ-014), video (OQ-015), showing other people's
microphone state, and grading by Juz, Hizb, or Surah (ADR-034).

## Clarifications

### Session 2026-12-21

- Q: Which live room? → A: Option B, a dedicated full-screen room without minimising. (Karim)
- Q: Is a student asked before leaving? → A: Yes, from both Leave and Back, with no reason
  and no permission needed. (Karim)

**Waiting for Karim** (they came with option B and change how the app behaves today):

| # | Today | Proposed |
|---|---|---|
| 1 | Opening the chat closes the microphone | It may stay open, because its button stays visible. Recording a voice message closes it first |
| 2 | The microphone closes only when a call hides the app | It closes on any incoming call and never reopens by itself |
| 3 | A student can ask to skip after starting to recite | Only before the recitation starts |
| 4 | Finishing a round early always creates another round from a form | The round is only finished. The prepared round starts, if there is one |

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

### User Story 2 - The student knows their turn (Priority: P1)

The student sees who is reciting, how many are before them, and what to do now.

**Why this priority**: Students are most of the people in the room.

**Independent Test**: Follow one student through waiting, chosen, reciting, and finished.

**Acceptance Scenarios**:

1. **Given** a student with two waiting before them, **When** they look at the room, **Then** they read that two are before them.
2. **Given** the student is chosen, **When** their microphone is off, **Then** the room tells them it is their turn and highlights the microphone button; it never opens it.
3. **Given** a waiting or chosen student, **When** they look at their own row, **Then** they can ask to skip; once recitation starts, ends, or is skipped, the action is gone.
4. **Given** no round, **When** the student enters, **Then** the room says their turn will appear when the teacher prepares a round.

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
| Reciting | Recitation finished | Skip |
| Grading | Save grade | Back |
| Round finished, another prepared | Start round *n* | |
| Round finished, none prepared | Prepare a new round | |

1. **Given** each moment in the table, **When** the teacher looks at the room, **Then** they see exactly those buttons.
2. **Given** a recitation just finished, **When** the round needs a grade, **Then** grading opens in the same place, and Back returns without finishing the turn.
3. **Given** a round without grades, **When** the recitation is finished, **Then** the turn completes with no grading step.
4. **Given** the round is running, **When** the teacher finishes it early, **Then** the room first says that grades are kept and what happens to those who have not recited, under the session's policy.
5. **Given** round 2 is prepared and round 1 is finished, **When** the teacher starts round 2, **Then** round 2 starts and no extra round is created.

### User Story 4 - Fixed controls, chat, and people (Priority: P2)

Microphone, hand, chat, and people stay at the bottom, whatever is open above them.

**Why this priority**: It keeps people inside the room, but the round can run without it.

**Independent Test**: Open the microphone, read and send a chat message, view people,
and return, without leaving the room.

**Acceptance Scenarios**:

1. **Given** an open microphone, **When** the person opens chat or people, **Then** it stays open and the room keeps saying that everyone hears them.
2. **Given** an open microphone, **When** they start a voice message, **Then** the microphone closes first, and does not reopen by itself.
3. **Given** a teacher, **When** they open More, **Then** they find raise hand, mute everyone, and lock; the per-person actions stay in the people list.
4. **Given** raised hands, **When** the teacher looks at the bottom bar, **Then** they see how many.
5. **Given** a new chat message while the chat is closed, **When** it arrives, **Then** the chat button shows it.

### User Story 5 - Interruptions are clear (Priority: P2)

**Why this priority**: Privacy: nobody should be heard without knowing it.

**Independent Test**: Receive a call, and separately turn the network off, with the
microphone open, on two real phones.

**Acceptance Scenarios**:

1. **Given** an open microphone, **When** a phone call comes in, **Then** the microphone closes, the room says why, and only its owner can reopen it.
2. **Given** a lost connection, **When** the person looks at the room, **Then** they are still in it, see one message with Try again, and cannot open the microphone or change the queue.
3. **Given** the connection returns, **When** the room recovers, **Then** the queue matches the server and the microphone is off.

### Edge Cases

- **Thirty students:** the drawing shows the current person and those nearest in order, plus a count. The full order stays in the list.
- **A notification is tapped while in the room:** the leave question comes first. If it is about this session, the room simply stays.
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
- **FR-006**: Menus MUST be small floating menus that close on an outside tap, never popups. Only leaving, ending, finishing a round, and removing a person ask for confirmation.

**Turn and round**

- **FR-007**: The room MUST show the current person and their state, the round and its range, and the order.
- **FR-008**: A student MUST see their own state and how many are before them.
- **FR-009**: A student MUST be able to ask to skip only while waiting or chosen. The server MUST refuse it afterwards. *(Waiting for Karim, 3)*
- **FR-010**: A teacher MUST see one main button per moment, as in story 3.
- **FR-011**: Changing the order, preparing a round, finishing a round, and the queue settings MUST be under one "Manage round" menu, open only to teachers.
- **FR-012**: A teacher MUST be able to finish the running round without creating another. Grades are kept, and unfinished turns follow the session policy. *(Waiting for Karim, 4)*
- **FR-013**: Rounds MUST keep starting in number order. When the round finishes, the next prepared round is what "Start round *n*" starts, and the teacher MUST see that it is ready while the current round runs.
- **FR-014**: Retrying or double-tapping any round action MUST have one effect.

**Controls**

- **FR-015**: Microphone, hand or More, chat, and people MUST stay reachable at the bottom in every view of the room.
- **FR-016**: The microphone state MUST always be visible. It MAY stay open while reading chat or people. *(Waiting for Karim, 1)*
- **FR-017**: Recording a voice message or an incoming call MUST close the microphone. It MUST never reopen by itself. *(Waiting for Karim, 2)*
- **FR-018**: Nobody can open another person's microphone, and the queue never changes audio (OQ-038, OQ-054).
- **FR-019**: While disconnected, the microphone and every queue action MUST be unavailable. Retry limits follow OQ-052.

**Access and presentation**

- **FR-020**: Who may see grades, notes, and requests MUST NOT change. The new information about a prepared round goes to teachers only.
- **FR-021**: The room MUST work in Arabic RTL and English LTR, light and dark, from 320 dp wide, and with 200% text with nothing cut off.
- **FR-022**: Every control MUST state its action and state to a screen reader. A new turn is announced once, and closing a menu returns focus to its button. The drawing is hidden from the reader, which hears the same facts as text.

### Key Entities

No new stored data. The queue state gains, for teachers, the next prepared round.

## Success Criteria *(mandatory)*

- **SC-001**: No main bar is visible in the room from any entry point, in all tests and pictures.
- **SC-002**: A teacher runs a round of three students, with grades, using only the main button and grade choices.
- **SC-003**: Starting a prepared round creates zero extra rounds in 100 repeated and concurrent attempts.
- **SC-004**: In every tested interruption, the microphone is never open without the room saying so.
- **SC-005**: Every state has reviewed pictures in both languages and themes, at 320 dp and with 200% text, with no cut text and no control smaller than 48 dp.
- **SC-006**: A student and a teacher each finish a full session on real phones, including one incoming call and one network drop.

## Assumptions

- The existing authorization, media boundary (ADR-015), and idempotency rules stay.
- No database change is expected. If planning shows one is needed, it needs an ADR and Karim's approval.
- The round form and the queue settings keep their approved v3 look.
- The three Flutter test layers change together with the screen.
