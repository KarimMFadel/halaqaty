# Feature Specification: Home Dashboard

**Feature Branch**: `024-home-dashboard`
**Created**: 2026-12-31
**Status**: Approved by Karim, 2026-12-31, with Q1 to Q4 as recommended.
**Input**: Home feels empty. It should say what is coming, what waits for the person, how they are doing, and what is new, on the phone and on the web together. [Sample](../../docs/engineering/design/home-dashboard-sample.html)

## Scope

Home becomes a page of short conclusions. Each one opens the page that already holds the
details. The phone and the web show the same facts from the same source, in two layouts:
the phone gives one glance without scrolling, and the web shows every card.

The [sample](../../docs/engineering/design/home-dashboard-sample.html) is the approved
target for the look. This specification decides behaviour. Where they differ, the
difference is listed under "Differences from the sample".

**Words used here**

| Word | Meaning |
|---|---|
| Staff | A current teacher or supervisor of an active circle |
| Learning side, circles side | The Home of a student («حفظي») and of staff («حلقاتي») |
| Recited | Covered by a completed turn in a session, as the Quran map counts it |
| Fully recited Surah | Every Ayah was recited at least once. It does **not** mean memorised: only a teacher's assessment does |
| Weak grade | "Needs review" or "Repeat" |
| Same passage | Compared with one chosen recitation: another graded one of the same student that shares at least half of the Ayahs of each |
| Attended session | An ended session the student was present or late in, or excused but recited, as F-007 counts it |

**Not included:** a list of my circles or quick links on Home (both are in the navigation),
points, badges, day streaks, comparing students with each other, percentages rings,
heatmaps, attendance warnings, new detail pages, new notifications, choosing or moving
cards, a Home stored for use without a connection, and app staff reports on Home.

## Clarifications

### Settled with Karim, 2026-12-31

- Q: Is the look approved? → A: Yes, the sample, for the phone and the web.
- Q: Phone first, then web? → A: No. Both are specified, built and released together.
- Q: May Home show one view across a teacher's circles, which F-010 left until a teacher asks? → A: Yes, by approving the sample. Only the summaries here; a full list of students across circles still waits.
- Q: Does Home repeat what other pages show? → A: No. It shows a conclusion and opens the page.

### Settled with Karim, 2026-12-31, second part

Karim approved all four answers as recommended.

| # | Question | Answer and reason |
|---|---|---|
| Q1 | When does a student appear under "Who needs you"? | **After 14 days without a recitation, if the circle held at least two sessions in that time.** The existing support mark needs 7 attended sessions in a row, which is over a month in a weekly circle, and it never shows a student who stopped coming. The two sessions keep a circle on holiday from listing everyone, and a session the student was excused from does not count, as for the support mark |
| Q2 | Does "Waiting for you" include recitations without a grade, as the sample shows? | **No, remove it.** A turn has no grade only when the teacher chose a round without grades. The follow-up report already says nothing about a missing grade (F-011). Counting it would blame the teacher for a choice |
| Q3 | How long does a fully recited Surah wait for assessment on Home? | **30 days after it was last recited.** Without a limit, a teacher who does not use assessments sees a number that only grows. Older ones stay on the student's page |
| Q4 | Does the closed trial wait for this feature? | **No.** The trial can start with the current Home. The new one goes in when it is ready |

## User Scenarios & Testing

### User Story 1 - The student opens Home and knows what is next (Priority: P1)

A student opens the app or the site. The first block says how long is left until the next
session, in which circle, and what to prepare for it. If the session is live, it says so
and offers to join.

**Why this priority**: It is the question a student opens the app with, and it fixes a
known fault: Home on the phone shows the wrong next session after Calendar was browsed.

**Independent Test**: With one planned session and one assignment, open Home on both
platforms and compare with Calendar and My progress.

**Acceptance Scenarios**:

1. **Given** a session tomorrow at 5:00 PM and an open assignment in that circle, **When** the student opens Home, **Then** the block shows the time left, the circle, the time in the student's time zone, the parts, and one button that opens the assignment in My progress.
2. **Given** the open parts would cover the last missing Ayahs of a Surah, **When** the block shows, **Then** it says that this completes the recitation of that Surah.
3. **Given** the session is live, **When** Home shows, **Then** the block says "Now" and "Join" is the only gold button; it opens the room through the existing checks.
4. **Given** the only next session is next month, **When** the student opens Home, **Then** it shows that session, also after another month was opened in Calendar.
5. **Given** no assignment is set, **When** the block shows, **Then** it says that the assignment appears when the teacher sets it, with no button.
6. **Given** the web, **When** the block shows, **Then** a strip of seven days marks the days with sessions and opens Calendar.

