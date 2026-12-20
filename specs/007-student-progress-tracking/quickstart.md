# Quickstart: Verify F-007

**Status (2026-12-20):** Partly implemented; `tasks.md` is the source for what is done.

- Microphone and request to speak: implemented. The gates (T014) and device checks (T015) are still open.
- Backend for history, the Quran Map, statistics, the staff view, and assessments: implemented, with automated tests. The performance results are under T045.
- Student progress screens (attendance, Quran Map, recitations, and details), with entries from Home, Profile, and grade notices: implemented, with automated tests. Device checks have not been run.
- Statistics tab, Circle progress, Student progress for staff, assessments, and Former circles in the app: implemented, with automated tests. Device checks have not been run.
- Excuses and attendance correction by supervisors: implemented in the backend and the app, with automated tests. Device checks have not been run.
- Quran divisions in the app (map switch and round picker): implemented against a fake server, with automated tests. Not yet checked against the real backend or on a device.
- Recitation ranges across Surahs in the app (round form, picker, completion forms, queue, and history): implemented against a fake server, with automated tests. Not yet checked against the real backend or on a device.

The checks below have not been run end to end (T065).

## Setup

1. Merge the F-003 grade-visibility branch, then start infrastructure with `make dev`.
2. Export `DATABASE_URL` for a disposable database and run `make migrate-up`.
3. Seed two circles, a student in both, a teacher in each, a supervisor, a removed teacher, and an unrelated teacher.

## Scenarios

