# Data Model: F-007 Student Progress Tracking

**Status:** Approved design under [ADR-029](../../docs/engineering/architecture/adr/ADR-029-student-progress-access-and-history.md). No migration exists yet. Instants are UTC `TIMESTAMPTZ`. Foreign keys use `NO ACTION`. The `to_surah_id` columns and recited range are proposed under [ADR-033](../../docs/engineering/architecture/adr/ADR-033-recitation-range-across-surahs.md).

## New tables

| Table | Fields | Rules and indexes |
|---|---|---|
| `circle_staff_periods` | `id`, `circle_id`, `user_id`, `role` (`teacher`, `supervisor`, or null when inferred), `started_at`, `ended_at` null, `source` (`membership`, `activity`) | `ended_at >= started_at`. At most one open period per `(circle_id, user_id)` (partial unique index). `activity` rows are closed and have a null role. Index `(user_id, circle_id, ended_at)`. |
| `recitation_grade_changes` | `id`, `queue_entry_id`, `previous_grade`, `new_grade`, `previous_notes`, `new_notes`, `changed_by`, `changed_at` | Append-only. Written only when the grade or note differs. Grades use the five-value check. Index `(queue_entry_id, changed_at)`. |
| `surah_assessments` | `id`, `student_id`, `circle_id`, `surah_id`, `outcome` (`memorized`, `needs_revision`, `deferred`), `assessed_by`, `assessed_at`, `idempotency_key` | Append-only. Unique `(assessed_by, idempotency_key)`. Index `(student_id, surah_id, assessed_at DESC, id DESC)`. |
| `quran_divisions` | `id`, `surah_id`, `from_ayah`, `to_ayah`, `juz_number`, `hizb_number`, `rub_number` | Unique `(surah_id, from_ayah)`. Once T058 adds the boundaries, segments cover all 6,236 Ayahs once. Until then the table is empty, the division endpoints return empty lists, and the app shows a failed load. The 30 Juz names are a Go constant that still needs a citable source (T058). |
| `attendance_excuse_requests` | `id`, `circle_id`, `student_id`, `session_id` null, `schedule_id` null, `original_local_date` null, `reason` null (1–500 characters on submission), `status` (`pending`, `approved`, `rejected`), `version`, `submitted_at` | Exactly one target: a schedule with a date for recurring occurrences, or a session for one-off and ad hoc ones. A recurring session's `session_id` is converted on submission, so one occurrence has one key. One request per student and target (partial unique indexes). `submitted_at` moves when a student answers a rejection. Indexes `(circle_id, status, submitted_at DESC)` and, for account closure, `(student_id)`. `reason` becomes null only on account closure. |
| `attendance_excuse_decisions` | `id`, `request_id`, `decision` (`approved`, `rejected`), `decided_by`, `decided_at` | Append-only. Index `(request_id, decided_at DESC, id DESC)`. |

## Changes to existing tables

| Table | Change |
|---|---|
| `attendance_corrections` | Add nullable `excuse_decision_id` (unique). Excuse rows use the fixed reason `excuse_approved` or `excuse_withdrawn`, never the student's text. |
| `notifications`, `notification_preferences` | Allow types `excuse_requested` and `excuse_decided`; allow source reference `excuse_request`. |
| `memorization_progress` | Add indexes `(student_id, surah_id)` and `(circle_id, student_id)`. Add nullable `to_surah_id` (FK `quran_surahs`); the row holds the recited range. Still one row per turn. |
| `recitation_queue` | Add nullable `to_surah_id` (FK `quran_surahs`). |
| `session_attendance` | Add index `(user_id, session_id)`. |

**Range rule for both tables:** `surah_id` and `from_ayah` are the start, `to_surah_id` and `to_ayah` the end. `to_surah_id` is null whenever the range stays in one Surah. `from_ayah > 0`, `to_ayah > 0`, and either `to_surah_id > surah_id`, or it is null and `to_ayah >= from_ayah`. The service also checks each end against its Surah's Ayah count.

## Staff period writes

- Inserting a teacher or supervisor opens a period. Deleting one closes it.
- Changing between teacher and supervisor closes one period and opens another at the same instant. Changing to student closes it.
- The trigger reads `clock_timestamp()` once per call and closes a period at `GREATEST(started_at, that value)`, so a transaction that waited on a lock cannot end a period before it started.
- The migration locks `circle_members`, creates the trigger, backfills open periods from `joined_at`, then adds `activity` periods for people who are not current staff.

