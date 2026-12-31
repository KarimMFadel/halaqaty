package scheduling

const getCircleAccessQuery = `
SELECT cm.role, c.is_archived
FROM circle_members cm
JOIN circles c ON c.id = cm.circle_id
JOIN users u ON u.id = cm.user_id
WHERE cm.circle_id = $1::uuid AND cm.user_id = $2::uuid AND u.deleted_at IS NULL
FOR UPDATE OF c, cm`
