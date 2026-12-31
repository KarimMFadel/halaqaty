package rbac

// joinRequestSelect names the requester and the circle, so staff see who asked
// and the requester sees which circle. An erased or closed requester never
// reaches a list: their requests are cancelled or deleted.
const joinRequestSelect = `
SELECT r.id::text, r.circle_id::text, c.name, r.requester_user_id::text,
       COALESCE(NULLIF(BTRIM(p.display_name), ''), NULLIF(BTRIM(p.full_name), ''), 'Member'),
       r.source, r.state, r.created_at, r.resolved_at
FROM circle_join_requests r
JOIN circles c ON c.id = r.circle_id
LEFT JOIN profiles p ON p.user_id = r.requester_user_id
`

const findPendingJoinRequestQuery = joinRequestSelect + `
WHERE r.circle_id = $1::uuid AND r.requester_user_id = $2::uuid AND r.state = 'pending'
`

// declinedRecentlyQuery uses hours, so that the wait does not depend on the
// time zone of the database session.
const declinedRecentlyQuery = `
SELECT EXISTS (
    SELECT 1 FROM circle_join_requests
    WHERE circle_id = $1::uuid AND requester_user_id = $2::uuid AND state = 'declined'
      AND resolved_at > NOW() - INTERVAL '24 hours'
)
`

const insertJoinRequestQuery = `
INSERT INTO circle_join_requests (circle_id, requester_user_id, source)
VALUES ($1::uuid, $2::uuid, $3)
RETURNING id::text
`

const findJoinRequestQuery = joinRequestSelect + `
WHERE r.circle_id = $1::uuid AND r.id = $2::uuid
`

const lockJoinRequestQuery = `
SELECT 1 FROM circle_join_requests
WHERE circle_id = $1::uuid AND id = $2::uuid
FOR UPDATE
`

const lockMyPendingJoinRequestQuery = `
SELECT id::text FROM circle_join_requests
WHERE circle_id = $1::uuid AND requester_user_id = $2::uuid AND state = 'pending'
FOR UPDATE
`

const resolveJoinRequestQuery = `
UPDATE circle_join_requests
SET state = $2, resolved_at = NOW(), resolved_by_user_id = NULLIF($3, '')::uuid
WHERE id = $1::uuid AND state = 'pending'
RETURNING circle_id::text
`

const listPendingCircleJoinRequestsQuery = joinRequestSelect + `
JOIN users u ON u.id = r.requester_user_id AND u.deleted_at IS NULL
WHERE r.circle_id = $1::uuid AND r.state = 'pending'
ORDER BY r.created_at ASC, r.id ASC
`

// countStaffJoinRequestsQuery counts what listPendingCircleJoinRequestsQuery
// lists, for each active circle whose staff the caller belongs to.
const countStaffJoinRequestsQuery = `
SELECT r.circle_id::text, COUNT(*)
FROM circle_join_requests r
JOIN circles c ON c.id = r.circle_id AND NOT c.is_archived
JOIN circle_members staff ON staff.circle_id = r.circle_id AND staff.user_id = $1::uuid AND staff.role IN ('teacher', 'supervisor')
JOIN users u ON u.id = r.requester_user_id AND u.deleted_at IS NULL
WHERE r.state = 'pending'
GROUP BY r.circle_id
`

const listMyPendingJoinRequestsQuery = joinRequestSelect + `
WHERE r.requester_user_id = $1::uuid AND r.state = 'pending' AND c.is_archived = FALSE
ORDER BY r.created_at DESC, r.id DESC
`

// endMemberJoinRequestQuery ends a person's waiting request once they are a
// member by another way (an open join, an invitation, being added), so an old
// request cannot add them back after they leave or are removed.
const endMemberJoinRequestQuery = `
UPDATE circle_join_requests
SET state = 'cancelled', resolved_at = NOW()
WHERE circle_id = $1::uuid AND requester_user_id = $2::uuid AND state = 'pending'
`

// cancelCircleJoinRequestsQuery ends the waiting requests of a circle that is
// being archived. The requesters get no notice (ADR-039).
const cancelCircleJoinRequestsQuery = `
UPDATE circle_join_requests
SET state = 'cancelled', resolved_at = NOW()
WHERE circle_id = $1::uuid AND state = 'pending'
`

const joinRequestNotificationRecipientsQuery = `
SELECT cm.user_id
FROM circle_members cm
JOIN users u ON u.id = cm.user_id
WHERE cm.circle_id = $1::uuid AND cm.role IN ('teacher', 'supervisor') AND u.deleted_at IS NULL
ORDER BY cm.user_id`

// joinRequestNotificationEligibleQuery sends a request notice only while the
// request waits and its recipient is still staff of the active circle.
const joinRequestNotificationEligibleQuery = `
SELECT EXISTS (
 SELECT 1 FROM circle_join_requests r
 JOIN circles c ON c.id = r.circle_id AND NOT c.is_archived
 JOIN circle_members cm ON cm.circle_id = r.circle_id AND cm.user_id = $3
 JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
 WHERE r.id = $1 AND r.circle_id = $2 AND r.state = 'pending' AND cm.role IN ('teacher', 'supervisor')
)`