| # | Check | Expected |
|---|---|---|
| 1 | Session with attendance but no completed turn | "Attended only"; not practiced |
| 2 | Skipped or opted-out turn | Not practiced |
| 3 | Al-Baqarah 1–10 recited twice | 20 recited Ayahs, 10 covered, two recitations |
| 4 | Present, Late, Absent, and Excused without recitation | Attendance 2/3 |
| 5 | Excused after a recitation | Attended and practiced, labelled Excused |
| 6 | Absent after a recitation | Not attended; the recitation stays and resets the support count |
| 7 | Six sessions without recitation, then Excused, then Present | Count 7 and flag shown |
| 8 | Approval at 35% coverage | Memorized, coverage still 35%, teacher and date shown |
| 9 | Approval on 1 March, needs revision elsewhere on 10 March | Combined map shows needs recap; each circle shows its own |
| 10 | January grade corrected in April, newer recitation in March | March recitation still decides current performance |
| 11 | Grade changed from good to excellent | Only excellent shown; both values, actor, and time stored |
| 12 | Only a `test` recitation | Coverage counts; status is not started |
| 13 | Sessions starting Friday 23:30 and Saturday 00:30 in the student's timezone | Two different weeks; a session crossing midnight stays in the week it started |
| 14 | Approved excuse, then the student attends | Present |
| 15 | Approval, then a direct Absent correction | Absent |
| 16 | Approval changed to rejection | Absent again; the student is notified |
| 17 | Excuse for a future recurring occurrence | Applied when that session ends |
| 18 | Direct Present correction, then approval, then repeated finalization | Stays Present |
| 19 | Same occurrence requested by schedule date, then by session ID | One request only |
| 20 | Supervisor decides their own earlier excuse or attendance | `403` |
| 21 | Needs revision, then a full recitation | Still needs recap; a new assessment is suggested |
| 22 | Same grade resubmitted after a teacher left | Grade stays visible to that teacher |
| 23 | Opening a grade notification | Opens that recitation |
| 24 | Student, teacher, and supervisor each enter a live session, then leave and rejoin | Microphone off every time; nobody hears them |
| 25 | Student turns their microphone on while not reciting | Others hear them; the queue does not change |
| 26 | Supervisor mutes a speaking student, then the student reopens | The student's button shows off, then on |
| 27 | Teacher or supervisor tries to unmute anyone, in the app and through the old API route | No such action in the app; the route returns `404`; the microphone stays off |
| 28 | Device microphone permission denied, then permanently denied, on Android and iOS | Clear message, then Open settings; the student stays in the session and can listen |
| 29 | Recitation through the app on a real device | No noise suppression, gain control, or echo cancellation; at least 48 kbps |
| 30 | Network drops and returns with the microphone on | Stays on and the button shows it; Retry or rejoining starts off |
| 31 | One participant leaves during mute-all | Everyone else is muted |
| 32 | Approval, direct Absent, then approval again | Excused |
| 33 | Absent student: approval, direct Excused, then rejection | Absent |
| 34 | Old approval retried after a direct Absent correction | `409`; stays Absent |
| 35 | Student edits a pending reason while a reviewer has the old text open | The reviewer's decision gets `409` and shows the new text |
| 36 | Student explains again after a rejection | Pending again; reviewers notified; the earlier decision stays in history |
| 37 | Excuse submitted during a live session, then approved | Applied when the session ends, if the student was Absent |
| 38 | Series moved from Monday to Tuesday after a Monday excuse | Old request shown as no longer applicable; a new one is accepted |
| 39 | Teacher opens a circle they teach in the calendar | No excuse action; only students see it |
| 40 | Last revision 29 days ago, then 30; and approved 30 days ago with no recitation | Not stale, then stale; stale with "approved" wording |
| 41 | Six without recitation, Absent, then Present without recitation | Count 1, no flag |
| 42 | Exactly six without recitation; then a correction turns one into Absent | No flag; count recomputed |
| 43 | Memorized Surah, then a `repeat` grade | Stays memorized |
| 44 | 100% coverage without an assessment | Suggestion for the teacher; not shown as memorized |
| 45 | Weak grades 29 and 31 days ago, two from one student | Only recent ones ranked; that student counted once |
| 46 | Supervisor corrects a student's attendance in an ended session | Saved with actor, time, and reason; students shown by name |
| 47 | Correction from Present to Late | Still attended, labelled Late, and counted in the Late total |
| 48 | Only excused sessions in a period | Rate "not available"; Excused count shown |
| 49 | Excuse submitted | Every current teacher and supervisor notified; nothing sensitive in the text |
| 50 | Former student opens their own attendance | Visible in My Progress; the F-006 session route still denies it |
| 51 | More than one page of history, sessions starting at the same time, circle filter on | No duplicate or missing row |
| 52 | New memorization and revision on the same day | Two separate recitations |
| 53 | New student with no records | 114 Surahs, all not started; clear empty states |
| 54 | A Juz spanning several Surahs, partly recited | Right coverage in the app for the student and the teacher |
| 55 | Teacher chooses Juz Amma in the round form; then divisions fail to load | Both ends filled in one tap, An-Naba 1 to An-Nas 6; manual entry still works |
| 56 | Student who joined after a teacher left | That teacher sees neither the name nor the record |
| 57 | Grade notice opened from a push and from the in-app list | Both open the recitation; a missing one shows a clear message |
| 58 | Find a recent recitation and its grade from My Progress | At most three actions |
| 59 | Every screen in Arabic RTL and English LTR, with large text and a screen reader | Usable; status never by color alone |
| 60 | Statistics with `from_date` after `to_date`, and a span over 366 days | `400` |
| 61 | Excuse approved before the session; the student attends, leaves early, and is set to Excused; then the excuse is rejected | Present again, not Absent |
| 62 | Circle summary over 30 days | Attendance rate, practice rate, and last practice date match the sessions |
| 63 | Sessions just before and after midnight at a month's end, student's timezone | Two different months |
| 64 | Teacher mutes a supervisor, and a supervisor mutes a teacher | Both work; each reopens their own microphone |
| 65 | With the microphone on: press Back, let the session end, or open chat | Nobody hears the person afterwards; re-entering starts off |
| 66 | Teacher, then supervisor, asks a student to speak | Only that student sees the banner, with the right role; the microphone stays off until they tap |
| 67 | Student taps Turn on microphone, or Not now, or ignores it | Opens; closes; closes after 20 seconds. The queue never changes |
| 68 | Two managers ask the same student within 15 seconds | Second gets `429`; one banner |
| 69 | Student calls the route, or a manager targets themselves, someone absent, or an ended session | `403`, `422`, `404`, `409`; nothing is sent |
| 70 | Banner in Arabic and English, large text, reduced motion, screen reader, and with chat open | Readable and announced once; no motion when reduced |
| 71 | Juz Amma as one round, completed with one grade | One recitation in history and counts; every Surah in it gains full coverage |
| 72 | Same round, recited range changed to end at An-Nazi'at 20; then the grade is corrected | History shows An-Naba 1 to An-Nazi'at 20 before and after; later Surahs gain no coverage |
| 73 | End before the start, or an Ayah beyond its Surah, in the round and in the recited range | `422`; nothing is saved |
| 74 | Round form and completion form, with the microphone on, with and without an open menu | The microphone control stays visible and works in each |
| 75 | Divisions fail to load; teacher enters An-Naba 30 to An-Nazi'at 20 by hand | The round is created and shows both Surah names |

## Access matrix

Run every progress endpoint as each caller.

| Caller | Own circle | Other circles | Assess | Excuse reasons |
|---|---|---|---|---|
| Student | Own records | Own records | No | Own |
| Current teacher | Yes, including before joining | Recitations and map | Yes | Yes |
| Current supervisor | Yes | No | No | Yes |
| Former staff | Until they left | No | No | No |
| Unrelated teacher or student | `403` | `403` | `403` | `404` |

Also check a person who left and rejoined, former staff with no recorded activity, an archived circle, an old link, a grade changed after the cutoff, and a backfilled cutoff where someone else later corrected the person's grade.

## Data checks

- Migrations go up and down on a fresh schema, and up on a copy with existing members and sessions. Down refuses when history exists.
- `quran_divisions` covers 6,236 Ayahs exactly once and contains 30 Juz, 60 Hizb, and 240 Rub'.
- `EXPLAIN ANALYZE` keeps each endpoint within 500 ms, for a student with 500 recitations and for a circle of 200 students with a year of sessions.
- Student and manager account closure null the person's excuse reasons and keeps the history.
- Logs and notification rows contain no reason, grade, note, or student name.

## Gates

Run every gate in `AGENTS.md`, including `make coverage`, `make api-lint`, and `make secrets`. Run affected Flutter integration tests on a device with a real backend. Record any skipped check as not run.
