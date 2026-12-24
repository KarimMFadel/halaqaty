package moderation

import "github.com/KarimMFadel/halaqaty/backend/internal/platform/historysql"

const isStaffQuery = `
SELECT EXISTS (SELECT 1 FROM users WHERE id = $1::uuid AND is_staff AND deleted_at IS NULL)`

// Both lists leave out reports about the caller.
var listOpenReportsQuery = `
SELECT r.id, r.created_at, r.created_at, r.reason, r.message_id IS NOT NULL, r.reported_user_id, ` +
	historysql.PersonName("r.reported_user_id") + `, r.reporter_role, r.outcome
FROM chat_reports r
WHERE r.status = 'open' AND r.reported_user_id <> $1::uuid
  AND ($2::timestamptz IS NULL OR (r.created_at, r.id) > ($2::timestamptz, $3::uuid))
ORDER BY r.created_at, r.id
LIMIT $4`

var listReviewedReportsQuery = `
SELECT r.id, r.reviewed_at, r.created_at, r.reason, r.message_id IS NOT NULL, r.reported_user_id, ` +
	historysql.PersonName("r.reported_user_id") + `, r.reporter_role, r.outcome
FROM chat_reports r
WHERE r.status = 'reviewed' AND r.reported_user_id <> $1::uuid
  AND ($2::timestamptz IS NULL OR (r.reviewed_at, r.id) < ($2::timestamptz, $3::uuid))
ORDER BY r.reviewed_at DESC, r.id DESC
LIMIT $4`

// countsAgainst is true while the warning w counts for an event at that time.
func countsAgainst(eventTime string) string {
	return `w.kind = 'warning' AND w.reversed_at IS NULL AND w.created_at < ` + eventTime + ` AND w.expires_at > ` + eventTime
}

// reportedAt is when the reported thing happened: when the message was sent, or
// when a person was reported.
const reportedAt = `COALESCE(m.sent_at, r.created_at)`

var getReportQuery = `
SELECT r.id, r.created_at, r.reason, r.note, r.outcome, r.reviewed_at, r.reporter_role,
       r.reporter_user_id, ` + historysql.PersonName("r.reporter_user_id") + `,
       r.reported_user_id, ` + historysql.PersonName("r.reported_user_id") + `,
       r.message_id, m.message_type, m.content, m.sent_at, COALESCE(m.deleted_at IS NOT NULL, FALSE),
       u.object_key, u.original_file_name, u.mime_type,
       (SELECT COUNT(*) FROM chat_reports o WHERE o.reported_user_id = r.reported_user_id AND o.id <> r.id),
       (SELECT COUNT(*) FROM circles c WHERE c.teacher_id = r.reported_user_id AND NOT c.is_archived),
       NOT person.is_staff AND person.closed_by_staff_at IS NULL,
       EXISTS (SELECT 1 FROM account_actions w WHERE w.user_id = r.reported_user_id AND ` + countsAgainst(reportedAt) + `)
FROM chat_reports r
JOIN users person ON person.id = r.reported_user_id
LEFT JOIN messages m ON m.id = r.message_id
LEFT JOIN chat_uploads u ON u.id = m.upload_id
WHERE r.id = $1::uuid AND r.reported_user_id <> $2::uuid`

const listHistoryQuery = `
SELECT id, kind, reason, explanation, created_at, expires_at,
       reversed_at IS NULL AND (kind = 'closure' OR expires_at > NOW()), reversed_at,
       report_id IS NOT DISTINCT FROM $2::uuid
FROM account_actions
WHERE user_id = $1::uuid
ORDER BY created_at DESC, id`

// lockReportedPersonQuery lets one decision about a person run at a time. A
// closure also reviews the other reports about them, which another decision
// may hold.
const lockReportedPersonQuery = `
SELECT pg_advisory_xact_lock(hashtextextended('moderation:' || reported_user_id::text, 0))
FROM chat_reports
WHERE id = $1::uuid AND reported_user_id <> $2::uuid`

