package rbac

// circleOwnerErasedQuery tells whether the circle's owner account is erased, or
// closed by app staff (F-022).
const circleOwnerErasedQuery = `
SELECT u.erased_at IS NOT NULL OR u.closed_by_staff_at IS NOT NULL
FROM circles c
JOIN users u ON u.id = c.teacher_id
WHERE c.id = $1::uuid
`

const reopenCircleQuery = `
UPDATE circles SET is_archived = FALSE, updated_at = NOW() WHERE id = $1::uuid
`

// circleReopenedRecipientsQuery lists every current member with an open
// account, other than the person who took the circle over.
const circleReopenedRecipientsQuery = `
SELECT cm.user_id
FROM circle_members cm
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE cm.circle_id = $1::uuid AND cm.user_id <> $2::uuid
ORDER BY cm.user_id
`