---

### User Story 2 - Staff see what is waiting for them (Priority: P1)

A teacher or supervisor sees the next session across all their circles, which students have
no assignment for it, and one card with everything that needs an answer in all circles.

**Why this priority**: Today staff must open each circle to find a join request or an excuse.

**Independent Test**: With two circles, a join request in one and an excuse in the other,
open Home and reach both answers from it.

**Acceptance Scenarios**:

1. **Given** 8 of 10 students in the next session's circle have an assignment, **When** the teacher opens Home, **Then** the block shows one mark per student, "8 of 10", the names of those left, and a button to set their assignments.
2. **Given** two join requests, one pending excuse and two fully recited Surahs without a decision, **When** the teacher opens Home, **Then** the card says 5 things need an answer and lists the three kinds.
3. **Given** a kind has one entry, **When** it is pressed, **Then** its own page opens. **Given** it has several, **Then** a small menu lists them by circle, or by student and Surah, and each opens its page.
4. **Given** a supervisor, **When** the card shows, **Then** it never counts Surahs waiting for assessment, because only a teacher may decide.
5. **Given** nothing waits, **When** the card shows, **Then** it says so.

---

### User Story 3 - The student sees progress and gets honest encouragement (Priority: P1)

The student sees the nearest milestone, how the grade of one passage changed, which
memorised Surahs were not revised lately, and the 30 Juz' of their journey.

**Why this priority**: This is what makes Home worth opening on a day without a session.

**Independent Test**: Seed recitations and assessments, open Home, and check each sentence
against the Quran map and the recitation list.

**Acceptance Scenarios**:

1. **Given** 38 of 44 Ayahs of Al-Ma'arij were recited, **When** Home shows, **Then** it says 6 are left, and pressing opens that Surah.
2. **Given** the latest grade of a passage is better than the one before, **When** Home shows, **Then** it says so with up to three grades, their dates, and the teacher's note if there is one.
3. **Given** a weak latest grade, **When** Home shows, **Then** its card comes first, in the care colour, names the passage and the teacher's note, and asks to review it before the next session. It uses no word of failure or blame.
4. **Given** two memorised Surahs not revised for 30 days, **When** Home shows, **Then** the card says how many, with the Surahs grouped by days since revision.
5. **Given** a fully recited Juz' and two started ones, **When** the web Home shows, **Then** the strip marks them, and the words say "recited", never "memorised".
6. **Given** a recitation in each of the last five attended sessions, **Then** one line says so. **Given** the run is shorter than three, **Then** nothing is said about it.

---

### User Story 4 - Staff see who and what needs attention (Priority: P2)

Staff see the students who have not recited for long, how the last six sessions went, which
students finished reciting a Surah this week, and one Surah with many weak grades.

**Why this priority**: It helps staff choose, but the answers of story 2 come first.

**Independent Test**: Seed two circles, open Home, and check each card against circle progress.

**Acceptance Scenarios**:

1. **Given** three students past the limit of Q1, **When** Home shows, **Then** they are listed from the longest time, each opening their own progress in that circle. No grade and no rank is shown.
2. **Given** six ended sessions of the next session's circle, **When** Home shows, **Then** each shows how many attended and how many recited.
3. **Given** students who finished reciting a Surah in the last 7 days with no weak grade left in it, **Then** the card names at most three and counts the rest.
4. **Given** a Surah with weak grades from at least two students in 30 days, **Then** the card names it and suggests a revision round.

---

### User Story 5 - A person who is both, and a new person (Priority: P2)

**Independent Test**: Sign in with an account that teaches one circle and learns in
another, then with a new account.

**Acceptance Scenarios**:

1. **Given** both roles, **When** Home shows, **Then** two buttons switch between «حفظي» and «حلقاتي» at once, without loading, and the choice is kept on that device for that account. **Given** the hidden side has a live session, **Then** its button says "Now".
2. **Given** a new account, **When** Home shows, **Then** it offers to discover a circle, open an invite link, or create a circle, and shows the 30 Juz' empty.
3. **Given** a new account with a waiting invitation or join request, **Then** a line above these says so and opens it.
4. **Given** a person who left all circles, **Then** the start options show together with the journey from their own history.

---

### User Story 6 - What is new (Priority: P3)

The web Home lists up to three unread things. The phone keeps them on the bell.

**Acceptance Scenarios**:

