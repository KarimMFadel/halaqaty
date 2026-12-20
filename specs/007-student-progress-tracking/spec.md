# Feature Specification: F-007 Enhanced Student Progress Tracking

**Feature Branch**: `007-student-progress-tracking`

**Created**: 2026-09-26

**Status**: Draft

**Input**: Approved F-007 entry in `FEATURES.md`, frozen progress decisions, and the existing F-003 recitation history.

## Clarifications

### Session 2026-12-16

- Q: Should late arrival count as attendance? → A: Count both Present and Late as attended, while keeping Late visible as a separate label; use the effective F-006 classification, including corrections.

### Session 2026-12-19

- Q: Which sessions belong in the attendance-rate denominator? → A: Eligible ended F-006 sessions, planned or ad hoc, with an effective Present, Late, or Absent classification; exclude Excused, cancelled, never-started, and ineligible sessions.
- Q: How should students submit excuses and authorized staff decide them? → A: Use a dedicated private in-app request before or after the session; either the current circle teacher or a supervisor can approve or reject it. Notify both roles without sensitive details and notify the student of the decision. An approved absence becomes Excused, while actual Present or Late takes precedence; pending and rejected requests leave attendance unchanged.
- Q: How is the attended-without-recitation attention flag calculated? → A: Per circle, each effective Present or Late without a completed recitation advances the count once; unexcused Absent or a completed recitation resets it, Excused pauses it, and cancelled sessions are ignored. At seven or more, show an explained supportive teacher flag without penalty and recompute after corrections.
- Q: Can a teacher assess Surah memorization below full recorded coverage? → A: A current teacher may explicitly approve memorization even below 100% recorded coverage, mark needs revision, defer, or reassess; record the teacher identity and assessment date. No grade or coverage threshold automatically grants, blocks, or removes mastery; at 100% recorded coverage the application suggests, but never requires, an assessment.
- Q: Which status applies when teachers' assessments of the same Surah conflict? → A: The latest assessment sets the overall status; each circle-filtered view shows that circle's own latest assessment, and all assessments remain in history with teacher and date.
- Q: Can a student's own grades be hidden from their progress? → A: No. Students always see their own grades and teacher notes, including past sessions; the F-003 `managers_only` visibility option is removed (ADR-018 amendment).
- Q: How is attendance counted when a student recited but is Excused or Absent, and who decides? → A: A session counts as attended when the student is Present or Late, or is Excused after a completed recitation (the Excused label stays visible). Excused without a completed recitation is excluded from the attendance percentage. A teacher or supervisor's explicit decision is final: an Absent decision is not attendance even if the student recited. A completed recitation is always kept and always resets the support-flag count, whatever the attendance status. Practice percentage counts only attended sessions and is unavailable when there are none. Attendance is secondary information: no penalty, no ranking, and no split between recitation and full-session attendance. This amends the Excused rules above where a recitation was completed. Current circle supervisors may correct attendance like teachers, with the actor, time, reason, and previous/new status recorded.
- Q: Does a student keep their attendance history after leaving a circle? → A: Yes. After leaving a circle, a student keeps read-only access to their own attendance from their membership period through My Progress. Other students' records and anything after they left stay hidden, and teachers of other circles still cannot see that attendance.
- Q: Where are the F-006 and F-008 changes needed by F-007 delivered? → A: In the F-007 cycle, without reopening those features; see Cross-Feature Changes.
- Q: Do excuse requests have a deadline, can decisions change, and what happens after a direct correction? → A: Excuse requests have no fixed deadline; reviewers see when a request was sent. Any current teacher or supervisor of the circle may change an earlier decision, with the reviewer and time recorded and the student notified. Between an excuse decision and a direct attendance correction, the latest human decision applies, except that approving an excuse never replaces Present or Late.
- Q: How are repeated recitations, old grade corrections, `test` recitations, weeks, and Quran divisions handled? → A: Each recitation keeps its own grade and original date. The latest recitation represents current performance, earlier ones stay in history, and correcting an old grade does not make that recitation the latest. Completed `test` recitations count in recited-Ayah totals and unique coverage but do not change Surah status. Weeks start on Saturday for everyone, with days and weeks following the student's timezone. Rub', Hizb, and Juz divisions (Medina Mushaf), including well-known Juz names such as Juz Amma, are in scope alongside Ayah ranges.
- Q: What may current and former teachers and supervisors see? → A: In their own circle, a current teacher (including a substitute added as a teacher) sees everything, including what happened before they joined. A current supervisor sees the same recitations, grades, attendance, statistics, and memorization assessments, but cannot assess memorization. A former teacher or supervisor keeps read-only access to everything that happened in the circle until they left, except private excuse reasons. If either the grade or the note changed after they left, both are withheld and labelled as updated later. Other circles' recitations and the cross-circle map are visible only to the student and the student's current teachers. For people who left before F-007 is released, access ends at their last recorded activity in the circle (a session they created, a turn they resolved, or an audited correction); with no recorded activity, historical access is denied.
- Q: Are grade changes kept? → A: Yes. Every change to a recitation's grade or note is stored with the previous and new values, who changed it, and when. Only the latest value is shown and counted; the recitation keeps its original date. This replaces the earlier rule that grade versions are not stored.
- Q: Is the microphone on when someone enters a live session? → A: No. Everyone enters with the microphone off and opens it themselves, at any time and regardless of the queue. Only the participant can ever open their own microphone. Teachers and supervisors can mute students and each other, but can never unmute anyone, for any reason, because that is a privacy matter; a muted participant may reopen their own microphone. A personal "microphone on or off when joining" setting is deferred. Delivered in the F-007 cycle (XF-005).
- Q: Does a later good recitation clear "needs revision"? → A: No. A teacher's "needs revision" stays until a current teacher assesses again; the application suggests a new assessment after a later recitation that completes coverage.
- Q: Can a student change an excuse? → A: Yes. The reason can be edited until a decision is made. After a rejection, the student can send a new explanation, which returns the request to review.
- Q: What happens to attendance when an approved excuse is later rejected? → A: It returns to the status recorded before Excused: Present or Late when the student attended, otherwise Absent.
- Q: Do former teachers and supervisors see why attendance was corrected? → A: No. Correction reasons may contain private excuses, so they are withheld like excuse reasons.
- Q: How does a teacher invite someone to speak without opening their microphone? → A: A current teacher or supervisor can ask a participant to speak. That person sees a clear, professional prompt in Arabic or English, and only they decide whether to open their microphone. It does not change the recitation queue.
- Q: Should the application clean up recitation audio? → A: No. The voice reaches the teacher as the microphone captures it, so tajweed can be judged: the application adds no noise suppression, gain control, or echo cancellation, and offers no setting for it. Processing done by a person's own headset or phone is outside the application and is that person's responsibility.
- Q: Can anyone decide their own excuse or correct their own attendance? → A: No, whatever their role.