const lockReportQuery = `
SELECT reported_user_id, message_id, status = 'reviewed'
FROM chat_reports
WHERE id = $1::uuid AND reported_user_id <> $2::uuid
FOR UPDATE`

const lockWarnedPersonQuery = `
SELECT is_staff, closed_by_staff_at IS NOT NULL
FROM users
WHERE id = $1::uuid AND erased_at IS NULL
FOR NO KEY UPDATE`

var repeatedAfterWarningQuery = `
SELECT EXISTS (
    SELECT 1 FROM chat_reports r
    LEFT JOIN messages m ON m.id = r.message_id
    JOIN account_actions w ON w.user_id = r.reported_user_id AND ` + countsAgainst(reportedAt) + `
    WHERE r.id = $1::uuid)`

const insertWarningQuery = `
INSERT INTO account_actions (user_id, kind, report_id, reason, explanation, decided_by, expires_at)
VALUES ($1::uuid, 'warning', $2::uuid, $3, $4, $5::uuid, NOW() + INTERVAL '90 days')
RETURNING id`

const insertClosureQuery = `
INSERT INTO account_actions (user_id, kind, report_id, reason, explanation, decided_by, archived_circle_ids)
VALUES ($1::uuid, 'closure', $2::uuid, $3, $4, $5::uuid, $6)
RETURNING id`

const reviewReportQuery = `
UPDATE chat_reports
SET status = 'reviewed', reviewed_at = NOW(), outcome = $2, reviewed_by = $3::uuid
WHERE id = $1::uuid`

const reviewOtherReportsQuery = `
UPDATE chat_reports
SET status = 'reviewed', reviewed_at = NOW(), outcome = 'closed', reviewed_by = $2::uuid
WHERE reported_user_id = $1::uuid AND status = 'open'
RETURNING message_id`

// reopenSweptReportsQuery opens again the reports that a reversed closure marked
// reviewed without a decision of their own: the closure and they share the time
// of one transaction. The reporter may have reported the person again since.
const reopenSweptReportsQuery = `
UPDATE chat_reports r
SET status = 'open', reviewed_at = NULL, outcome = NULL, reviewed_by = NULL
FROM account_actions a
WHERE a.id = $1::uuid AND r.reported_user_id = a.user_id AND r.outcome = 'closed'
  AND r.reviewed_at = a.created_at AND r.id IS DISTINCT FROM a.report_id
  AND NOT EXISTS (
    SELECT 1 FROM chat_reports o
    WHERE r.message_id IS NULL AND o.message_id IS NULL AND o.status = 'open'
      AND o.reporter_user_id = r.reporter_user_id AND o.reported_user_id = r.reported_user_id)`

const lockActionQuery = `
SELECT user_id, kind, archived_circle_ids, reversed_at IS NOT NULL
FROM account_actions
WHERE id = $1::uuid AND user_id <> $2::uuid
FOR UPDATE`

const reverseActionQuery = `
UPDATE account_actions
SET reversed_at = NOW(), reversed_by = $2::uuid, reversal_note = $3
WHERE id = $1::uuid`

const circleMembersToTellQuery = `
SELECT cm.circle_id, cm.user_id
FROM circle_members cm
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE cm.circle_id = ANY($1::uuid[]) AND cm.user_id <> $2::uuid
ORDER BY cm.user_id, cm.circle_id`

const listWarningsQuery = `
SELECT id, reason, explanation, created_at, expires_at, acknowledged_at,
       (SELECT COUNT(*) FROM circles c WHERE c.teacher_id = $1::uuid AND NOT c.is_archived)
FROM account_actions
WHERE user_id = $1::uuid AND kind = 'warning' AND reversed_at IS NULL AND expires_at > NOW()
ORDER BY created_at DESC, id`

const acknowledgeWarningQuery = `
UPDATE account_actions
SET acknowledged_at = COALESCE(acknowledged_at, NOW())
WHERE id = $1::uuid AND user_id = $2::uuid AND kind = 'warning'`
