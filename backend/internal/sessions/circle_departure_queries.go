package sessions

// activeCircleSessionQuery finds the running session of a circle; a circle has
// at most one.
const activeCircleSessionQuery = `
SELECT id::text FROM sessions
WHERE circle_id = $1::uuid AND status = 'active'
LIMIT 1
`