### Session 2026-12-20

- Q: Must a round stay inside one Surah? → A: No. A teacher may choose a Surah, Juz, Hizb, Rub', or any start and end Ayah, including in different Surahs. Delivered in the F-007 cycle (XF-007).
- Q: How is a turn across several Surahs graded? → A: One grade for the student's performance in that turn, not one per Surah. Progress covers only what was recited when the student stops early.
- Q: Does a weak grade mark a Surah as needing revision? → A: No. The grade stays on its recitation and Ayahs; only a current teacher's assessment marks the Surah.
- Q: Can a wrongly recorded range be corrected later? → A: Not in this feature; deferred.
- Still open: whether a weak grade on a range across Surahs counts for each of them in the circle's Surah insights. Grading by Juz, Hizb, or selected Surahs is approved but designed separately in ADR-034.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Review My Learning History (Priority: P1)

As a student, I can review my attendance and completed recitations across circles so that I understand when I attended and when I practiced.

**Why this priority**: Attendance and practice are different commitments; students need a truthful history before summaries can be trusted.

**Independent Test**: A student with attended-only, completed-recitation, skipped, and missed sessions sees the correct labels and details without seeing another student's records.

**Acceptance Scenarios**:

1. **Given** a completed session where I attended but had no completed turn, **When** I open my history, **Then** it is labeled attended only, not practiced.
2. **Given** a session with at least one completed turn, **When** I open its history, **Then** I see the recited Surah, Ayah range, type, grade when available, and each pass as a separate record.
3. **Given** a skipped or opted-out turn without a completed turn, **When** I view that session, **Then** it does not count as practice.
4. **Given** that I belong to multiple circles, **When** I filter by a circle or view all circles, **Then** the history and counts reflect that selection.
5. **Given** an effective F-006 classification of Late, including after a correction, **When** I view the session history, **Then** it counts as attended and remains visibly labeled Late.
6. **Given** completed passes across overlapping learning streams in the same day, month, or year, including revision, new memorization, or another Quran part in one or different circles, **When** I review history, **Then** every pass remains separate without requiring a single active goal or replacing earlier history.
7. **Given** I have left a circle, **When** I review my progress, **Then** my historical passes, Quran Map, and own attendance from my membership period remain available read-only.

