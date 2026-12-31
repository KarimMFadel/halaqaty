package sessions

import "github.com/KarimMFadel/halaqaty/backend/internal/platform/historysql"

// sessionColumns is the canonical session projection shared by reads and
// RETURNING clauses. Nullable enum-ish columns are coalesced so they scan
// into the zero values of the domain string types; an empty created_by is an
// erased person.
var sessionColumns = `id::text, circle_id::text, COALESCE((` + historysql.PersonID("sessions.created_by") + `)::text, ''), status, scheduled_at, actual_start, actual_end,
	 COALESCE(end_reason, ''), media_mode, COALESCE(media_room_ref, ''), is_locked, participant_count, created_at, updated_at`

// insertAdHocSessionQuery creates an F-005 ad-hoc session row relying on the
// column defaults: status scheduled, media_mode audio_only, count 0, and
// scheduled_at NULL until F-006 owns scheduling.
var insertAdHocSessionQuery = `
INSERT INTO sessions (circle_id, created_by)
VALUES ($1::uuid, $2::uuid)
RETURNING ` + sessionColumns

// findSessionByIDQuery loads one session without locking.
var findSessionByIDQuery = `
SELECT ` + sessionColumns + `
FROM sessions
WHERE id = $1::uuid
`

const findSessionStartContextQuery = `
SELECT circle_id::text, status, COALESCE(media_room_ref, ''), media_mode
FROM sessions
WHERE id = $1::uuid
`

var listCircleSessionsQuery = `
SELECT ` + sessionColumns + `
FROM sessions
WHERE circle_id = $1::uuid AND status IN ('scheduled', 'active', 'ended')
  AND NOT EXISTS (
      SELECT 1 FROM planned_session_details d
      LEFT JOIN schedule_occurrence_exceptions e
        ON e.schedule_id = d.schedule_id AND e.original_local_date = d.original_local_date
        AND e.series_version = (SELECT current_version FROM schedules WHERE id = d.schedule_id)
      WHERE d.session_id = sessions.id
        AND (d.cancelled_at IS NOT NULL OR e.cancelled_at IS NOT NULL)
  )
ORDER BY created_at DESC, id DESC
`

// lockStartCircleQuery locks the circle of a session that has not started yet.
// Only scheduled sessions can become active, so no row means no lock is needed.
const lockStartCircleQuery = `
SELECT c.is_archived
FROM sessions s
JOIN circles c ON c.id = s.circle_id
WHERE s.id = $1::uuid AND s.status = 'scheduled'
FOR UPDATE OF c
`

const plannedStartIdentityQuery = `
SELECT schedule_id::text
FROM planned_session_details
WHERE session_id = $1::uuid
`

const lockPlannedStartScheduleQuery = `
SELECT id FROM schedules WHERE id = $1::uuid FOR UPDATE
`

const plannedStartCancelledQuery = `
SELECT EXISTS (
    SELECT 1
    FROM planned_session_details d
    LEFT JOIN schedule_occurrence_exceptions e
      ON e.schedule_id = d.schedule_id AND e.original_local_date = d.original_local_date
      AND e.series_version = (SELECT current_version FROM schedules WHERE id = d.schedule_id)
    WHERE d.session_id = $1::uuid
      AND (d.cancelled_at IS NOT NULL OR e.cancelled_at IS NOT NULL)
)
`

var listRecoveryCandidatesQuery = `
SELECT ` + sessionColumns + `
FROM sessions
WHERE status = $1
ORDER BY updated_at, id
LIMIT $2
`

// listRecoveryCandidatesAfterIDQuery is the keyset page used by the recovery
// sweep. Ordering by the immutable id lets a sweep advance past candidates
// whose completion condition never holds; an empty cursor starts at the first
// page.
var listRecoveryCandidatesAfterIDQuery = `
SELECT ` + sessionColumns + `
FROM sessions
WHERE status = $1
  AND id > COALESCE(NULLIF($2, '')::uuid, '00000000-0000-0000-0000-000000000000'::uuid)
ORDER BY id
LIMIT $3
`

