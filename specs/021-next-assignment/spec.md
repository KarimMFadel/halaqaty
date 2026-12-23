# Feature Specification: Next Assignment

**Feature Branch**: `021-next-assignment`
**Created**: 2026-12-23
**Status**: Draft. The feature and the points under "Settled with Karim" are approved; this specification is not. Q1 to Q8 are open.
**Input**: After a student recites, the teacher sets what that student prepares for next time (واجب المرة القادمة). [FEATURES.md, F-021](../../docs/management/product/FEATURES.md#f-021-next-assignment)

## Scope

For each student in a circle, the application keeps what to prepare next, in up to
three parts. The teacher sets it, the student sees it, and it comes up ready on the
student's turn (Q6). The size to serve is one teacher and five students.

| Part | Arabic | Matching round type today |
|---|---|---|
| New memorisation | حفظ جديد | `new_memorization` |
| Near revision | مراجعة قريبة | `revision` |
| Far revision | مراجعة بعيدة | `old_revision` |

A `test` round matches no part. "Staff" below means a current teacher or supervisor of
the circle. "The rest" means the shortest continuous range that holds every Ayah of the
part not yet covered by a turn that counts (FR-006). "The next session" means the first session that starts after the part was set.

The [sample](next-assignment-sample.html) shows the screens. It is a sample, not
behaviour; this specification decides behaviour.

**Not included:** a memorisation plan or automatic next range (F-014), reciting several
kinds in one turn, a history of past assignments, notes or attachments on an assignment,
assigning to the whole circle at once, reminders, overdue marks, the follow-up message
(F-011), and showing the assignment to a parent.

## Clarifications

### Settled with Karim, 2026-12-23

These come from FEATURES.md and the decision register. They are not reopened here.

- Q: What does it hold? → A: Three optional parts: new, near revision, far revision. Empty parts are not shown to the student.
- Q: Do rounds change? → A: No. One type each; each student's turn shows the matching part, ready and editable.
- Q: When does it close? → A: When it is recited or changed, also after an absence. After a partial recitation the application suggests the rest, and staff accept or change it.
- Q: Who sets it? → A: The teacher or a supervisor. Approving a Surah as memorised stays with the teacher.

### Open questions, not approved

Nobody has answered these. Requirements marked (Qn) are written on the recommendation so
that planning could finish. They are proposals, not decisions. Building starts only after
all eight are answered (task T001).

| # | Question | Recommendation | If the answer is different |
|---|---|---|---|
| Q1 | Does an assignment have a date? | **No.** It is for the next session in which the student recites, whenever that is. A date brings late marks and reminders, and an absent student's assignment stays open anyway | Add a date to storage, contract, and screens. Stored assignments stay valid |
| Q2 | Does it reach the student with the existing grade notification? | **Yes, with no new notification.** The student opens the grade and finds the assignment under it. If the turn has no grade, or the assignment is set later, no notification is sent and the student sees it in My progress | Leave out story 5, or plan a new notification |
| Q3 | When does the teacher set it during a session? | **Right after "Save grade", as its own short step, with "Not now".** `JOURNEY.md` T-13 lists it inside the grading form. That form is already long on a small phone, and a separate step cannot block the grade | Story 4 moves into the grading form |
| Q4 | Does a turn graded "Repeat" count as recited? | **No: the part stays open.** The only sign of what "Repeat" means is a comment in `queue_types.go` ("requires the same range again next turn"). Nothing enforces it, and the settled rule names no exception. If it counted, the teacher would set the same range again by hand | Drop the exception from FR-006 and task T021 |
| Q5 | The rounds say «مراجعة» and «مراجعة قديمة». Should they use the assignment's names? | **Yes: «مراجعة قريبة» and «مراجعة بعيدة» in both places,** so the teacher sees one name for one thing | Drop task T035 |
| Q6 | Does an assignment apply from the next session, or from the student's next turn? | **From the next session.** Otherwise a turn already under way, or a second round the same evening, uses up what was set for next time. The cost: one set after a session has started, even before the student's first turn, is not used in that session. FEATURES.md says both "at the next session" and "on the student's next turn" | FR-006 and FR-008 count from the next turn; a turn under way needs its own rule |
| Q7 | In a round without grades, does finishing a turn ask to confirm the range? | **Yes, a short confirmation, only when the student has a matching part.** Without it, the application records Ayahs that nobody confirmed, and a partial recitation cannot be recorded. This changes an approved rule: F-020 says such a turn "completes with no grading step" | F-020 stands: the turn finishes at once and records the range shown by the student's name |
| Q8 | After a partial recitation, if staff pressed "Not now", what is ready on the next turn? | **The rest.** The student already recited the beginning. The part itself stays as it was set | The whole part is ready |

**A yes to Q7 also changes these approved texts.** They are not changed now:

- `specs/020-live-circle-room/spec.md`, story 3, scenario 3: add the exception for a student with a matching part.
- `docs/management/product/JOURNEY.md`, T-13 step 1: the same exception.
- `docs/management/arabic/JOURNEY_AR.md`, teacher step 5: it does not mention rounds without grades today; add one sentence with the rule and the exception.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Set and see the assignment (Priority: P1)

Staff open a student's progress page and set what the student prepares. The student sees
it in My progress.

**Why this priority**: It already replaces the notebook or the WhatsApp message, and it
needs nothing from the live room.

**Independent Test**: A supervisor sets two parts for a student; the student opens My
progress and sees exactly those two, under the circle's name.

**Acceptance Scenarios**:

1. **Given** a current student with no assignment, **When** a teacher or supervisor sets new memorisation only, **Then** the student sees that part and nothing about the other two.
2. **Given** an open near revision, **When** staff change it, **Then** the new range replaces it and the other parts stay as they were.
3. **Given** an open part, **When** staff clear it, **Then** the student no longer sees it.
4. **Given** a student in two circles, **When** each circle has set an assignment, **Then** the student sees both, each under its circle, and a circle filter shows one.
5. **Given** another student, a former member of staff, or staff of another circle, **When** they ask for the assignment, **Then** they are refused.

---

### User Story 2 - It stays open until it is recited (Priority: P1)

The assignment stays until the student recites it. If only part was recited, staff get
the rest as a suggestion.

**Why this priority**: Without it the teacher must clean up after every turn.

**Independent Test**: Assign Al-Mulk 1–15, complete a new-memorisation turn for 1–10
in a session that started later, and check that the part is still open with 11–15 suggested.
Then recite 11–15 and check that it is gone.

**Acceptance Scenarios**:

1. **Given** Al-Mulk 1–15 assigned as new, **When** a new-memorisation turn records 1–15 or more, **Then** the part is no longer shown to anyone.
2. **Given** the same part, **When** the turn records 1–10, **Then** the student still sees 1–15 and staff see 11–15 as a suggestion.
3. **Given** that suggestion, **When** staff accept it, **Then** the part becomes 11–15.
4. **Given** that suggestion is ignored, **When** a later turn records 11–15, **Then** the part is done.
5. **Given** the student is absent, skipped, or allowed not to recite, **When** the session ends, **Then** the assignment is unchanged.
6. **Given** a turn of another type, or in another circle, **When** it covers the same Ayahs, **Then** the part is unchanged.
7. **Given** a part is set while the student is reciting, **When** that turn is completed and covers it, **Then** the part is still open. (Q6)
8. **Given** a part was set during a session, **When** a second round of that type is recited in the same session, **Then** the part is still open. (Q6)
9. **Given** a turn graded "Repeat", **When** it covers the part, **Then** the part is still open. (Q4)

---

### User Story 3 - Ready on the student's next turn (Priority: P1)

In a round, the matching part is already filled in as what this student recites. The
teacher can change it.

**Why this priority**: It is why the assignment is in the application at all.

**Independent Test**: Start a new-memorisation round for Al-Mulk 1–30 with a student
whose assignment, set before the session, is 1–15. Finish the turn without changing anything and check that 1–15
was recorded.

**Acceptance Scenarios**:

1. **Given** a matching part, **When** the student is chosen or reciting, **Then** staff see it by the student's name, and the student sees it on their own card.
2. **Given** a matching part, **When** grading opens, **Then** the recited range starts from the part, not from the round, and can be changed.
3. **Given** no matching part, or a test round, **When** the turn runs, **Then** everything is as today.
4. **Given** a round without grades and a matching part, **When** the teacher finishes the turn, **Then** the recited range is shown to confirm or change, with no grade and no note. Without a matching part it completes at once, as today. (Q7)
5. **Given** the assignments cannot be loaded, **When** the turn runs, **Then** the round's range is used, staff are told, and nothing is blocked.
6. **Given** the part was set after this session started, **When** the student's turn comes, also their first turn, **Then** the round's range is used, as today. (Q6)
7. **Given** part of the assignment was recited and staff did not accept the rest, **When** the student's next turn comes, **Then** the rest is filled in and the part itself is unchanged. (Q8)

---

### User Story 4 - Set it right after the turn (Priority: P2)

After the grade is saved, the same place asks for the student's next assignment, with
"Not now" beside it. (Q3)

**Why this priority**: It is the natural moment, but story 1 already allows setting it later.

**Independent Test**: Save a grade for a partial recitation, accept the suggested rest
with one tap, and see it in the student's My progress.

**Acceptance Scenarios**:

1. **Given** a saved grade, **When** the step opens, **Then** it shows the three parts with what is open now, and the rest of the part just recited is already filled in, so "Save assignment" accepts it with one tap.
2. **Given** the step, **When** the teacher presses "Not now", **Then** nothing changes and the next student can be called.
3. **Given** the step, **When** saving fails, **Then** the grade is still saved, the choices stay on screen, and the teacher can try again or press "Not now".
4. **Given** the step, **When** the teacher looks at it, **Then** it says that the assignment starts from the next session. (Q6)

---

### User Story 5 - The student finds it from the grade (Priority: P2)

The student opens the existing grade notification and finds the assignment under the
grade. (Q2)

**Why this priority**: The student should not have to go looking for it. It can be left out of
the first release if time is short: the student still has My progress. The grade notification
would then lead to no assignment, so tell Karim first, because he was told it does.

**Independent Test**: Grade a turn, set an assignment, open the notification as the
student, and see the assignment of that circle under the grade.

**Acceptance Scenarios**:

1. **Given** an open assignment in the circle of the recitation, **When** the student opens it from the notification, **Then** the current assignment of that circle shows under the grade.
2. **Given** no open assignment, **When** the student opens it, **Then** the screen is as today.

### Edge Cases

- **Only the middle was recited:** the rest is one continuous range (ADR-033), so the whole part is suggested again.
- **Set while the student is reciting, or before a second round the same evening:** it is for the next session. It is not filled in, and nothing recited in this session counts towards it. (Q6)
- **Set after the session started, before the student's first turn:** the same. The screens say that an assignment starts from the next session. If the student recites it anyway, staff clear it or set the next one. (Q6)
- **A session ended by mistake and started again:** the new one is the next session.
- **A second round of the same type, with a part set before the session:** if the first round covered some of it, the rest is filled in. If it covered all, the round's range is used.
- **Two members of staff at once:** each part is saved by itself and the last save wins. Changing one part never undoes a change to another.
- **The same range set again:** it opens again from the next session, and earlier recitations no longer count towards it.
- **Another part saved while a rest is only suggested:** the part with the rest is not touched.
- **The grade is corrected later:** the recited range does not change (ADR-033), so the assignment does not either. The exception is a grade changed to or from "Repeat", which decides whether the turn counts. (Q4)
- **Leaving or being removed:** the assignment is deleted with the membership. Joining again starts empty.
- **A student becomes staff in the same circle:** their assignment is hidden while they are not a student.
- **An archived circle:** its assignments are hidden and cannot change. They return if the circle is reopened.
- **A deactivated account, or one waiting for deletion:** staff do not see the student or the assignment. It returns with the account, and erasure deletes it.
- **Loading or saving fails:** the screen says so and offers to try again. The last loaded assignment is never shown as current after a failed save.

## Requirements *(mandatory)*

### Functional Requirements

**Setting**

- **FR-001**: Staff MUST be able to set, change, and clear each of the three parts for a current student of an active circle, during a session or at any other time.
- **FR-002**: Each part MUST be one continuous Quran range under the rules of ADR-033, checked by the server. A circle, student, and part has at most one range.
- **FR-003**: Saving MUST change only the parts that staff chose, cleared, or accepted. A part counts as chosen when staff confirm a range for it, also when that range equals the stored one. Opening a part and closing it without confirming changes nothing. Two people saving the same part: the last save wins.
- **FR-004**: Every part MUST be optional, and an assignment MUST never block or undo a completed turn or a grade.
- **FR-005**: After a turn is completed, the room MUST offer the next-assignment step for that student, with "Not now". (Q3) Wherever staff set an assignment, the screen MUST say that it starts from the next session. (Q6)

**Closing**

- **FR-006**: A part MUST stay open until completed turns cover it together, or until staff change or clear it. A turn counts when it is of the matching type, in the same circle, in a session that started after the part was set (Q6), and not graded "Repeat" (Q4).
- **FR-007**: When such turns cover some of a part, staff MUST be offered the rest. The part itself MUST NOT change until staff accept or change it. On the student's page, staff accept it by tapping it on its own row. In the step after a turn, the rest of the part just recited is filled in and saving accepts it.

**On the turn**

- **FR-008**: While a student is chosen or reciting, what is left of their matching open part MUST be shown to staff and to that student, and to nobody else. A part set after the session started MUST NOT be shown or filled in on a turn. (Q6, Q8)
- **FR-009**: The recited range MUST start from what is left of the matching part (Q8), stay editable, and be recorded as shown, also in a round without grades, where staff confirm it first (Q7). Without a matching part, or when it cannot be loaded, the turn MUST behave as today.

**Seeing**

- **FR-010**: A student MUST see their open parts for each circle in My progress, under the circle's name. Empty parts, and circles with none, MUST NOT be shown.
- **FR-011**: The student MUST find the circle's current assignment under the grade opened from the existing grade notification. No new notification is added. (Q2)
- **FR-012**: Only the student and the current staff of that circle MAY see an assignment. Other students, former staff, and staff of other circles MUST be refused, also when they may read the student's other progress.

**Keeping out of progress, and deleting**

- **FR-013**: An assignment MUST NOT count in progress, coverage, statistics, attendance, or grades.
- **FR-014**: An assignment MUST be deleted when the student leaves or is removed from the circle, and when their account is erased, also for a person who left their name.
- **FR-015**: The follow-up message (F-011) MUST be able to read the current assignment later without a change to how it is stored.

**Screens**

- **FR-016**: Every new screen part MUST work in Arabic RTL and English, in light and dark, at 320 dp and 200% text, with touch targets of 48 dp and names for screen readers, and MUST define loading, empty, error, and saved states.

### Key Entities

- **Assignment part**: one range for one student, circle, and part, and when it was set. It belongs to the membership. It is not history.
- **The rest**: worked out from the part and the completed turns. It is not stored.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: After a saved grade for a partial recitation, one tap accepts the rest as the next assignment.
- **SC-002**: Finishing a turn without an assignment costs at most one more tap than today.
- **SC-003**: In every round, all students with a matching open part set before the session have it filled in on their turn when the assignments loaded.
- **SC-004**: Progress, coverage, statistics, and grades are identical before and after assignments are set or cleared.
- **SC-005**: Every request from someone outside FR-012 is refused.
- **SC-006**: After a student leaves, or their account is erased, no assignment of theirs remains.
- **SC-007**: In the closed trial, the teacher sets the next assignment for the five students in the application and keeps no second list for it.

## Assumptions

- Ranges are chosen with the picker the application already has.
- In a round without grades nobody sees a grade notification today, and that does not change.
- My progress is where the student looks, as `JOURNEY.md` S-02 already says. Home and the circle page do not show it in this version.
- Who set a part is not shown and not stored; nobody asked for it.
- The teacher's screens in the live room wait for the approved room look (F-020, tasks T051 to T057) to merge.