1. **Given** four unread messages in one circle, **When** the list shows, **Then** they take one line with the number and the circle's name, and it goes once the chat is read.
2. **Given** a new grade, **When** its line is pressed, **Then** the recitation opens and the notification becomes read.

### Edge Cases

- **Start time passed, not started yet:** the block says it is time. A student has no button; staff get only a button that opens Calendar, where Start is.
- **Unplanned live session:** it shows as live, like a planned one.
- **Two live sessions, or two at the same time:** the one that started first, then by circle name.
- **Cancelled, moved or stopped occurrences:** as Calendar shows them.
- **No session in the next 60 days:** the block says that none is planned. An open assignment still shows, from the circle whose part was set last.
- **An excuse for the next session:** a waiting or accepted excuse shows on the block. After an accepted one, the assignment button is not gold.
- **The countdown:** days when 48 hours or more are left, then hours, then minutes. It moves by itself, and Home reloads when it ends. A wrong clock on the device does not change it.
- **Nearest milestone:** the Surah already named in the session block is not repeated. A Surah with less than half recited says how many Ayahs were recited, not how many are left. Surahs over 60 Ayahs show a bar instead of one mark per Ayah. A Surah approved as memorised is left out.
- **A first grade, or a recitation without a grade:** no comparison is made.
- **A weak grade:** shows until the same passage, or a longer recitation that contains it, gets a grade that is not weak, or for 30 days. Its title says "before tomorrow's session", "before today's session" or "before the next session"; without a planned session, or while it is live, only "Review it".
- **An excuse nobody can answer**, because the session was cancelled or is the person's own: not counted.
- **A planned session that ended without starting:** Home loads again at its end and shows the next one.
- **A member without any recitation:** the journey shows the 30 Juz' empty with the promise of the first one, as for a new account. It is the only chart that may be empty.
- **A grade that fell but is not weak:** Home says nothing.
- **A corrected grade or attendance:** Home shows the corrected value the next time it loads.
- **A student without recitations for "Who needs you":** the days count from joining the circle.
- **Someone who erased their account:** never named. A closed or left student is not listed.
- **An archived circle:** nothing from it, except the student's own past recitations.
- **A card without data:** it is not shown and the next one takes its place. Apart from the journey, Home never shows an empty chart.
- **Loading fails:** the first time, one message with "Try again". Later, the last data stays with a line that it may be out of date.
- **Role changed while Home is open:** the next load shows only what the person may see now.
- **Large text or a narrow phone:** Home scrolls; nothing is cut off.

## Requirements

### Functional Requirements

**Both sides**

- **FR-001**: Home MUST show the same facts, words and destinations on the phone and on the web, in Arabic and English, light and dark.
- **FR-002**: Home MUST get everything it shows from one read of the current data, made for the signed-in person only.
- **FR-003**: Home MUST find its own next session, up to 60 days ahead, independent of what Calendar shows.
- **FR-004**: Home MUST show at most one gold button at a time.
- **FR-005**: Every card MUST open an existing page. That page checks access again.
- **FR-006**: Home MUST load again whenever it becomes visible, including on return from a page opened from it, and after a new notification, after the connection returns, when a planned session it shows reaches its start or end, once a minute while it shows a live session, and on pull on the phone. A burst of notifications MUST cause at most one load in 10 seconds, and the last one MUST NOT be lost.
- **FR-007**: The server MUST send facts, not sentences. Each app writes them in the language the person chose.
- **FR-008**: Home MUST write only sentences that need no gender of the student named.
- **FR-009**: On a 390 by 844 phone at normal text size, Home MUST fit without scrolling in every state of the sample.

**Learning side**

- **FR-010**: The session block MUST show the state (coming, time reached, live, none), and the open parts of that circle: what is left of each part, when some was recited.
- **FR-011**: The phone MUST follow the sample's order. The message is the first that exists of: a weak grade, the nearest milestone, memorised Surahs due for revision, an improvement. The tiles are the improvement (after a weak grade, the milestone) and then the revision, also when nothing is due. What the message shows is not repeated in a tile. One tile alone takes the full width, and without any the journey follows. Last comes the journey, or the line of FR-014 after a weak grade. For a person with both roles this last part is left out, as in the sample.
- **FR-012**: "Memorised", "revised" and "recited" MUST mean what the Quran map means by them.
- **FR-013**: The student MUST only be compared with their own past.
- **FR-014**: After a weak grade, Home MUST show the student's own proof of improvement if one exists: a passage that went from a weak grade to "Good" or "Excellent", with both grades. Otherwise the line about attended sessions, or nothing.

