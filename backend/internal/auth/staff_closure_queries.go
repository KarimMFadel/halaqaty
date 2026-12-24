package auth

// accountToCloseQuery reads an account whatever its state; an erased one is
// not there to close.
const accountToCloseQuery = `
SELECT firebase_uid
FROM users
WHERE id = $1::uuid AND erased_at IS NULL AND firebase_uid IS NOT NULL
`

const lockAccountToCloseQuery = `
SELECT firebase_uid, is_staff, closed_by_staff_at IS NOT NULL
FROM users
WHERE id = $1::uuid AND erased_at IS NULL AND firebase_uid IS NOT NULL
FOR NO KEY UPDATE
`

const lockAccountStronglyQuery = `
SELECT 1 FROM users WHERE id = $1::uuid FOR UPDATE
`

// closeAccountByStaffQuery keeps an earlier closing time and erasure date. An
// account that this closes has both times equal, which reopening reads.
const closeAccountByStaffQuery = `
UPDATE users
SET deleted_at = COALESCE(deleted_at, NOW()), closed_by_staff_at = NOW(), updated_at = NOW()
WHERE id = $1::uuid
`

// reopenAccountByStaffQuery opens the account only when the staff closure is
// what closed it. A person who had paused the account, or asked for deletion,
// returns to that state.
const reopenAccountByStaffQuery = `
UPDATE users
SET deleted_at = CASE WHEN deleted_at = closed_by_staff_at AND erase_after IS NULL THEN NULL ELSE deleted_at END,
    closed_by_staff_at = NULL, updated_at = NOW()
WHERE id = $1::uuid AND closed_by_staff_at IS NOT NULL
  AND erased_at IS NULL AND (erase_after IS NULL OR erase_after > NOW())
`

// reopenOwnedCirclesQuery opens nothing while the owner still cannot sign in: an
// active circle cannot be taken over, so it would lose its owner at erasure.
const reopenOwnedCirclesQuery = `
UPDATE circles SET is_archived = FALSE, updated_at = NOW()
WHERE id = ANY($1::uuid[]) AND teacher_id = $2::uuid AND is_archived
  AND EXISTS (SELECT 1 FROM users WHERE id = $2::uuid AND deleted_at IS NULL)
RETURNING id
`

// openStaffClosureQuery reads what the closed person is told.
const openStaffClosureQuery = `
SELECT COALESCE(p.preferred_language, ''), COALESCE(a.reason, ''), COALESCE(a.explanation, '')
FROM users u
LEFT JOIN profiles p ON p.user_id = u.id
LEFT JOIN account_actions a ON a.user_id = u.id AND a.kind = 'closure' AND a.reversed_at IS NULL
WHERE u.id = $1::uuid
`

const requestErasureWhileClosedQuery = `
UPDATE users
SET erase_after = NOW() + INTERVAL '720 hours', keep_name = FALSE, updated_at = NOW()
WHERE id = $1::uuid
RETURNING erase_after
`

const emailClosedByStaffQuery = `
SELECT EXISTS (SELECT 1 FROM closed_email_fingerprints WHERE fingerprint = $1 AND expires_at > NOW())
`

// staffClosedEmailQuery returns the email only for an account closed by staff.
const staffClosedEmailQuery = `
SELECT email FROM users
WHERE id = $1::uuid AND closed_by_staff_at IS NOT NULL AND email IS NOT NULL
`

const keepClosedEmailQuery = `
INSERT INTO closed_email_fingerprints (fingerprint, expires_at)
VALUES ($1, NOW() + INTERVAL '1 year')
ON CONFLICT (fingerprint) DO UPDATE SET expires_at = EXCLUDED.expires_at
`

const deleteExpiredClosedEmailsQuery = `
DELETE FROM closed_email_fingerprints WHERE expires_at <= NOW()
`

const deleteAccountActionsQuery = `
DELETE FROM account_actions WHERE user_id = $1::uuid
`
