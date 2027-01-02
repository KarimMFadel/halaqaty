package sessions

// activeCircleSessionQuery finds the running session of a circle; a circle has
// at most one.
const activeCircleSessionQuery = `
SELECT id::text FROM sessions
WHERE circle_id = $1::uuid AND status = 'active'
LIMIT 1
`

// connectedSessionsQuery finds the running sessions a person is in now.
const connectedSessionsQuery = `
SELECT s.id::text
FROM session_participant_presence p
JOIN sessions s ON s.id = p.session_id
WHERE p.user_id = $1::uuid AND p.is_currently_present AND s.status = 'active'
`
