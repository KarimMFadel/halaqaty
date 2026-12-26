# Feature Specification: Session Summary and Follow-up Report

**Feature Branch**: `011-follow-up-message`
**Created**: 2026-12-25
**Status**: Approved to build, 2026-12-26
**Input**: After a session, staff see who recited and the grades, and share a picture about one student from their own phone. [FEATURES.md, F-011](../../docs/management/product/FEATURES.md#f-011-reports--statistics), first part.

## Scope

After a session, current staff open its summary: every student with attendance, what they
recited, and the grade. From a student's row they open a report about that session: a
read-only picture with sections. They may add a ready phrase or their own words, see the
picture as it will be sent, and share it from their own phone.

"Staff" means a current teacher or supervisor of the circle. Both have the same rights here.

The [sample](../../docs/engineering/design/follow-up-message-sample.html) shows the screens.
It is a sample; this specification decides behaviour.

**Not included:** a PDF, a weekly or monthly report, one report for several students, a
parent's contact or account, a list of what was shared, rankings, heatmaps, AI, the reasons
a student did not recite, and the coverage of the whole circle.

**Later, recorded in FEATURES.md and not prepared here:** sending by the application to a
parent's WhatsApp number, and a notification to a parent's own account.

## Clarifications

### Settled with Karim, 2026-12-23

- Q: What do staff see after a session? → A: Who recited, who did not, and the grades.
- Q: What does a report cover? → A: One session and one student. Staff choose which students.
- Q: What is in it? → A: Attendance, what was recited of each kind, the grade, and the next assignment (F-021).
- Q: Can staff add a note? → A: Yes, a ready phrase or their own words. It goes into the report only and is never stored in the student's record.
- Q: Who sends it? → A: Staff, from their own phone. The application sends nothing and stores no parent contact.
- Q: How does the student know? → A: From a fixed line on the circle page. No notice for each report.

### Decided by Karim, 2026-12-26

- Q (K1): A student who is 18 or over? → A: The same as any student. Nothing about age or permission on any screen.
- Q: What does the parent receive? → A: A read-only picture with sections (attendance, recitation with grades, next assignment, the teacher's word), not running text. He approved its look; the sample shows it. A section with nothing in it is not shown.
- Q: Automatic WhatsApp, and a parent's notification? → A: Later. The first is a paid service; the second needs the family account.

### Settled by recommendation, 2026-12-26

Karim was shown these recommendations twice and told that work would go on with them. He
said to go ahead and objected to none. They are not his own words.

- Q (K2): In which language is the report? → A: It opens in the language staff use, with a choice of Arabic or English for this report only.
- Q (K3): How is the grade "Repeat" written to a parent? → A: «يُعاد التسميع بعد مزيد من التثبيت», "To be recited again after more practice". The other grades keep their names.
- Q (K4): Is a shared report marked? → A: Only while the summary is open. The application cannot know that anything was sent.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - See the session's summary (Priority: P1)

Staff open an ended session and see, for each student, attendance, what was recited, and
the grade.

**Why this priority**: It is useful without any report, and the report starts from it.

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

### User Story 2 - Share a report about one student (Priority: P1)

Staff open a student's report, see the picture, and share it.

**Why this priority**: It is the feature. It replaces typing the same facts into WhatsApp.

**Independent Test**: Open the report of a student who recited, share it to another
application, and compare the picture received with the one on screen and with the summary.

**Acceptance Scenarios**:

1. **Given** a student who recited, **When** staff open the report, **Then** the picture shows the student, the circle, the session's day, attendance, each turn with its range and grade, and the next assignment.
2. **Given** a student who did not recite, **When** staff open the report, **Then** it has no recitation section and gives no reason.
3. **Given** a turn graded "Repeat", **When** staff open the report, **Then** the grade is the kind sentence. (K3)
4. **Given** no next assignment, or no note, **When** staff open the report, **Then** that section is not shown.
5. **Given** the report, **When** staff press Share, **Then** the phone's own list of applications opens with exactly the picture on screen.
6. **Given** staff opened the share list, **When** they return to the summary, **Then** that student's row says so, and the mark is gone once the summary is closed. (K4)
7. **Given** the report in Arabic, **When** staff choose English, **Then** only the report changes. (K2)

---

### User Story 3 - Add the teacher's word (Priority: P2)

Staff add ready phrases or their own words.

**Why this priority**: The report is already usable, but a personal word is what a parent values.

**Independent Test**: Add a phrase and own words, share, leave, and open the report again:
nothing of what was added is there.

**Acceptance Scenarios**:

1. **Given** the report, **When** staff tap a phrase, **Then** it appears in the picture, and tapping it again removes it.
2. **Given** the report, **When** staff write their own words, **Then** the picture shows them after the phrases.
3. **Given** the report, **When** staff look for a way to change attendance, a range, a grade, or the assignment, **Then** there is none here: these come from the session.
4. **Given** own words that were not shared, **When** staff go back, **Then** they are asked once before the words are lost.
5. **Given** a phrase and own words, **When** staff choose the other language, **Then** the phrase changes to that language and their own words stay as written.
6. **Given** a report with a note was shared, **When** anyone looks anywhere in the application, **Then** the note is nowhere.

---

### User Story 4 - The student knows (Priority: P1)

A fixed line on the circle page tells the student that staff may share a summary of their
sessions with their parent.

**Why this priority**: Sharing about a person who was not told is not acceptable, so it ships in the same version as story 2.

**Independent Test**: Open the circle page as a student in both languages and find the line without opening another screen.

**Acceptance Scenarios**:

1. **Given** a student in an active circle, **When** they open the circle page, **Then** the line shows.
2. **Given** staff share a report, **When** the student uses the application, **Then** nothing new appears for them.

### Edge Cases

- **Several turns of one kind, or the same range twice:** every completed turn is listed, oldest first. None is hidden or merged.
- **A test round:** listed as "Test" with its grade, like any other.
- **A turn that was skipped, or that the student was allowed to leave:** the student is among those who did not recite. Neither the summary nor the report gives the reason.
- **Marked absent or excused, but recited:** both facts stay, as F-007 keeps them. Staff see the picture before sharing.
- **An excuse, or a correction, with a private reason:** staff see it in the summary as today. It is never in the report.
- **The teacher's stored note on a recitation:** not in the report. It was written for the student.
- **A grade or attendance corrected after sharing:** the application cannot change what was shared. The report opened again has the new values.
- **An older session:** the report has that session's facts and today's open assignment, because no history of assignments is kept (ADR-044).
- **Part of the assignment was recited:** the report shows the part as the student sees it in My progress, not the suggested rest.
- **Attendance is being corrected, or something is loading again:** the report button waits, so that a report never shows the old value.
- **The newest attendance did not load, or a correction was refused or not confirmed:** the summary says so and offers to load again. No report opens until it has loaded.
- **The assignment could not be loaded:** no report opens until it loads, so that a missing part never looks like "no assignment". The summary still shows.
- **A student who left, was removed, became staff, or whose account is closed or waiting for deletion:** their row stays in the summary as the records allow, with no report.
- **An erased person without a kept name:** shown last, as today, under "Deleted accounts", and not counted: the application cannot say whether they recited.
- **An archived circle:** attendance shows as today. No summary and no reports; they return if the circle is reopened.
- **An old session with no attendance record:** students who recited are listed with "Not recorded", and the report has no attendance section.
- **The turns could not be loaded:** attendance shows as today, with an offer to try again. Nobody is said not to have recited, and no report opens.
- **The session ended a moment ago and attendance is not ready:** the summary says so and offers to load again.
- **No connection:** the summary cannot open and offers to try again; nothing old is shown as current. A report already on screen can still be shared.
- **A name in the other script, or with numbers:** it does not reorder the words around it.
- **A person who gave no name:** the report uses the application's word for a member.
- **A long name, many turns, a range across Surahs, or a long note:** lines wrap and the picture grows in height. Nothing is cut.
- **Large text, bold text, or dark mode on the phone:** the picture is the same for everyone. On screen it can be opened large and zoomed, and a screen reader reads its content.
- **The share list cannot open:** the screen says so and staff can press Share again.
- **The phone closes the application while the other one is still sending:** the picture stays readable for ten minutes.
- **Two members of staff share about the same student:** possible. Neither is told about the other.

## Requirements *(mandatory)*

### Functional Requirements

**Summary**

- **FR-001**: Staff MUST be able to open the summary of any ended session of an active circle, from the ended room and from every place that opens an ended session today.
- **FR-002**: The summary MUST show the session's day and time, how many students recited out of those listed, and each student once with their attendance and every completed turn: kind, range, and grade if there is one.
- **FR-003**: Students who recited MUST come first, then those who did not, by name inside each group. It MUST NOT order or count students by grade.
- **FR-004**: Correcting attendance MUST keep working from the same screen, under the same rules as today.
- **FR-005**: Only current staff of the circle MAY read the summary. A student, a former member of staff, staff of another circle, and anyone in an archived circle MUST be refused.

**Report**

- **FR-006**: Staff MUST be able to open a report for each listed person who is still a student of the circle with an open account, and for nobody else. The application MUST NOT offer to choose all students or to share for several at once.
- **FR-007**: The report MUST be one picture with, in this order: the student's name, the circle's name, and the session's day; attendance; each completed turn with its kind, range, and grade if there is one; the next assignment, one line for each open part; and the teacher's word.
- **FR-008**: A section with nothing in it MUST NOT be shown.
- **FR-009**: The report MUST NOT blame, and MUST NOT compare with others. Its texts are in [contracts/report-content.md](contracts/report-content.md).
- **FR-010**: "Repeat" MUST be written as the sentence in those texts; the other grades keep the application's names. (K3)
- **FR-011**: The report MUST open in the language the person chose for the application, and MUST offer the other one for this report only. The rest of the screen does not change. (K2)
- **FR-012**: The picture MUST have the same width and look on every phone, whatever the text size, bold text, or dark mode. It MUST grow in height so that nothing is cut.
- **FR-013**: Staff MUST be able to add and remove each ready phrase and to write up to 300 characters of their own. They MUST NOT be able to change anything else in the report.
- **FR-014**: Staff MUST see the picture before sharing. Share MUST open the phone's own share list with exactly that picture. The application MUST NOT ask for a storage permission.
- **FR-015**: Staff MUST be asked before leaving with own words that were not shared.

**Privacy**

- **FR-016**: The picture, the note, and the fact that something was shared MUST NOT reach the server or a log. Handing a picture to another application needs a temporary file, so one is written only when staff press Share, in the application's own private folder. The application MUST delete it ten minutes later if it is running then, and all of them at sign-out. The phone may stop or close the application while another one is in front, so whenever it is started or comes back it MUST delete those older than ten minutes at once, and the younger ones when their ten minutes pass. If the application is never opened again, the file stays in its private folder, which other applications cannot open, until the phone clears it or the application is removed. The ten minutes let the receiving application finish reading. The mark on the summary lasts only while it is open. (K4)
- **FR-017**: The report MUST NOT hold: another student's name or result, the reason of an excuse or a correction, the teacher's stored note, an address or link, or an identifier. The file's name MUST NOT hold the student's name or an identifier.
- **FR-018**: The report screen MUST say that the application does not send the report and deletes its temporary copy, and that it is for the student's parent only. It MUST NOT mention age or permission. (K1)
- **FR-019**: The circle page of an active circle MUST tell its students, always and without a tap, that staff may share a summary of their sessions with their parent. It MUST ship in the same version as the report.
- **FR-020**: The privacy policy MUST say the same in both languages before the feature reaches real people.

**Screens**

- **FR-021**: Every new part of the screens MUST work in Arabic RTL and English, light and dark, at 320 dp and 200% text, with touch targets of 48 dp and names for screen readers, and MUST define loading, empty, error, and ready states. The picture on screen MUST give a screen reader the same content, and MUST open large with zoom.

### Key Entities

- **Session summary**: one ended session's students with their attendance and completed turns. It is read from existing records and stored nowhere.
- **Follow-up report**: a picture made on the phone from the summary, the open assignment, and the note. It exists while its screen is open, and as the temporary file of FR-016.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: From the ended room, staff reach a ready report in two taps, and the phone's share list in three.
- **SC-002**: For five students, staff open the share list for all five in at most three minutes, without typing.
- **SC-003**: In every case of the content table, the picture matches the summary, with no missing or extra fact.
- **SC-004**: The picture is received whole and readable in WhatsApp on Android, in both languages.
- **SC-005**: With the application open, no picture older than ten minutes can be found in its folder, and none at all after signing out. No picture or note is ever on the server.
- **SC-006**: Every request from someone outside FR-005 is refused.
- **SC-007**: In the closed trial, the teacher is asked what they really send to parents, and what the report lacks.

## Assumptions

- Staff share from the phone where they use the application. The day in the report follows the staff member's own timezone, like every date they see.
- The heading "The teacher's word" is the approved one, also when a supervisor writes it.
- The first release is Android only; the iPhone check waits with the others.
- How far back the circle's list of sessions reaches does not change.
