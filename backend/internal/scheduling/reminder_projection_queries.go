package scheduling

// reminder_projection_queries.go holds the SQL of the F-008 reminder
// projection path: schedule enumeration, cancelled-exception narrowing and
// recipient fan-out. Per repo convention SQL never lives inside methods.

// listSchedulesForRemindersQuery reads schedules in active circles: the projection work is
// per-occurrence (stop boundary, cancellation, no-longer-generated dates are
// all evaluated per date), so statements cannot prune schedules without
// duplicating F-006 engine rules in SQL.
// ponytail: loads all schedules each tick — fine at MVP scale (~50 concurrent
// users); move to a start-time-bounded statement if schedule counts grow.
const listSchedulesForRemindersQuery = `
SELECT s.id::text, s.circle_id::text, s.created_by::text, s.current_version,
       s.stopped_from_local_date, s.created_at, s.updated_at
FROM schedules s
JOIN circles c ON c.id = s.circle_id AND c.is_archived = FALSE
ORDER BY s.created_at, s.id
`

// listCancelledReminderExceptionsQuery narrows cancellation state to the
// candidate date window so each tick touches at most the rows it may exclude.
const listCancelledReminderExceptionsQuery = `
SELECT schedule_id::text, original_local_date
FROM schedule_occurrence_exceptions
WHERE schedule_id = ANY($1::uuid[])
  AND original_local_date >= $2
  AND original_local_date <= $3
  AND cancelled_at IS NOT NULL
`

// reminderCancellationQuery reads one occurrence's cancellation timestamp for
// the dispatch-time recheck; absent row means no exception was ever stored.
const reminderCancellationQuery = `
SELECT cancelled_at
FROM schedule_occurrence_exceptions
WHERE schedule_id = $1::uuid
  AND original_local_date = $2
`

// listReminderRecipientsQuery fans the reminder out to the circle's active
// members — the same recipient gate the started-session projection uses.
const listReminderRecipientsQuery = `
SELECT cm.user_id
FROM circle_members cm
JOIN circles c ON c.id = cm.circle_id AND c.is_archived = FALSE
JOIN users u ON u.id = cm.user_id
WHERE cm.circle_id = $1::uuid
  AND u.deleted_at IS NULL
ORDER BY cm.user_id
`

const reminderRecipientEligibleQuery = `
SELECT EXISTS (
 SELECT 1 FROM schedules s
 JOIN circles c ON c.id = s.circle_id AND c.is_archived = FALSE
 JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = $3
 JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
 WHERE s.id = $1 AND s.circle_id = $2
)`

const lockReminderCircleQuery = `SELECT is_archived FROM circles WHERE id = $1 FOR SHARE`

const lockReminderUsersQuery = `
SELECT id FROM users
WHERE id = ANY($1::uuid[]) AND deleted_at IS NULL
ORDER BY id FOR SHARE`

const lockReminderMembersQuery = `
SELECT user_id FROM circle_members
WHERE circle_id = $1 AND user_id = ANY($2::uuid[])
ORDER BY user_id FOR SHARE`

const lockReminderScheduleQuery = `
SELECT id FROM schedules WHERE id = $1 AND circle_id = $2 FOR SHARE`

// listOneOffPlansForRemindersQuery reads unstarted, uncancelled one-off
// planned sessions in active circles whose start falls in ($1, $2].
const listOneOffPlansForRemindersQuery = `
SELECT s.id::text, s.circle_id::text, s.scheduled_at
FROM sessions s
JOIN planned_session_details d ON d.session_id = s.id AND d.schedule_id IS NULL
JOIN circles c ON c.id = s.circle_id AND c.is_archived = FALSE
WHERE s.status = 'scheduled' AND s.actual_start IS NULL AND d.cancelled_at IS NULL
  AND s.scheduled_at > $1 AND s.scheduled_at <= $2
ORDER BY s.scheduled_at, s.id
`

// oneOffReminderStateQuery reads one one-off plan's reminder-relevant state.
const oneOffReminderStateQuery = `
SELECT s.scheduled_at, s.status, s.actual_start IS NOT NULL, d.cancelled_at IS NOT NULL
FROM sessions s
JOIN planned_session_details d ON d.session_id = s.id AND d.schedule_id IS NULL
WHERE s.id = $1::uuid
`

// lockReminderOneOffQuery serializes reminder creation with one-off edits and
// cancellations, which lock the same rows FOR UPDATE.
const lockReminderOneOffQuery = `
SELECT s.id
FROM sessions s
JOIN planned_session_details d ON d.session_id = s.id AND d.schedule_id IS NULL
WHERE s.id = $1::uuid AND s.circle_id = $2
FOR SHARE OF s, d`

const oneOffReminderRecipientEligibleQuery = `
SELECT EXISTS (
 SELECT 1 FROM sessions s
 JOIN circles c ON c.id = s.circle_id AND c.is_archived = FALSE
 JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = $3
 JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
 WHERE s.id = $1::uuid AND s.circle_id = $2
)`