// listEndedSessionsQuery finds the ended sessions the recovery sweep must look
// at: those that ended since $1, or all of them without it, and any whose
// attendance is not final. Attendance needs both times to be finalized.
const listEndedSessionsQuery = `
SELECT id, ended_lately, attendance_pending
FROM (
    SELECT s.id::text AS id,
           $1::timestamptz IS NULL OR COALESCE(s.actual_end >= $1, FALSE) AS ended_lately,
           s.actual_start IS NOT NULL AND s.actual_end IS NOT NULL AND EXISTS (
               SELECT 1 FROM session_attendance a
               WHERE a.session_id = s.id AND a.finalized_at IS NULL
           ) AS attendance_pending
    FROM sessions s
    WHERE s.status = 'ended'
) ended
WHERE ended_lately OR attendance_pending
`

const lockSessionAdvisoryQuery = `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`
const tryLockSessionAdvisoryQuery = `SELECT pg_try_advisory_xact_lock(hashtextextended($1, 0))`

// lockActiveParticipantAccountQuery keeps the account open until admission
// commits: account closure locks the user FOR UPDATE first. A stronger lock
// would deadlock with membership changes, which lock users before the circle.
const lockActiveParticipantAccountQuery = `
SELECT id
FROM users
WHERE id = $1::uuid AND deleted_at IS NULL
FOR KEY SHARE
`

// lockSessionByIDQuery loads one session holding its row lock so join,
// reconnect, leave, and removal decisions serialize per session.
var lockSessionByIDQuery = `
SELECT ` + sessionColumns + `
FROM sessions
WHERE id = $1::uuid
FOR UPDATE
`

// startSessionQuery is the scheduled→active compare-and-set; it persists the
// opaque room reference exactly when the transition applies (ADR-015).
var startSessionQuery = `
UPDATE sessions
SET status = 'active', actual_start = clock_timestamp(), media_room_ref = $2, updated_at = clock_timestamp()
WHERE id = $1::uuid AND status = 'scheduled'
RETURNING ` + sessionColumns

// endSessionQuery is the active→ended compare-and-set with durable end
// attribution.
var endSessionQuery = `
UPDATE sessions
SET status = 'ended', actual_end = NOW(), end_reason = $2, updated_at = NOW()
WHERE id = $1::uuid AND status = 'active'
RETURNING ` + sessionColumns

// setSessionLockQuery applies the lock only while the session is active;
// replaying the current value converges to the same durable state.
var setSessionLockQuery = `
UPDATE sessions
SET is_locked = $2, updated_at = NOW()
WHERE id = $1::uuid AND status = 'active'
RETURNING ` + sessionColumns

// incrementParticipantCountQuery admits one more concurrently present
// participant; the 0..50 CHECK backstops the guarded decision (FR-009).
var incrementParticipantCountQuery = `
UPDATE sessions
SET participant_count = participant_count + 1, updated_at = NOW()
WHERE id = $1::uuid
RETURNING ` + sessionColumns

// decrementParticipantCountQuery releases one present participant slot.
var decrementParticipantCountQuery = `
UPDATE sessions
SET participant_count = participant_count - 1, updated_at = NOW()
WHERE id = $1::uuid
RETURNING ` + sessionColumns

// findPresenceQuery loads the eligibility facts for one participant: whether
// they are currently present and whether they were removed.
const findPresenceQuery = `
SELECT is_currently_present, removed_at
FROM session_participant_presence
WHERE session_id = $1::uuid AND user_id = $2::uuid
`

// insertPresenceQuery records the first join of a participant.
const insertPresenceQuery = `
WITH admission AS (SELECT clock_timestamp() AS joined_at)
INSERT INTO session_participant_presence (session_id, user_id, first_joined_at, last_joined_at, is_currently_present)
SELECT $1::uuid, $2::uuid, admission.joined_at, admission.joined_at, TRUE FROM admission
`