| Activity used as evidence | Time used |
|---|---|
| Session created | `sessions.created_at` |
| Turn completed, where `resolved_by <> student_id` | `completed_at` |
| Turn skipped or opted out, where `resolved_by <> student_id` | entry `updated_at` |
| Attendance correction | `attendance_corrections.at` |

Never use `updated_at` for a completed turn: a later correction by someone else would extend the person's access.

## Access scope

| Caller | Condition | Scope |
|---|---|---|
| Student | Own records | All circles, including those they left |
| Current teacher | `teacher` row in the path circle | Whole circle. Cross-circle recitations and map only when the student is a current student there and the circle is not archived. |
| Current supervisor | `supervisor` row in the path circle | Whole circle; no assessment, no cross-circle data |
| Former staff | No current staff row and at least one closed period | Path circle up to the latest `ended_at`; read-only; no excuse or correction reasons |
| Anyone else | | `403` with no record detail |

Cross-circle results never include attendance or excuses. Assessing requires a current teacher, a current student, and an unarchived circle.

Former staff see a recitation when `completed_at`, an attendance row when `finalized_at`, and an assessment when `assessed_at` is at or before the cutoff. `assessed_at` is taken after the assessment holds its locks, so staff who left while it waited do not see it. Their attendance status is the latest correction up to the cutoff, otherwise the base status. If either the grade or the note changed after the cutoff, both are null with `updated_after_access = true`. The support flag is for current staff only, so it is null for them. Derived values use only what they can see.

**Former staff see only students with at least one visible record up to the cutoff.** Any other student gets the same `403`. `is_active_member` is null for them, because it would reveal later joins and departures. Current staff also see former students who have a record in the circle, with `is_active_member = false`; a closed account counts as former.

`updated_at` and `changed_at` use the same transaction time. A recitation counts as changed after the cutoff when a change row is later than the cutoff, or when `updated_at` is later than both the cutoff and `created_at`. Both values are hidden because older code, also after a rollback, can edit either one without a change row; a later recorded correction must not reveal that edit. Comparing with `created_at` keeps a recitation visible when it was only saved, never changed.

## Derived values

**Range across Surahs:** only rows with a `to_surah_id` are split by Surah, before any per-Surah rule below. The first part runs from `from_ayah` to that Surah's end, middle Surahs count in full, and the last part ends at `to_ayah`. Each part carries the turn's type, grade, and time. The turn itself counts once in recitation counts and history. It is the latest recitation of each Surah it covers when no later turn covers that Surah. A Surah outside the recited range is not affected. A Surah's recitation list includes every turn whose range covers it, not only those that start in it. Assessments stay per Surah, and full coverage from such a turn can suggest one for each Surah.

**Attended:** Present, Late, or Excused with a completed recitation.
**Attendance rate:** attended ÷ (attended + Absent). Null when the denominator is zero.
**Practice rate:** attended sessions with a completed recitation ÷ attended sessions. Null when there are none.
**Recited Ayahs:** the sum of range lengths across all Surahs in each range, repeats included.
**Coverage:** distinct Ayahs across all completed recitations, including `test`, ÷ Ayahs in the Surah or division.

**Surah status**, first match wins:

1. Latest `memorized` or `needs_revision` assessment in scope: `memorized`, or `needs_recap` for needs revision. `deferred` is kept in history but does not change status. A teacher's decision stands until a newer assessment; later recitations do not replace it.
2. Latest non-`test` recitation by `(completed_at, queue_entry_id)`: `in_revision` for `revision` or `old_revision`; otherwise `in_progress`. Its grade does not matter: a weak grade stays on its recitation.
3. `not_started`. Coverage can still be above zero when only `test` recitations exist.

**Last revision:** for a memorized Surah, the later of its approval and its latest non-`test` recitation, with which one it was. With no recitation, the approval date decides alone.
**Stale:** the last revision is at least 30 days old.
**Suggest assessment:** coverage is 100%, the Surah is not memorized, and no assessment is newer than the latest recitation.
**Support count:** walk the student's ended sessions in one circle by `(actual_start, session_id)`. A completed recitation or Absent sets 0; Present or Late without one adds 1; Excused without one changes nothing. Flag at 7 or more.