---

### User Story 2 - See Quran Progress (Priority: P1)

As a student, I can see a Quran-wide view of my completed recitations and review needs so that I know which Surahs and Ayah ranges to practice next.

**Why this priority**: The Quran Map turns session records into an actionable learning view.

**Independent Test**: A student with overlapping Ayah ranges, repeated passes, and records in two circles sees a complete 114-Surah map and an accurate Surah detail.

**Acceptance Scenarios**:

1. **Given** completed recitations, **When** I open the Quran Map, **Then** all 114 Surahs are present, with coverage and status derived from the approved rules; untouched Surahs are shown as not started.
2. **Given** a long Surah with only some Ayahs recited, **When** I open its detail, **Then** covered and uncovered ranges are distinguishable without relying only on color.
3. **Given** a memorized Surah with no revision for 30 days, **When** I view it, **Then** it retains its memorized status and shows a stale-review explanation.
4. **Given** recitations in several circles, **When** I switch between all-circle and one-circle views, **Then** the global status follows the approved status rules across all circles while the selected circle shows only its own records.
5. **Given** 35% recorded coverage and learning completed offline, **When** my current teacher explicitly approves memorization, **Then** the approval identifies the teacher and assessment date while actual recorded coverage remains 35% and prior passes remain available.
6. **Given** recorded coverage reaches 100% without a teacher assessment, **When** my current teacher views the Surah, **Then** the application suggests approving memorization, marking needs revision, or deferring, and the Surah is not shown as memorized until a teacher approves it.
7. **Given** a teacher-approved Surah, **When** I later complete a revision or receive a lower grade, **Then** it stays memorized until a current teacher reassesses it, and the new pass appears in history.
8. **Given** a teacher in one circle approves a Surah on 1 March and a teacher in another circle marks it needs revision on 10 March, **When** I view my progress, **Then** the overall map shows needs revision, each circle's view shows its own teacher's assessment, and both remain in history.

---

### User Story 3 - Review My Progress Summary (Priority: P2)

As a student, I can see attendance, practice, and recitation trends over time so that I can assess consistency without conflating attendance with practice.

**Why this priority**: A summary makes the detailed record useful for planning without inventing a new data source.

**Independent Test**: A student sees weekly and monthly recited-Ayah counts plus attendance and practice percentages for all circles and a selected circle, with the underlying session counts visible.

**Acceptance Scenarios**:

