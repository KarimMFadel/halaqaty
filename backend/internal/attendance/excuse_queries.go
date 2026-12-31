package attendance

import "github.com/KarimMFadel/halaqaty/backend/internal/platform/historysql"

// Locks, in the order in which every excuse transaction takes them: circle,
// session, accounts, memberships, request, attendance.

const lockExcuseSessionQuery = `
SELECT id::text FROM sessions
WHERE id = $1::uuid AND circle_id = $2::uuid
FOR UPDATE
`

const lockExcuseOccurrenceSessionQuery = `
SELECT s.id::text
FROM planned_session_details d
JOIN sessions s ON s.id = d.session_id
WHERE d.schedule_id = $1::uuid AND d.original_local_date = $2::date AND s.circle_id = $3::uuid
FOR UPDATE OF s
`

const lockExcuseAccountsQuery = `
SELECT id::text FROM users
WHERE id = ANY($1::uuid[]) AND deleted_at IS NULL
ORDER BY id
FOR KEY SHARE
`

const lockExcuseCircleQuery = `
SELECT is_archived FROM circles
WHERE id = $1::uuid
FOR SHARE
`

const lockExcuseMembersQuery = `
SELECT user_id::text, role FROM circle_members
WHERE circle_id = $1::uuid AND user_id = ANY($2::uuid[])
ORDER BY user_id
FOR SHARE
`

const lockExcuseRequestQuery = `
SELECT status, version
FROM attendance_excuse_requests
WHERE id = $1::uuid
FOR UPDATE
`

const lockExcuseAttendanceQuery = `
SELECT effective_status, base_status
FROM session_attendance
WHERE session_id = $1::uuid AND user_id = $2::uuid AND finalized_at IS NOT NULL
FOR UPDATE
`

// Facts for the locks above.

const excuseSubjectQuery = `
SELECT circle_id::text, student_id::text, COALESCE(session_id::text, ''), COALESCE(schedule_id::text, ''), original_local_date
FROM attendance_excuse_requests
WHERE id = $1::uuid
`

const excuseSessionFactsQuery = `
SELECT s.status, COALESCE(d.schedule_id::text, ''), d.original_local_date, d.cancelled_at IS NOT NULL
FROM sessions s
LEFT JOIN planned_session_details d ON d.session_id = s.id
WHERE s.id = $1::uuid
`

const excuseStaffQuery = `
SELECT cm.user_id::text
FROM circle_members cm
JOIN users staff ON staff.id = cm.user_id AND staff.deleted_at IS NULL
WHERE cm.circle_id = $1::uuid AND cm.role IN ('teacher', 'supervisor')
ORDER BY cm.user_id
`

const findExcuseByTargetQuery = `
SELECT id::text, COALESCE(reason, '')
FROM attendance_excuse_requests
WHERE student_id = $1::uuid AND circle_id = $2::uuid
  AND (session_id = $3::uuid OR (schedule_id = $4::uuid AND original_local_date = $5::date))
`

const statusBeforeExcusedQuery = `
SELECT COALESCE((
    SELECT new_status FROM attendance_corrections
    WHERE session_id = $1::uuid AND user_id = $2::uuid AND new_status <> 'excused'
    ORDER BY at DESC, id DESC
    LIMIT 1
), $3::text)
`

// Writes.

const insertExcuseRequestQuery = `
INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, schedule_id, original_local_date, reason, submitted_at)
VALUES ($1::uuid, $2::uuid, $3::uuid, $4::uuid, $5::date, $6, clock_timestamp())
ON CONFLICT DO NOTHING
RETURNING id::text
`

const replacePendingReasonQuery = `
UPDATE attendance_excuse_requests SET reason = $2, version = version + 1
WHERE id = $1::uuid
`

const explainAgainQuery = `
UPDATE attendance_excuse_requests
SET reason = $2, version = version + 1, status = 'pending', submitted_at = clock_timestamp()
WHERE id = $1::uuid
`

const insertExcuseDecisionQuery = `
INSERT INTO attendance_excuse_decisions (request_id, decision, decided_by, decided_at)
VALUES ($1::uuid, $2, $3::uuid, clock_timestamp())
RETURNING id::text
`

const updateExcuseStatusQuery = `
UPDATE attendance_excuse_requests SET status = $2, version = version + 1
WHERE id = $1::uuid
`

const insertExcuseCorrectionQuery = `
INSERT INTO attendance_corrections (session_id, user_id, actor_id, at, reason, previous_status, new_status, excuse_decision_id)
VALUES ($1::uuid, $2::uuid, $3::uuid, clock_timestamp(), $4, $5, $6, $7::uuid)
`

