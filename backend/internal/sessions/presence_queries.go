package sessions

const databaseTimeQuery = `SELECT clock_timestamp()`

// findRoomPresenceQuery resolves a verified provider event to the active
// session it belongs to and the person's recorded presence there.
const findRoomPresenceQuery = `
SELECT s.id::text, COALESCE(p.is_currently_present, FALSE)
FROM sessions s
LEFT JOIN session_participant_presence p ON p.session_id = s.id AND p.user_id::text = $2
WHERE s.media_room_ref = $1 AND s.status = 'active'
`

// markDisconnectedAbsentQuery records people the provider does not have and
// returns them.
// $2 lists who was connected at $3; $4 protects anyone admitted too recently to
// have connected by then.
const markDisconnectedAbsentQuery = `
UPDATE session_participant_presence
SET is_currently_present = FALSE, last_left_at = NOW(), hand_raised_at = NULL
WHERE session_id = $1::uuid AND is_currently_present
  AND NOT (user_id::text = ANY($2::text[]))
  AND COALESCE(last_joined_at, '-infinity') < $3::timestamptz - make_interval(secs => $4)
RETURNING user_id::text
`

// markConnectedPresentQuery restores people the provider still has, such as
// after a quick reconnect. It never admits anyone new, removed or no longer in
// the circle, never undoes
// a departure recorded after $3, and respects the capacity left ($4).
// last_joined_at stays as it was: they are already connected and need no grace.
const markConnectedPresentQuery = `
UPDATE session_participant_presence
SET is_currently_present = TRUE, reconnect_count = reconnect_count + 1
WHERE id IN (
    SELECT p.id
    FROM session_participant_presence p
    JOIN users u ON u.id = p.user_id AND u.deleted_at IS NULL
    JOIN sessions s ON s.id = p.session_id
    JOIN circle_members m ON m.circle_id = s.circle_id AND m.user_id = p.user_id
    WHERE p.session_id = $1::uuid AND NOT p.is_currently_present AND p.removed_at IS NULL
      AND p.user_id::text = ANY($2::text[])
      AND (p.last_left_at IS NULL OR p.last_left_at < $3::timestamptz)
    ORDER BY p.first_joined_at, p.user_id
    LIMIT GREATEST(0, $4::int - (
        SELECT COUNT(*) FROM session_participant_presence c
        WHERE c.session_id = $1::uuid AND c.is_currently_present
    ))
)
RETURNING user_id::text
`

// barredParticipantsQuery finds connected people ($2) whose account was closed,
// who were removed from the session, who are no longer in its circle, or who
// signed out of every device.
const barredParticipantsQuery = `
SELECT u.id::text
FROM users u
JOIN sessions s ON s.id = $1::uuid
LEFT JOIN session_participant_presence p ON p.session_id = s.id AND p.user_id = u.id
LEFT JOIN circle_members m ON m.circle_id = s.circle_id AND m.user_id = u.id
WHERE u.id = ANY($2::uuid[]) AND (u.deleted_at IS NOT NULL OR p.removed_at IS NOT NULL OR m.user_id IS NULL
    OR (EXISTS (SELECT 1 FROM user_sessions d WHERE d.user_id = u.id)
        AND NOT EXISTS (SELECT 1 FROM user_sessions d WHERE d.user_id = u.id AND d.revoked_at IS NULL)))
`

const recountParticipantsQuery = `
UPDATE sessions
SET participant_count = (
        SELECT COUNT(*) FROM session_participant_presence p
        WHERE p.session_id = $1::uuid AND p.is_currently_present
    ),
    updated_at = NOW()
WHERE id = $1::uuid
`

// expiredReasonQuery decides whether an active session reached a lifecycle
// limit. A session nobody connected to counts as empty since it started.
const expiredReasonQuery = `
SELECT CASE
    WHEN s.actual_start <= NOW() - make_interval(secs => $2) THEN 'duration_limit'
    WHEN $4::boolean
        AND NOT EXISTS (
            SELECT 1 FROM session_participant_presence p
            WHERE p.session_id = s.id AND p.is_currently_present
        )
        AND GREATEST(s.actual_start, (
            SELECT MAX(GREATEST(p.last_joined_at, p.last_left_at))
            FROM session_participant_presence p
            WHERE p.session_id = s.id
        )) <= NOW() - make_interval(secs => $3) THEN 'idle_timeout'
    ELSE ''
END
FROM sessions s
WHERE s.id = $1::uuid AND s.status = 'active'
`

// departureFactsQuery reports whether the person is a current teacher or
// supervisor, whether another one is present, and how many others are present.
// It returns no row for someone who never joined.
const departureFactsQuery = `
SELECT COALESCE(me.role IN ('teacher', 'supervisor'), FALSE),
       EXISTS (
           SELECT 1 FROM session_participant_presence o
           JOIN circle_members m ON m.circle_id = s.circle_id AND m.user_id = o.user_id
           WHERE o.session_id = s.id AND o.user_id <> $2::uuid AND o.is_currently_present
             AND m.role IN ('teacher', 'supervisor')
       ),
       (SELECT COUNT(*) FROM session_participant_presence o
        WHERE o.session_id = s.id AND o.user_id <> $2::uuid AND o.is_currently_present)
FROM sessions s
JOIN session_participant_presence own ON own.session_id = s.id AND own.user_id = $2::uuid
LEFT JOIN circle_members me ON me.circle_id = s.circle_id AND me.user_id = own.user_id
WHERE s.id = $1::uuid
`