1. **Given** sessions in a selected period, **When** I open statistics, **Then** I see separate attendance and practice percentages with their numerator and denominator.
2. **Given** no sessions eligible for the attendance denominator in a period, **When** I open statistics, **Then** the attendance rate is shown as unavailable rather than a misleading zero or full score.
3. **Given** eligible ended sessions classified Present, Late, Absent, and Excused without a completed recitation, **When** I open attendance statistics, **Then** the attendance rate is 2/3 and the Excused classification remains visible.
4. **Given** I completed a recitation and left with permission, **When** my attendance is set to Excused, **Then** the session counts as attended and practiced, stays labeled Excused, and my recitation is unchanged.
5. **Given** I completed a recitation, **When** a teacher or supervisor sets my attendance to Absent, **Then** the session counts as Absent and is left out of the practice rate, while my recitation still appears in history, coverage, and Ayah counts.

---

### User Story 4 - Find Students Needing Attention (Priority: P2)

As a teacher, I can review progress for students I teach and see those who repeatedly attend without reciting so that I can offer support.

**Why this priority**: Teachers need actionable insight from the same trusted history students see.

**Independent Test**: A teacher with two circles sees per-student attendance, practice, and recency; a seven-session attended-without-practice run is flagged, and an unrelated teacher cannot access the student.

**Acceptance Scenarios**:

1. **Given** a student in my circle, **When** I open the circle summary, **Then** I see separate attendance and practice rates, last practice date, and an explained attention flag when the approved threshold is met.
2. **Given** I teach a student in at least one circle, **When** I open that student's detail, **Then** I may see the approved cross-circle history and Quran Map.
3. **Given** I have neither a current role nor an established former teaching or supervising role with the student, **When** I request their progress, **Then** access is denied without exposing their records.
4. **Given** recent grades for my circle, **When** I view Surah insights, **Then** Surahs with weak-grade frequency are ranked over the last 30 days with supporting student counts.
5. **Given** I currently teach a student who also has progress in another active or former circle, **When** I view their approved cross-circle progress, **Then** I may see that circle’s recitations and the Quran Map, but not its attendance or private excuses through progress.
6. **Given** a count of six in a circle, **When** an unexcused Absent session is followed by attendance without a completed recitation, **Then** the count is one; if the intervening session is Excused without a completed recitation instead, the count is seven and the supportive flag appears.
7. **Given** I formerly taught or supervised in a circle, **When** I open a student's progress there, **Then** I can read that circle's recitations, grades, attendance, and assessments up to when I left, while later records, other circles, and private excuse reasons are denied, including through old links; if my departure cannot be established from recorded evidence, access is denied.
   - **Given** I graded a recitation Good in March and left in April, **When** it is corrected to Repeat in May and I open it, **Then** I see the recitation, Ayah range, and date, with the note and both grade values hidden and a label that it was updated after my teaching period.
8. **Given** I currently supervise a circle, **When** I open a student's progress there, **Then** I see that circle's recitations, grades, attendance, statistics, and assessments, while other circles, the cross-circle map, and recording an assessment are denied.
9. **Given** I join a circle today as a substitute teacher, **When** I open a student's progress, **Then** I see what a current teacher sees, including records from before I joined.
10. **Given** a teacher raises a grade from good to excellent, **When** progress is displayed, **Then** only excellent is shown and counted under the original recitation date, and the change is stored with both values, the teacher, and the time.

### Edge Cases

