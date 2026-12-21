package auth

// closeAccountQuery ends access and erases nothing. 720 hours is exactly 30
// days, whatever the time zone of the database session.
const closeAccountQuery = `
UPDATE users
SET deleted_at = NOW(),
    erase_after = CASE WHEN $2::boolean THEN NOW() + INTERVAL '720 hours' END,
    keep_name = $3::boolean,
    updated_at = NOW()
WHERE id = $1::uuid
RETURNING erase_after
`

// hasWrittenAboutOthersQuery finds a grade, an assessment, a note, or a
// correction reason that this person put on somebody else's record.
const hasWrittenAboutOthersQuery = `
SELECT EXISTS (
    SELECT 1 FROM recitation_queue_entries
    WHERE resolved_by = $1::uuid AND student_id <> $1::uuid
      AND (grade IS NOT NULL OR teacher_notes IS NOT NULL)
) OR EXISTS (
    SELECT 1 FROM recitation_grade_changes g
    JOIN recitation_queue_entries e ON e.id = g.queue_entry_id
    WHERE g.changed_by = $1::uuid AND e.student_id <> $1::uuid
) OR EXISTS (
    SELECT 1 FROM surah_assessments
    WHERE assessed_by = $1::uuid AND student_id <> $1::uuid
) OR EXISTS (
    SELECT 1 FROM attendance_corrections
    WHERE actor_id = $1::uuid AND user_id <> $1::uuid AND excuse_decision_id IS NULL
)
`

const ownedCirclesToSettleQuery = `
SELECT c.id, c.name, EXISTS (
    SELECT 1 FROM sessions s WHERE s.circle_id = c.id AND s.status = 'active'
)
FROM circles c
WHERE c.teacher_id = $1::uuid AND NOT c.is_archived
ORDER BY c.name, c.id
`

// readAccountForSignInQuery reads the closure state of the account behind an
// identity. gone is true once erased or at the erasure date, by the database
// clock, even if the erasure job has not run.
const readAccountForSignInQuery = `
SELECT id::text, deleted_at, erase_after,
       erased_at IS NOT NULL OR COALESCE(erase_after <= NOW(), FALSE) AS gone
FROM users
WHERE firebase_uid = $1
`

const lockAccountForSignInQuery = readAccountForSignInQuery + `FOR UPDATE
`

// restoreAccountQuery reopens a closed account. The answer about the name is
// asked again at the next deletion.
const restoreAccountQuery = `
UPDATE users
SET deleted_at = NULL, erase_after = NULL, keep_name = FALSE, updated_at = NOW()
WHERE id = $1::uuid
`