**Circles side**

- **FR-015**: Everything MUST cover only active circles where the person is staff now. Former staff see nothing here.
- **FR-016**: "Waiting for you" MUST count pending join requests, pending excuses that this person can still answer and, for teachers only, fully recited Surahs waiting for a decision (Q3), with the rule the Surah page uses.
- **FR-017**: "Who needs you" MUST follow Q1 and list at most three students. On the phone it is the second tile; when nobody is listed, the good news takes its place. It MUST NOT replace or change the support mark (OQ-030).
- **FR-018**: No list of students MUST be ordered by grade or by amount recited, and no student MUST see another student's facts.
- **FR-019**: "This week's good news" MUST count a fully recited Surah in which no Ayah's last grade is weak ("Repeat" or "Needs review"), when that was not yet so 7 days ago. A recitation without a grade counts as recited, but does not make up for a weak grade (Karim, 2027-01-01). Waiting for assessment (FR-016) does not depend on the grade.

**New account and news**

- **FR-020**: Without an active circle, Home MUST show the three start options, waiting invitations and join requests, and the journey.
- **FR-021**: News MUST be unread notifications of the last 30 days, newest first, at most three. Reminders, session and turn notifications are left out, because the session block says it. Items already shown under "Waiting for you" are left out.
- **FR-022**: Opening Home MUST NOT mark anything as read. Opening a line marks its notification read; a line of messages leaves when the chat is read.
- **FR-025**: News MUST name a circle or a person only while the person may still see that message or circle, by the rules that decide its notification: not after leaving, blocking, deletion or erasure.

**Accessibility**

- **FR-023**: Every chart MUST have a text of the same meaning, no state MUST rest on colour alone, targets MUST be at least 48 by 48, and text contrast at least 4.5.
- **FR-024**: The countdown MUST NOT be announced again on every change.

### Key Entities

No new stored data. Home is worked out from sessions, schedules, assignments, recitations,
assessments, attendance, join requests, excuses and notifications.

## Success Criteria

- **SC-001**: In a check with five people, each says within 10 seconds when the next session is and what to prepare, or what waits for them.
- **SC-002**: From Home, a teacher with three circles reaches any waiting item in at most two presses.
- **SC-003**: Every sentence on Home equals what its destination page says, for a seeded set of accounts, on both platforms.
- **SC-004**: Home shows its content within 1 second on a normal connection for a teacher with 10 circles of 30 students.
- **SC-005**: The pictures of both apps match the sample side by side, in every state it has, apart from the listed differences.
- **SC-006**: No person can get another person's facts in a test of every role, former role and circle state.

## Differences from the sample

| The sample, or today | Here | Why |
|---|---|---|
| "1 recitation without a grade", and "recitations are graded" on a quiet day | Left out | Q2 |
| «يوسف لم يتلُ منذ 23 يومًا», «انضمت مريم إلى حلقة النور» | «آخر تلاوة ليوسف قبل 23 يومًا», «عضو جديد في حلقة النور» | The app does not know a person's gender, and the notification has no name |
| "Set assignments" opens a page for the circle | A small menu of the students left; each opens their progress page, where the assignment is set | There is no such page, and Home adds none |
| The web page has its own side bar and its bell beside the greeting | The site's existing side bar and header stay as they are | They belong to every page |
| Today's Home shows the title of the next session | It shows the circle, not the title, as in the sample | The circle is what people know it by |
| "Who needs you" rows are 44 high | 48 | FR-023 |
| Nothing for a session whose time came but has not started | A state of its own | A gap in the sample |
| A narrow browser window shows the phone's choice of cards | It shows every card of the web page, in the phone's order, and scrolls | The web page has no second place for them; FR-009 is about the phone app |
| "A Surah needing attention" and news on both | Web only; on the phone news stay on the bell | The phone has no room without scrolling (FR-009), and the sample shows them on the web only |
| One mark for every student's assignment | The phone draws none for a person with both roles, and neither app above 26 students | The sentence above says the same number, and the marks would not fit |
| While the session is live, only "Join" shows on the phone; the web page keeps what to prepare beside it | The same. A narrow browser window does as the phone | The wide page has the room, and the phone does not |
| Nothing for a waiting invitation or join request of a new account | One line above the start options | A gap in the sample |

## Assumptions

- The size to serve is that of the constitution: 50 people at once. The trial has one teacher and five students.
- "Review it before the next session" asks for effort the app cannot see: recording practice at home stays out (OQ-020).
- How a weak grade is worded is a design choice. The trial's teacher and students should be asked about it.