- Repeated and overlapping Ayah ranges must not inflate unique coverage beyond the Surah's Ayah count; all passes remain in history.
- A completed ungraded turn contributes practice and coverage but does not invent a grade.
- A `test` recitation remains in history and counts in recited-Ayah totals and unique coverage but does not determine Quran Map status.
- A January grade corrected in April does not outrank a March recitation of the same range.
- A Juz, Hizb, or Rub' that spans several Surahs reports coverage across all of its Surahs.
- A turn across several Surahs is one recitation with one grade, and adds coverage to each Surah it includes.
- A student who stops before the end of the round gets coverage only for the range recorded by the teacher (to be confirmed by Karim).
- A grade correction updates the derived current status without creating a second pass, and never changes a teacher-approved memorized status.
- Former teacher and supervisor access ends at the recorded or provable time they left; old links MUST NOT grant access beyond it. Someone who rejoins has current access.
- Arabic RTL and English LTR layouts remain usable, and status is never conveyed by color alone.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST preserve a separate progress record for each completed session recitation and MUST NOT create one for skipped or opted-out turns.
- **FR-002**: The system MUST distinguish attended sessions from practiced sessions; a practiced session has at least one completed turn.
- **FR-003**: The system MUST provide each student with a paginated cross-circle session and recitation history, with an optional circle filter and full pass details, always including the student's own grades and teacher notes.
- **FR-004**: The system MUST provide each student with a 114-Surah Quran Map, global and circle-filtered views, status categories defined by the F-007 Quran Map status table in `docs/management/product/FEATURES.md`, and unique Ayah-range coverage. A current teacher may explicitly approve memorization, mark needs revision, defer, or reassess, with teacher identity and assessment date recorded; recorded coverage remains separate. At 100% recorded coverage, the system MUST suggest an assessment to the current teacher without requiring it.
- **FR-005**: The system MUST derive current cross-circle Surah status from the most recent applicable update as specified by F-007 AC-007 in `docs/management/product/FEATURES.md`, exclude `test` recitations from map-status derivation, and preserve all historical passes. Recency MUST follow the recitation's original completion time, not the time of a later grade correction. No grade or recorded-coverage threshold automatically grants, blocks, or removes mastery; memorized status, and a teacher's needs-revision decision, change only through a newer explicit teacher assessment. When assessments conflict, the latest MUST set the overall status, each circle-filtered view MUST use that circle's own latest assessment, and all assessments MUST remain in history.
- **FR-006**: The system MUST show a stale-review badge after 30 days without revision on a memorized Surah without removing its memorized status.
- **FR-007**: The system MUST show separate attendance and practice rates and weekly/monthly recited-Ayah counts, with the underlying counts and selected circle or period visible. Attendance counts MUST use the effective F-006 classification, including corrections. The attendance numerator counts Present, Late, and Excused with a completed recitation; the denominator counts those plus Absent, across eligible ended F-006 sessions, whether planned or ad hoc. Excused without a completed recitation, cancelled, never-started, and ineligible sessions are excluded from the attendance denominator. Late and Excused remain separately visible; when the denominator is empty, the attendance rate is unavailable. For the teacher circle summary, practice rate is attended sessions with a completed recitation divided by attended sessions over the last 30 days, counting each session once, as specified by `docs/contracts/openapi.yaml` (`CircleProgressSummary`). Recited-Ayah volume and unique Ayah coverage MUST remain distinct; reciting Ayahs 1–10 twice gives a volume of 20 and coverage of 10. Weeks MUST start on Saturday, and day, week, and month boundaries MUST follow the student's stored timezone.
- **FR-008**: The system MUST let a teacher review per-student progress in circles they teach and approved cross-circle detail for a student they currently teach in at least one circle. Cross-circle sharing excludes attendance and private excuses from every other circle, whether active or former; own-circle permissions remain separate. In their own circle, a current teacher (including a substitute added as a teacher) sees everything, including what happened before they joined. A current supervisor sees the same recitations, grades, attendance, statistics, and memorization assessments, but cannot assess memorization. A former teacher or supervisor keeps read-only access to everything that happened in the circle until they left, except private excuse and attendance-correction reasons. If either the grade or the note changed after they left, both are withheld and labelled as updated later. Other circles' recitations and the cross-circle map are visible only to the student and the student's current teachers. For people who left before F-007 is released, access ends at their last recorded activity in the circle (a session they created, a turn they resolved, or an audited correction); with no recorded activity, historical access is denied.
- **FR-009**: For each circle, the system MUST advance the attention count once for each session effectively classified Present or Late without a completed recitation, reset it on a completed recitation regardless of attendance status or on an Absent classification, pause it for Excused without a completed recitation, and ignore cancelled sessions. At a count of seven or more, the system MUST show the circle's current teachers and supervisors a supportive flag with an understandable explanation and no penalty. The count and flag MUST be recomputed after corrections.
- **FR-010**: The system MUST show a teacher the Surahs with the highest weak-grade frequency in the last 30 days for an authorized circle, with the count of `needs_review` plus `repeat` grades and the number of distinct affected students per Surah, as specified by `docs/contracts/openapi.yaml` (`SurahInsights`).
- **FR-011**: The system MUST deny a student access to another student's progress and deny teacher and supervisor access beyond their circle relationship and its authorized scope, including through old links.
- **FR-012**: The system MUST present progress in Arabic-first, RTL-aware screens with usable LTR layout, text and icon status cues, and accessible labels.
- **FR-013**: The system MUST show progress and coverage by Medina Mushaf Rub', Hizb, and Juz alongside Surah and Ayah ranges, with Juz numbers and well-known Arabic names, and MUST let a teacher use these divisions when choosing a recitation range. A whole division is one choice, also when it spans Surahs.
- **FR-014**: The system MUST store every grade or note change with the previous and new values, actor, and time, while showing and counting only the latest value.