**Time basis:** statistics and date filters place a session and all its recitations by the session's `actual_start`, so one session never splits across two weeks. Recency, staleness, and 30-day insights use `completed_at`.
**Statistics range:** dates are inclusive. The default is 12 calendar weeks (from Saturday) or months, including the current partial one, and ends today in the student's timezone. For former staff it ends on the day they left; a range they request is used as given, but still shows nothing after the cutoff. `from_date` after `to_date`, or a span over 366 days, returns `400`; any past year can be requested. First and last buckets cover only the requested days. `bucket_start` is the first day of the calendar week or month, so the first one can be before `from_date`.
**Pagination:** sessions order by `(actual_start, session_id)` and recitations by `(completed_at, id)`, newest first.

Sessions that predate F-006 attendance may have recitations without an attendance row. They appear in history with a null attendance status and stay out of both rates.

## Excuse state

```text
pending  -> approved | rejected
approved -> rejected
rejected -> approved | pending (the student explains again)
```

- Submitting or editing requires a current student and an unarchived circle. Until attendance is finalized, including while the session is live, the occurrence must exist and not be cancelled. After that, the student must be on the finalized roster.
- **Editing:** a pending reason can be replaced; reviewers are not notified again. After a rejection, a new explanation replaces the reason, returns the request to pending, and notifies reviewers. An approved request cannot be edited. Every edit raises `version`, so a reviewer cannot decide on text they have not seen. Earlier decisions stay in history; earlier reason texts do not.
- **Approval:** if attendance is finalized and the effective status is Absent, append an `excused` correction. Present and Late stay unchanged.
- **Rejection after an approval:** if attendance is finalized and the effective status is Excused, return the student to the latest status recorded before Excused, whether the base status or a correction: Present or Late when they attended, otherwise Absent. This also applies when a direct correction set Excused. Present, Late, and Absent stay unchanged. Rejecting a pending request never changes attendance.
- **Repeats:** a decision that matches the request's status and would change nothing returns the current request, before the version check, with no new decision or notification. Approving again after a direct Absent correction is a new decision, because the latest human decision applies; it needs the current `version`, so an old retry gets `409`.
- **Changed schedule:** if the occurrence is cancelled or a series edit removes it, the request stays in history as no longer applicable and cannot be decided. The student can submit for the new date. Moving a single occurrence keeps its original date, so its request still applies.
- **Approval before finalization:** the first finalization applies it when the base status is Absent. The reconciler finalizes ended sessions repeatedly, so a row whose `finalized_at` was already set is never given an excuse again.
- A person cannot decide their own excuse or correct their own attendance, for example after changing from student to supervisor.
- Each write rechecks the actor's role with `FOR SHARE`, so a simultaneous role change waits.
- Submitting the same reason twice returns the existing request; a different reason returns `409`, and the app opens the existing request for editing.
- **Archived circle:** a decision is refused with `409`; submitting and editing are refused with `403`. Existing requests stay readable.
- **Lock order:** transactions lock the circle (`FOR SHARE`), the session when one exists, every `users` row they need (student, actor, notified staff) `FOR KEY SHARE` in ID order, the memberships, the request, and then the attendance row. Session start also locks the circle first (ADR-011), so a decision and the start of its occurrence wait for each other. Member removal, role change, and account closure lock in another order, so an excuse transaction cancelled by a deadlock (`40P01`) is retried once.

## Migrations

`000024` belongs to the F-003 grade-visibility branch and must merge first.

1. `000025_progress_history`: staff periods, trigger, backfill, grade changes, assessments, read indexes.
2. `000026_attendance_excuses`: requests, decisions, correction link, notification checks, and a trigger that erases excuse reasons when `users.deleted_at` is set. The trigger covers student and manager closure.
3. `000027_quran_divisions`: the empty table. The verified boundaries come in their own later migration (T058), and `make release-check` fails until they exist.
4. `000028_recitation_range_across_surahs`: `to_surah_id` on both tables and the new range checks. No backfill. The down migration refuses to run while a range across Surahs exists.

They merge in number order, because golang-migrate skips a lower number added later. Down migrations for `000025` and `000026` refuse to run when assessments, grade changes, excuses, or closed `membership` staff periods exist, following `000019`. In production, roll back the code and keep the tables.
