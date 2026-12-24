package chat

import "github.com/KarimMFadel/halaqaty/backend/internal/platform/historysql"

// Report and block (ADR-042, OQ-072). Both fragments take SQL expressions
// written as literals in the calling query.

// notBlockedBy is true unless viewer has blocked the person in person.
func notBlockedBy(viewer, person string) string {
	return `NOT EXISTS (SELECT 1 FROM user_blocks blk WHERE blk.blocker_user_id = ` + viewer + ` AND blk.blocked_user_id = ` + person + `)`
}

// pairNotBlocked is true unless one of the two has blocked the other.
func pairNotBlocked(userA, userB string) string {
	return `NOT EXISTS (SELECT 1 FROM user_blocks blk WHERE (blk.blocker_user_id = ` + userA + ` AND blk.blocked_user_id = ` + userB + `)
    OR (blk.blocker_user_id = ` + userB + ` AND blk.blocked_user_id = ` + userA + `))`
}

// sharesCircleSQL is true when both people are members of one circle now.
const sharesCircleSQL = `EXISTS (
    SELECT 1 FROM circle_members mine
    JOIN circle_members theirs ON theirs.circle_id = mine.circle_id AND theirs.user_id = $2::uuid
    WHERE mine.user_id = $1::uuid)`

// reporterRole is the reporter's highest role in a circle shared with the person
// in reported, or null. App staff see it, because the reporter may leave the
// circle or remove the person before the review.
func reporterRole(reported string) string {
	return `(SELECT mine.role FROM circle_members mine
    JOIN circle_members theirs ON theirs.circle_id = mine.circle_id AND theirs.user_id = ` + reported + `
    WHERE mine.user_id = $1::uuid
    ORDER BY CASE mine.role WHEN 'teacher' THEN 1 WHEN 'supervisor' THEN 2 ELSE 3 END LIMIT 1)`
}

// staffToNotifyQuery lists the app staff who hear of a new report, without the
// reported person.
const staffToNotifyQuery = `SELECT id FROM users WHERE is_staff AND deleted_at IS NULL AND id <> $1::uuid ORDER BY id`

// openActorSQL is true while the caller's account is open.
const openActorSQL = `EXISTS (SELECT 1 FROM users actor WHERE actor.id = $1::uuid AND actor.deleted_at IS NULL)`

// openTargetSQL is true while the other person's account is open. FOR SHARE
// waits for an erasure in progress, so no block or report outlives it.
const openTargetSQL = `EXISTS (SELECT 1 FROM users target WHERE target.id = $2::uuid AND target.deleted_at IS NULL FOR SHARE)`

const isBlockedQuery = `SELECT EXISTS (SELECT 1 FROM user_blocks WHERE blocker_user_id = $1::uuid AND blocked_user_id = $2::uuid)`

// insertBlockQuery blocks a person the caller shares a circle with. No row
// means the block exists already or the person is not reachable.
const insertBlockQuery = `
INSERT INTO user_blocks (blocker_user_id, blocked_user_id)
SELECT $1::uuid, $2::uuid
WHERE $1::uuid <> $2::uuid AND ` + openActorSQL + ` AND ` + openTargetSQL + ` AND ` + sharesCircleSQL + `
ON CONFLICT (blocker_user_id, blocked_user_id) DO NOTHING
RETURNING created_at`

const deleteBlockQuery = `DELETE FROM user_blocks WHERE blocker_user_id = $1::uuid AND blocked_user_id = $2::uuid`

// listBlocksQuery names blocked people like history does. The list is bounded
// by the circles a person can share; 500 keeps a single page safe.
var listBlocksQuery = `
SELECT b.blocked_user_id, ` + historysql.PersonName("b.blocked_user_id") + `, b.created_at
FROM user_blocks b
WHERE b.blocker_user_id = $1::uuid
ORDER BY b.created_at DESC, b.blocked_user_id
LIMIT 500`

// insertMessageReportQuery stores a report about a message the reporter can
// see: a group message from their current membership period, or a direct
// message sent to them. The sender is the reported person.
var insertMessageReportQuery = `
INSERT INTO chat_reports (reporter_user_id, reported_user_id, message_id, reason, note, reporter_role)
SELECT $1::uuid, m.sender_id, m.id, $3, $4, COALESCE(
    (SELECT cm.role FROM circle_members cm WHERE cm.circle_id = m.circle_id AND cm.user_id = $1::uuid),
    ` + reporterRole("m.sender_id") + `)
FROM messages m
WHERE m.id = $2::uuid AND m.sender_id <> $1::uuid AND ` + openActorSQL + `
  AND ((m.circle_id IS NULL AND m.dm_recipient_id = $1::uuid)
    OR EXISTS (SELECT 1 FROM circle_members cm
               WHERE cm.circle_id = m.circle_id AND cm.user_id = $1::uuid AND m.sent_at >= cm.joined_at))
ON CONFLICT (reporter_user_id, message_id) WHERE message_id IS NOT NULL DO NOTHING
RETURNING id, reported_user_id`

const messageReportExistsQuery = `SELECT EXISTS (SELECT 1 FROM chat_reports WHERE reporter_user_id = $1::uuid AND message_id = $2::uuid)`

// insertPersonReportQuery stores a report about a person the reporter shares
// a circle with.
var insertPersonReportQuery = `
INSERT INTO chat_reports (reporter_user_id, reported_user_id, reason, note, reporter_role)
SELECT $1::uuid, $2::uuid, $3, $4, ` + reporterRole("$2::uuid") + `
WHERE $1::uuid <> $2::uuid AND ` + openActorSQL + ` AND ` + openTargetSQL + ` AND ` + sharesCircleSQL + `
ON CONFLICT (reporter_user_id, reported_user_id) WHERE message_id IS NULL AND status = 'open' DO NOTHING
RETURNING id, reported_user_id`

const openPersonReportExistsQuery = `
SELECT EXISTS (SELECT 1 FROM chat_reports
WHERE reporter_user_id = $1::uuid AND reported_user_id = $2::uuid AND message_id IS NULL AND status = 'open')`

// Erasure removes the person's blocks both ways and every report about them.
// A report they made stays for staff without their ID or note (ADR-042,
// amended by OQ-077).
const eraseBlocksQuery = `DELETE FROM user_blocks WHERE blocker_user_id = $1::uuid OR blocked_user_id = $1::uuid`

const eraseReportsAboutQuery = `DELETE FROM chat_reports WHERE reported_user_id = $1::uuid`

const anonymizeReportsByQuery = `UPDATE chat_reports SET reporter_user_id = NULL, note = NULL WHERE reporter_user_id = $1::uuid`

// waitingReportsQuery counts open reports that waited $1 seconds or more and
// gives the age of the oldest open one, from the partial index on open
// reports.
const waitingReportsQuery = `
SELECT COUNT(*) FILTER (WHERE created_at <= NOW() - make_interval(secs => $1)),
       COALESCE(EXTRACT(EPOCH FROM NOW() - MIN(created_at)), 0)::float8
FROM chat_reports
WHERE status = 'open'`