### Cross-Feature Changes Delivered by F-007

These approved changes touch earlier features but are planned, tasked, implemented, and verified in this feature's cycle. F-006 and F-008 are not reopened.

- **XF-001 (F-006 attendance correction)**: Current circle supervisors MUST be able to correct attendance with the same audit, archive, and validation rules as teachers (ADR-025 amendment). Nobody may correct their own attendance. Attendance lists MUST show each student's name, also after the session has ended.
- **XF-002 (F-006 excuse requests)**: A student MUST be able to submit a dedicated private in-app excuse request, before or after a session, with a short reason visible only to the student and the circle's current teachers and supervisors. One current teacher or supervisor decision is sufficient. Pending or rejected requests leave attendance unchanged; an approved absence becomes Excused, but actual Present or Late takes precedence. Excuse requests have no fixed deadline; reviewers see when a request was sent. Any current teacher or supervisor of the circle may change an earlier decision, with the reviewer and time recorded and the student notified. Between an excuse decision and a direct attendance correction, the latest human decision applies, except that approving an excuse never replaces Present or Late. The student MUST be able to edit the reason until a decision is made and to send a new explanation after a rejection. Rejecting an approved excuse MUST return attendance to the status recorded before Excused, so actual attendance is never lost. Nobody may decide their own request.
- **XF-003 (F-008 excuse notifications)**: The system MUST notify the circle's current teachers and supervisors of a request without sensitive details, and notify the student of the decision and of any later change to it.
- **XF-004 (F-006 attendance history)**: A former member's own attendance MUST be readable only through F-007 progress history; the F-006 session attendance access rules for former members are unchanged.
- **XF-005 (F-005 microphone control)**: Every participant MUST enter a live session with the microphone off, including after leaving and rejoining. Each participant MUST have a visible control to turn their own microphone on and off at any time, independent of the queue. Current teachers and supervisors MUST be able to mute any participant, including each other, and to mute everyone; muting never removes the participant's permission to reopen their microphone. The control MUST show the real state, including when a manager changes it, and MUST explain a denied device permission. No one may unmute another person, whatever their role and even if that microphone was open earlier; the existing unmute capability MUST be removed from the API, backend, and app. Recitation audio MUST follow constitution section V: no noise suppression, automatic gain control, or echo cancellation where possible, with no setting to enable them. Processing inside a person's headset or phone is out of scope. Microphone permission MUST follow the iOS and Android platform rules, and be requested only when the participant first opens the microphone. An automatic reconnect keeps the microphone as it was. Leaving the session screen by any route MUST stop the microphone, and it MUST never be open in the application without its control visible. A personal join setting is out of scope.
- **XF-006 (F-005 request to speak)**: Current teachers and supervisors MUST be able to ask any other participant in a live session to speak. Only that participant receives the request. It MUST name the asker's role, offer to open their microphone or dismiss, and disappear on its own. It MUST NOT open a microphone, change the queue, or count as a turn. Repeated requests to the same person MUST be limited. It MUST work in Arabic RTL and English LTR, be announced to screen readers, and not depend on color or flashing.
- **XF-007 (F-003 recitation range)**: A round MUST accept one continuous range from any start Ayah to any later end Ayah, in the same Surah or across Surahs. The teacher MUST be able to choose a Surah, Juz, Hizb, or Rub', or enter both ends by hand. A completed turn MUST remain one recitation with at most one grade, whatever the number of Surahs. When completing a turn, the teacher MUST be able to change the recited start and end, prefilled from the round. Queue screens, history, and details MUST name both ends of a range across Surahs. Manual entry MUST allow an end Surah, also when divisions fail to load.