// applyEarlierApprovalsQuery excuses the given absent students whose request
// for this session is approved, in the name of the person who approved it.
const applyEarlierApprovalsQuery = `
WITH approved AS (
    SELECT r.student_id, latest.id AS decision_id, latest.decided_by
    FROM attendance_excuse_requests r
    JOIN LATERAL (
        SELECT id, decided_by FROM attendance_excuse_decisions
        WHERE request_id = r.id
        ORDER BY decided_at DESC, id DESC
        LIMIT 1
    ) latest ON TRUE
    WHERE r.student_id = ANY($2::uuid[]) AND r.status = 'approved'
      AND (r.session_id = $1::uuid OR (r.schedule_id, r.original_local_date) = (
          SELECT schedule_id, original_local_date FROM planned_session_details WHERE session_id = $1::uuid
      ))
), applied AS (
    INSERT INTO attendance_corrections (session_id, user_id, actor_id, at, reason, previous_status, new_status, excuse_decision_id)
    SELECT $1::uuid, student_id, decided_by, clock_timestamp(), '` + reasonExcuseApproved + `', 'absent', 'excused', decision_id
    FROM approved
    ORDER BY decided_by
    RETURNING user_id
)
UPDATE session_attendance a SET effective_status = 'excused', updated_at = NOW()
FROM applied
WHERE a.session_id = $1::uuid AND a.user_id = applied.user_id
`

// Reads. Every read of a reason carries its own access check: the student, or
// current staff with an open account.

var excuseProjectionQuery = `
SELECT r.id::text, r.circle_id::text, c.name, (` + historysql.PersonID("r.student_id") + `)::text,
       ` + historysql.PersonName("r.student_id") + `,
       COALESCE(r.session_id::text, ''), COALESCE(r.schedule_id::text, ''), r.original_local_date,
       r.reason, r.status, r.version, r.submitted_at,
       s.id IS NOT NULL,
       CASE WHEN d.session_id IS NOT NULL THEN COALESCE(d.title, 'Circle Session') END,
       COALESCE(s.scheduled_at, s.actual_start), d.cancelled_at IS NOT NULL,
       CASE WHEN a.finalized_at IS NOT NULL THEN a.effective_status END
FROM attendance_excuse_requests r
JOIN circles c ON c.id = r.circle_id
LEFT JOIN planned_session_details occurrence
       ON occurrence.schedule_id = r.schedule_id AND occurrence.original_local_date = r.original_local_date
LEFT JOIN sessions s ON s.id = COALESCE(r.session_id, occurrence.session_id)
LEFT JOIN planned_session_details d ON d.session_id = s.id
LEFT JOIN session_attendance a ON a.session_id = s.id AND a.user_id = r.student_id
WHERE (r.student_id = $1::uuid OR EXISTS (
    SELECT 1 FROM circle_members reader
    JOIN users account ON account.id = reader.user_id AND account.deleted_at IS NULL
    WHERE reader.circle_id = r.circle_id AND reader.user_id = $1::uuid AND reader.role IN ('teacher', 'supervisor')
))`

var getExcuseQuery = excuseProjectionQuery + `
  AND r.id = $2::uuid
`

var listExcusesQuery = excuseProjectionQuery + `
  AND r.circle_id = $2::uuid
  AND ($3::text IS NULL OR r.status = $3)
  AND ($4::uuid IS NULL OR r.session_id = $4::uuid OR (r.schedule_id, r.original_local_date) = (
      SELECT schedule_id, original_local_date FROM planned_session_details WHERE session_id = $4::uuid
  ))
  AND ($5::uuid IS NULL OR (r.schedule_id = $5::uuid AND r.original_local_date = $6::date))
  AND ($7::timestamptz IS NULL OR (r.submitted_at, r.id) < ($7::timestamptz, $8::uuid))
ORDER BY r.submitted_at DESC, r.id DESC
LIMIT $9
`

// listPendingReviewsQuery leaves out the caller's own requests, which they may
// not decide, and archived circles. The circles in $2 only let it use the index:
// the projection still checks that the caller is their staff.
var listPendingReviewsQuery = excuseProjectionQuery + `
  AND r.circle_id = ANY($2::uuid[]) AND r.status = 'pending' AND r.student_id <> $1::uuid AND NOT c.is_archived
ORDER BY r.submitted_at, r.id
`

const mayListExcusesQuery = `
SELECT EXISTS (
    SELECT 1 FROM circle_members cm
    JOIN users account ON account.id = cm.user_id AND account.deleted_at IS NULL
    WHERE cm.circle_id = $2::uuid AND cm.user_id = $1::uuid
) OR EXISTS (
    SELECT 1 FROM attendance_excuse_requests WHERE circle_id = $2::uuid AND student_id = $1::uuid
)
`

var listExcuseDecisionsQuery = `
SELECT d.request_id::text, d.decision, d.decided_at,
       ` + historysql.PersonName("d.decided_by") + `
FROM attendance_excuse_decisions d
WHERE d.request_id = ANY($1::uuid[])
ORDER BY d.request_id, d.decided_at DESC, d.id DESC
`

const excuseNotificationEligibleQuery = `
SELECT EXISTS (
    SELECT 1
    FROM attendance_excuse_requests r
    JOIN circles c ON c.id = r.circle_id AND NOT c.is_archived
    JOIN users student ON student.id = r.student_id AND student.deleted_at IS NULL
    JOIN users recipient ON recipient.id = $2::uuid AND recipient.deleted_at IS NULL
    WHERE r.id = $1::uuid AND CASE $3::text
        WHEN 'excuse_decided' THEN r.student_id = recipient.id
        WHEN 'excuse_requested' THEN r.student_id <> recipient.id AND EXISTS (
            SELECT 1 FROM circle_members cm
            WHERE cm.circle_id = r.circle_id AND cm.user_id = recipient.id AND cm.role IN ('teacher', 'supervisor')
        )
        ELSE FALSE
    END
)
`
