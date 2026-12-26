# Feature Specification: Session Summary and Follow-up Message

**Feature Branch**: `011-follow-up-message`
**Created**: 2026-12-25
**Status**: Draft, waiting for Karim. K1 is decided; K2 to K4 below are recommendations, not approvals.
**Input**: After a session, staff see who recited and the grades, and share a ready message about one student from their own phone. [FEATURES.md, F-011](../../docs/management/product/FEATURES.md#f-011-reports--statistics), first part.

## Scope

After a session, current staff open its summary: every student with attendance, what they
recited, and the grade. From a student's row they open a ready message about that session,
read it, change it if they like, and share or copy it from their own phone.

"Staff" means a current teacher or supervisor of the circle. Both have the same rights here.

The [sample](../../docs/engineering/design/follow-up-message-sample.html) shows the screens.
It is a sample; this specification decides behaviour.

**Not included:** a PDF, a weekly or monthly message, sending by the application, one message
for several students, a parent's contact or account, a list of what was shared, rankings, heatmaps, AI, the
reasons a student did not recite, and the coverage of the whole circle.

## Clarifications

### Settled with Karim, 2026-12-23

Not reopened here.

- Q: What do staff see after a session? → A: Who recited, who did not, and the grades.
- Q: What does a message cover? → A: One session and one student. Staff choose which students.
- Q: What is in it? → A: Attendance, what was recited of each kind, the grade, and the next assignment (F-021).
- Q: Can staff add a note? → A: Yes, a ready phrase or their own words. It goes into the message only and is never stored.
- Q: Who sends it? → A: Staff, from their own phone. The application sends nothing and stores no parent contact.
- Q: How does the student know? → A: From a fixed line on the circle page. No notice for each message.

### Decided by Karim, 2026-12-26

- Q (K1): A student who is 18 or over: may the message go to a parent? → A: Yes, the same as for any student. Staff have no part in the student's age or in asking permission, and the screen shows no reminder about either. Whether an adult son or daughter stays under a parent's account is between the two of them, and belongs to the family account (on hold), not here.
- Q: What does the parent receive on WhatsApp? → A: A read-only picture with sections (attendance, recitation and grades, next assignment, the teacher's word), not running text. The requirements below still describe text and are rewritten before any code.
- Q: How is a parent with an account told? → A: By a notification, not a chat message; tapping it opens the child's evaluation page. WhatsApp to the parent's registered number is an optional setting. Both need the family account (on hold, draft PR 121), which is not built, so they are not part of this specification.

### Open for Karim, 2026-12-25

Requirements marked (Kn) follow the recommendation and change if Karim answers otherwise.

| # | Question | Recommended assumption and reason | Other options |
|---|---|---|---|
| K2 | In which language is the message when the parent reads another one? | **It opens in the language staff use, with a choice of Arabic or English for this message only.** The parent, not the teacher, reads it | Always the staff member's language; or always Arabic |
| K3 | How is the grade "Repeat" written to a parent? | **As a sentence: «يُعاد التسميع بعد مزيد من التثبيت».** «إعادة» alone can read as failure. The other four grades keep their names | The word «إعادة» as in the application; or no weak grade in the message |
| K4 | Does the application mark whose message was shared? | **Only while the summary is open.** It helps staff go through several students, and the application cannot know that anything was sent | No mark; or a mark that is kept, which needs a new table and says something the application cannot prove |

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See the session's summary (Priority: P1)

Staff open an ended session and see, for each student, attendance, what was recited, and
the grade.

**Why this priority**: It is useful without any message, and the message starts from it.

**Independent Test**: End a session in which one student recited twice, one attended without
reciting, one was absent, and one was excused. Open the summary as the supervisor and compare
each row with the records.

**Acceptance Scenarios**:

1. **Given** a session that just ended, **When** staff press "Session summary" in the ended room, **Then** they see how many students recited, then those who recited, then those who did not.
2. **Given** a student with two completed turns, **When** the summary shows, **Then** both turns are listed in the order recited, each with its kind, range, and grade.
3. **Given** a turn in a round without grades, **When** the summary shows, **Then** the turn is listed with no grade and no words about a missing one.
4. **Given** an older session in the circle's list, **When** staff open it, **Then** the same summary shows.
5. **Given** attendance or a grade was corrected, **When** the summary is opened or refreshed, **Then** it shows the latest value.
6. **Given** a student, **When** they open an ended session, **Then** they see their own attendance as today, and no summary.
7. **Given** nobody recited, **When** staff open the summary, **Then** it says so and still lists attendance.

---

### User Story 2 - Share a message about one student (Priority: P1)

Staff open a student's message, read it, and share or copy it.

**Why this priority**: It is the feature. It replaces typing the same facts into WhatsApp.

**Independent Test**: Open the message for a student who recited, share it to another
application, and compare the text with the summary. Repeat with "Copy".

**Acceptance Scenarios**:

1. **Given** a student who recited, **When** staff open the message, **Then** it holds the greeting, the student, the circle, the session's day, attendance, each turn with its range and grade, and the next assignment.
2. **Given** a student who was absent, **When** staff open the message, **Then** it says kindly that no attendance was recorded, and has no part about reciting.
3. **Given** a student who attended and did not recite, **When** staff open the message, **Then** it says there was no recitation in this session, without a reason.
4. **Given** a turn graded "Repeat", **When** staff open the message, **Then** the grade is a kind sentence. (K3)
5. **Given** no next assignment, **When** staff open the message, **Then** the part about it is left out.
6. **Given** the message, **When** staff press Share, **Then** the phone's own list of applications opens with exactly the text on screen.
7. **Given** the message, **When** staff press Copy, **Then** exactly the text on screen is copied and the screen says so.
8. **Given** staff used Share or Copy, **When** they return to the summary, **Then** that student's row says which was used, and the mark is gone once the summary is closed. (K4)

---

### User Story 3 - Change the message and add a note (Priority: P2)

Staff add a ready phrase, write their own words, or change any part of the text.

**Why this priority**: The ready text is already usable, but a personal word is what a parent values.

**Independent Test**: Add a phrase, change a line, share, leave, and open the message again:
it is the ready text, with nothing of what was added.

**Acceptance Scenarios**:

1. **Given** the message, **When** staff tap a phrase, **Then** it is added at the end as its own line, and tapping it again removes it.
2. **Given** the message, **When** staff write in it, **Then** any part can be changed, also the facts.
3. **Given** a changed message, **When** staff choose the other language or "Original text", **Then** they are asked first, because their changes will be lost.
4. **Given** a changed message that was neither shared nor copied, **When** staff go back, **Then** they are asked once before it is lost.
5. **Given** a message with a note was shared, **When** the student, other staff, or the same person look anywhere in the application, **Then** the note is nowhere.

---

### User Story 4 - The student knows (Priority: P1)

A fixed line on the circle page tells the student that staff may share a summary of their
sessions with their parent.

**Why this priority**: Sharing about a person who was not told is not acceptable, so it ships in the same version as story 2.

**Independent Test**: Open the circle page as a student in both languages and find the line without opening another screen.

**Acceptance Scenarios**:

1. **Given** a student in an active circle, **When** they open the circle page, **Then** the line shows.
2. **Given** staff share a message, **When** the student uses the application, **Then** nothing new appears for them.

### Edge Cases

- **Several turns of one kind, or the same range twice:** every completed turn is listed, oldest first. None is hidden or merged.
- **A test round:** listed as "Test" with its grade, like any other.
- **A turn that was skipped, or that the student was allowed to leave:** the student is among those who did not recite. Neither the summary nor the message gives the reason.
- **Marked absent or excused, but recited:** both facts stay, as F-007 keeps them. Staff see the text before sharing.
- **An excuse, or a correction, with a private reason:** the reason is never in the message.
- **The teacher's stored note on a recitation:** not in the message. It was written for the student. Staff can write what they want the parent to read.
- **A grade or attendance corrected after sharing:** the application cannot change what was shared and does not know who has it. The message opened again has the new values, and staff share it if they wish.
- **An older session:** the message has that session's facts and today's open assignment, because no history of assignments is kept (ADR-044). Its heading says "Next assignment", which is still true on the day it is read.
- **Part of the assignment was recited:** the message shows the part as the student sees it in My progress, not the suggested rest.
- **The assignment could not be loaded:** no message opens until it loads, so that a missing part never looks like "no assignment". The summary still shows.
- **A student who left, was removed, became staff, or whose account is closed or waiting for deletion:** their row stays in the summary as the records allow, with no message. An erased person shows as today, without a name.
- **An archived circle:** attendance shows as today. No summary and no messages; they return if the circle is reopened.
- **An old session with no attendance record:** students who recited are listed with "Not recorded", and the message leaves attendance out.
- **The turns could not be loaded:** attendance shows as today, with an offer to try again. Nobody is said not to have recited, and no message opens.
- **The session ended a moment ago and attendance is not ready:** the summary says so and offers to load again.
- **No connection:** the summary cannot open and offers to try again; nothing old is shown as current. A message already on screen can still be read, changed, and copied.
- **A name or circle in the other script, or with numbers:** each stands on its own labelled line, so it cannot reorder the words around it.
- **A person who gave no name:** the message uses the application's word for a member. Staff can type the name.
- **A long message:** the text scrolls, the buttons stay in place, and nothing is cut when shared.
- **No application can receive the text:** Copy still works.
- **Two members of staff share about the same student:** possible. Neither is told about the other.

## Requirements *(mandatory)*

### Functional Requirements

**Summary**

- **FR-001**: Staff MUST be able to open the summary of any ended session of an active circle, from the ended room and from every place that opens an ended session today.
- **FR-002**: The summary MUST show the session's day and time, how many students recited out of those listed, and each student once with their attendance and every completed turn: kind, range, and grade if there is one.
- **FR-003**: Students who recited MUST come first, then those who did not, by name inside each group. It MUST NOT order or count students by grade.
- **FR-004**: Correcting attendance MUST keep working from the same screen, under the same rules as today.
- **FR-005**: Only current staff of the circle MAY read the summary. A student, a former member of staff, staff of another circle, and anyone in an archived circle MUST be refused.

**Message**

- **FR-006**: Staff MUST be able to open a message for each listed person who is still a student of the circle with an open account, and for nobody else. The application MUST NOT offer to choose all students or to share for several at once.
- **FR-007**: The ready text MUST hold, in this order: a greeting; the student's name; the circle's name; the session's day; attendance; each completed turn with its kind, range, and grade if there is one; and the next assignment, one line for each open part.
- **FR-008**: A part with nothing to say MUST be left out. "No recitation in this session" MUST appear only for a student who was present or late and did not recite.
- **FR-009**: The wording MUST fit any student without naming a gender, MUST NOT blame, and MUST NOT compare with others. The approved texts are in [contracts/message-text.md](contracts/message-text.md).
- **FR-010**: "Repeat" MUST be written as the sentence in the approved texts; the other grades keep the application's names. (K3)
- **FR-011**: The message MUST open in the language the person chose for the application, and MUST offer the other one for this message only. The rest of the screen does not change. (K2)
- **FR-012**: Every line MUST start with a word in the message's language, ranges MUST be written with words between the numbers, and the text MUST hold no invisible direction marks and no formatting signs of its own.
- **FR-013**: Staff MUST be able to change the whole text and to add or remove each ready phrase.
- **FR-014**: Share MUST open the phone's own share list, and Copy MUST copy. Both MUST use exactly the text on screen. An empty text MUST NOT be shared or copied.
- **FR-015**: Staff MUST be asked before their changes are lost, by another language, "Original text", or leaving before sharing or copying.

**Privacy**

- **FR-016**: The text, the note, and the fact that something was shared or copied MUST NOT reach the server, a log, or the phone's storage. After Share or Copy, the marks on the summary MUST last only while it is open. (K4)
- **FR-017**: The ready text MUST NOT hold: another student's name or result, the reason of an excuse or a correction, the teacher's stored note, an address or link, or an identifier.
- **FR-018**: The message screen MUST say that the application does not send or keep the message, and that it is for the student's parent only. It MUST NOT ask staff about the student's age or permission. (K1)
- **FR-019**: The circle page of an active circle MUST tell its students, always and without a tap, that staff may share a summary of their sessions with their parent. It MUST ship in the same version as the message.
- **FR-020**: The privacy policy draft MUST say the same in both languages before the feature reaches real people.

**Screens**

- **FR-021**: Every new part MUST work in Arabic RTL and English, light and dark, at 320 dp and 200% text, with touch targets of 48 dp and names for screen readers, and MUST define loading, empty, error, and ready states.

### Key Entities

- **Session summary**: one ended session's students with their attendance and completed turns. It is read from existing records and stored nowhere.
- **Follow-up message**: text made on the phone from the summary and the open assignment. It exists only while its screen is open.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: From the ended room, staff reach a ready message in two taps, and the phone's share list in three.
- **SC-002**: For five students, staff open the share list for all five in at most three minutes, without typing.
- **SC-003**: In every case of the text table, the ready text matches the summary, with no missing or extra fact.
- **SC-004**: Ranges and names read in the right order after sharing to WhatsApp on Android, in both languages.
- **SC-005**: After sharing, nothing about the message or its note can be found on the server or after closing the application.
- **SC-006**: Every request from someone outside FR-005 is refused.
- **SC-007**: In the closed trial, the teacher is asked what they really send to parents, and what they changed in the ready text.

## Assumptions

- K2 to K4 as recommended, until Karim answers.
- Staff share from the phone where they use the application. The day in the message follows the staff member's own timezone, like every date they see.
- F-021's live-room part is merged first. Its names for the kinds, near and far revision, are used here.
- The first release is Android only; the iPhone check waits with the others.
- How far back the circle's list of sessions reaches does not change.
