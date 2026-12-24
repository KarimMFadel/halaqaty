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

// deleteNextAssignmentsQuery is needed because the membership, whose end would
// delete them, stays after erasure (ADR-044).
const deleteNextAssignmentsQuery = `
DELETE FROM next_assignments WHERE student_id = $1::uuid
`

// markAccountErasedQuery also erases the excuse reasons, by a trigger, and the
// accepted terms (OQ-078). The Firebase UID stays until Firebase reports the
// identity as gone.
const markAccountErasedQuery = `
UPDATE users
SET email = NULL, terms_version = NULL, terms_accepted_at = NULL, is_staff = FALSE, erased_at = NOW(), updated_at = NOW()
WHERE id = $1::uuid
`

// listErasedForExportQuery takes people waiting for erasure and people erased
// in the last 35 days: no kept dump is older than 28 days, so no kept dump holds
// an older erasure. Deactivated accounts have no erasure date and are left out.
const listErasedForExportQuery = `
SELECT id::text, erase_after, keep_name
FROM users
WHERE erase_after IS NOT NULL
  AND (erased_at IS NULL OR erased_at >= NOW() - INTERVAL '35 days')
ORDER BY id
`

// reapplyErasureQuery marks a restored account for erasure again with the date
// from the list. An account erased in the dump is left alone.
const reapplyErasureQuery = `
UPDATE users
SET deleted_at = COALESCE(deleted_at, NOW()), erase_after = $2, keep_name = $3, updated_at = NOW()
WHERE id = $1::uuid AND erased_at IS NULL
`

// reopenErasedUploadsQuery makes the worker delete again any file that a
// file-store snapshot brought back.
const reopenErasedUploadsQuery = `
UPDATE chat_uploads c SET purged_at = NULL
FROM users o
WHERE o.id = c.uploader_id AND o.erased_at IS NOT NULL AND c.purged_at IS NOT NULL
`

// ownerErasedCircleMembersQuery lists the current members, with open
// accounts, of the archived circles the erased person owned, and whether each
// one is a teacher or supervisor.
const ownerErasedCircleMembersQuery = `
SELECT cm.circle_id, cm.user_id, cm.role IN ('teacher', 'supervisor')
FROM circles c
JOIN circle_members cm ON cm.circle_id = c.id
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE c.teacher_id = $1::uuid AND c.is_archived AND cm.user_id <> $1::uuid
ORDER BY cm.circle_id, cm.user_id
`

// reopenCancelledDeletionsQuery does what cancelling a deletion did for people
// who cancelled after the dump: the restore brought their request back. An
// account that app staff closed stays closed until they reverse it.
const reopenCancelledDeletionsQuery = `
UPDATE users
SET deleted_at = closed_by_staff_at, erase_after = NULL, keep_name = FALSE, updated_at = NOW()
WHERE id = ANY($1::uuid[]) AND erased_at IS NULL AND erase_after IS NOT NULL
`

// listedOwnedActiveCirclesQuery finds the circles a listed person still owns:
// the closure had transferred or archived them, and the restore lost that.
const listedOwnedActiveCirclesQuery = `
SELECT id, teacher_id FROM circles
WHERE teacher_id = ANY($1::uuid[]) AND NOT is_archived
ORDER BY id
`

// lockListedOwnedCirclesQuery locks those circles once their archive locks are
// held, keeping those still active and still owned by a listed person.
const lockListedOwnedCirclesQuery = `
SELECT id, teacher_id FROM circles
WHERE id = ANY($1::uuid[]) AND teacher_id = ANY($2::uuid[]) AND NOT is_archived
ORDER BY id
FOR UPDATE
`

const cancelCirclesOwnershipTransfersQuery = `
UPDATE circle_ownership_transfers
SET state = 'cancelled', resolved_at = NOW()
WHERE circle_id = ANY($1::uuid[]) AND state = 'pending'
`

// circleTakeoverNoticeRecipientsQuery lists the current teachers and
// supervisors of a circle, with open accounts, other than its owner.
const circleTakeoverNoticeRecipientsQuery = `
SELECT cm.user_id
FROM circle_members cm
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE cm.circle_id = $1::uuid AND cm.user_id <> $2::uuid AND cm.role IN ('teacher', 'supervisor')
ORDER BY cm.user_id
`