The F-003 removal of `managers_only` grade visibility is delivered separately and MUST be merged before F-007 release.

### Key Entities *(include if feature involves data)*

- **Completed recitation**: A durable session-based pass, with student, circle, session, start and end Surah and Ayah, recitation type, optional latest grade and note, and the time of its last correction.
- **Grade change**: One stored change to a recitation's grade or note, with previous and new values, actor, and time.
- **Staff period**: When a person served as teacher or supervisor in a circle; its end bounds former-staff access.
- **Excuse request**: A student's private request for one session or planned occurrence, with its reason and decision history.
- **Attendance classification**: F-006's policy outcome for one student and session, distinct from presence facts and completed recitations.
- **Surah progress**: A derived view of unique Ayah coverage, current status, and stale-review indicator for one Surah and selected circle scope.
- **Memorization assessment**: A current teacher's explicit decision on a student's Surah, with outcome, teacher identity, and assessment date; separate from recitation grades and recorded coverage.
- **Progress summary**: Period and scope-specific attendance, practice, and recitation counts used to explain displayed rates.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: In acceptance cases, 100% of skipped and opted-out-only sessions are excluded from practiced counts, while every completed turn appears once in history.
- **SC-002**: In acceptance cases, unique Ayah coverage never exceeds 100% and repeated passes remain individually reviewable.
- **SC-003**: A student can find a recent recitation and its grade, when present, in no more than three actions from My Progress.
- **SC-004**: In authorization tests, 100% of unrelated-student and unrelated-teacher access attempts expose no progress records, and 100% of out-of-scope former-teacher and former-supervisor attempts expose no unauthorized records.
- **SC-005**: In acceptance cases, the seven-session attention flag and 30-day stale badge appear only at their approved thresholds.

## Assumptions

- Students retain historical passes, the Quran Map, and their own attendance after leaving a circle; current teachers with an active teaching relationship may see recitations from other active or former circles and the map, but not attendance or private excuses from any other circle through progress; own-circle permissions remain separate.
- Circle membership history does not exist before F-007; planning must add it through an ADR and derive earlier departures only from recorded activity.
- F-003 already writes one progress record per completed queue entry, including Surah ID, Ayah range, nullable five-value grade, and correction updates. This feature consumes and verifies that foundation; XF-007 extends its range across Surahs.
- F-006 owns attendance classification and overrides; its effective classification, including corrections, is used for attendance counts and the attention flag.
- F-007 delivers student progress content and teacher progress summaries. F-010 owns any remaining dashboard shell and navigation; F-008 owns grade notifications.
- Student self-logging outside sessions, PDF reports, and parent access are outside this feature.