// markPresencePresentQuery transitions an eligible absent participant back to
// present and counts the rejoin (FR-010).
const markPresencePresentQuery = `
UPDATE session_participant_presence
SET is_currently_present = TRUE, last_joined_at = NOW(), reconnect_count = reconnect_count + 1
WHERE session_id = $1::uuid AND user_id = $2::uuid
`

// refreshAdmissionQuery restarts the connection grace of someone who asks for a
// new connection while still recorded as present, so a late departure of their
// previous connection cannot mark them absent.
const refreshAdmissionQuery = `
UPDATE session_participant_presence
SET last_joined_at = clock_timestamp()
WHERE session_id = $1::uuid AND user_id = $2::uuid AND is_currently_present
`

// markPresenceLeftQuery transitions a present participant out; the
// is_currently_present guard makes duplicate leaves no-ops.
const markPresenceLeftQuery = `
UPDATE session_participant_presence
SET is_currently_present = FALSE, last_left_at = NOW(), hand_raised_at = NULL
WHERE session_id = $1::uuid AND user_id = $2::uuid AND is_currently_present
`

// clearSessionPresenceQuery clears only the transient current-presence and
// hand state of a session that just ended; durable history is retained
// (FR-015, data-model invariant 5). Hands are cleared only on
// currently-present rows, so an absent participant's raised hand may survive
// session end — intentional, as no reader consumes hand state after the end.
const clearSessionPresenceQuery = `
UPDATE session_participant_presence
SET is_currently_present = FALSE, hand_raised_at = NULL
WHERE session_id = $1::uuid AND is_currently_present
`

// removePresenceQuery durably removes a participant; the removed_at guard
// makes duplicate removals converge. last_left_at records the forced leave
// only for a participant who was present, using pre-update column values.
const removePresenceQuery = `
UPDATE session_participant_presence
SET removed_at = COALESCE(removed_at, NOW()),
    is_currently_present = FALSE,
    hand_raised_at = NULL,
    last_left_at = CASE WHEN is_currently_present THEN NOW() ELSE last_left_at END
WHERE session_id = $1::uuid AND user_id = $2::uuid AND removed_at IS NULL
`

// raiseHandQuery records a raised hand for a currently present participant.
const raiseHandQuery = `
UPDATE session_participant_presence
SET hand_raised_at = COALESCE(hand_raised_at, NOW())
WHERE session_id = $1::uuid AND user_id = $2::uuid AND is_currently_present AND removed_at IS NULL
`

// lowerHandQuery clears the hand state; replaying on an already lowered hand
// converges to the same durable state (FR-016).
const lowerHandQuery = `
UPDATE session_participant_presence
SET hand_raised_at = NULL
WHERE session_id = $1::uuid AND user_id = $2::uuid AND is_currently_present AND removed_at IS NULL
`

// listSessionParticipantsQuery is the authoritative presence snapshot with the
// circle member display-name fallback used across the codebase and the
// participant's current circle role for the public snapshot projection. An
// erased person has an empty ID and name.
var listSessionParticipantsQuery = `
SELECT p.session_id::text, COALESCE((` + historysql.PersonID("p.user_id") + `)::text, ''),
       COALESCE(` + historysql.PersonName("p.user_id") + `, ''),
       COALESCE(cm.role, 'student'),
       p.first_joined_at, p.last_joined_at, p.last_left_at, p.reconnect_count,
       p.is_currently_present, p.removed_at, p.hand_raised_at
FROM session_participant_presence p
JOIN sessions s ON s.id = p.session_id
LEFT JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = p.user_id
WHERE p.session_id = $1::uuid
ORDER BY p.first_joined_at, p.user_id
`

const listActiveSessionsQuery = `
SELECT id::text, circle_id::text, actual_start
FROM sessions
WHERE circle_id = ANY($1::uuid[]) AND status = 'active' AND actual_start IS NOT NULL
ORDER BY actual_start, id
`
