package auth

// lockDueAccountQuery checks the date again under the lock, so a restore that
// committed first wins. A row that somebody else holds is skipped: the next run
// takes it, and one busy account never delays the others.
const lockDueAccountQuery = `
SELECT keep_name
FROM users
WHERE id = $1::uuid AND erase_after <= NOW() AND erased_at IS NULL
FOR UPDATE SKIP LOCKED
`

const listDueErasuresQuery = `
SELECT id::text
FROM users
WHERE erase_after <= NOW() AND erased_at IS NULL
  AND ($1::uuid IS NULL OR id > $1::uuid)
ORDER BY id
LIMIT $2
`

// overdueErasuresQuery takes the accounts whose files are left, which the chat
// package knows.
const overdueErasuresQuery = `
SELECT count(*), COALESCE(EXTRACT(EPOCH FROM NOW() - min(erase_after)), 0)::bigint
FROM users
WHERE erase_after <= NOW()
  AND (erased_at IS NULL OR firebase_uid IS NOT NULL OR id = ANY($1::uuid[]))
`

const deleteProfileQuery = `
DELETE FROM profiles WHERE user_id = $1::uuid
`

// eraseProfileKeepingNameQuery leaves only the display name (FR-055).
const eraseProfileKeepingNameQuery = `
UPDATE profiles
SET full_name = NULL, country = NULL, phone = NULL, bio = NULL, avatar_url = NULL,
    completed_at = NULL, preferred_language = DEFAULT, timezone = DEFAULT, birth_year = NULL, updated_at = NOW()
WHERE user_id = $1::uuid
`

const deleteNotificationsQuery = `
DELETE FROM notifications WHERE user_id = $1::uuid
`

const deleteNotificationPreferencesQuery = `
DELETE FROM notification_preferences WHERE user_id = $1::uuid
`

const deleteUserDeviceTokensQuery = `
DELETE FROM device_tokens WHERE user_id = $1::uuid
`

const revokePendingInvitationsQuery = `
UPDATE circle_invitations
SET state = 'revoked', resolved_at = NOW()
WHERE (inviter_user_id = $1::uuid OR recipient_user_id = $1::uuid) AND state = 'pending'
`

// deleteJoinRequestsQuery removes every request the person made to join a
// circle (ADR-039).
const deleteJoinRequestsQuery = `
DELETE FROM circle_join_requests WHERE requester_user_id = $1::uuid
`

// forgetJoinRequestDecisionsQuery removes the person from the answers they gave
// to other people's requests; the answers stay on those people's records.
const forgetJoinRequestDecisionsQuery = `
UPDATE circle_join_requests SET resolved_by_user_id = NULL
WHERE resolved_by_user_id = $1::uuid
`

// The four queries below select on whose record it is, never on who wrote it:
// what the person wrote about others stays on those people's records (FR-057).
// They leave updated_at alone: a later time would mark the kept grade as changed
// and hide it from staff who left the circle earlier.

const eraseProgressNotesQuery = `
UPDATE memorization_progress SET notes = NULL
WHERE student_id = $1::uuid AND notes IS NOT NULL
`

const eraseQueueNotesQuery = `
UPDATE recitation_queue_entries SET teacher_notes = NULL
WHERE student_id = $1::uuid AND teacher_notes IS NOT NULL
`

const eraseGradeChangeNotesQuery = `
UPDATE recitation_grade_changes g
SET previous_notes = NULL, new_notes = NULL, notes_erased = TRUE
FROM recitation_queue_entries e
WHERE e.id = g.queue_entry_id AND e.student_id = $1::uuid
  AND (g.previous_notes IS NOT NULL OR g.new_notes IS NOT NULL)
`

const eraseAttendanceCorrectionReasonsQuery = `
UPDATE attendance_corrections SET reason = NULL
WHERE user_id = $1::uuid AND reason IS NOT NULL
`

// markAccountErasedQuery also erases the excuse reasons, by a trigger. The
// Firebase UID stays until Firebase reports the identity as gone.
const markAccountErasedQuery = `
UPDATE users
SET email = NULL, erased_at = NOW(), updated_at = NOW()
WHERE id = $1::uuid
`
