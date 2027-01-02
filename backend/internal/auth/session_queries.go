package auth

// upsertUserByFirebaseUIDQuery inserts a new user or refreshes the email on
// replay. The inserted flag uses the xmax = 0 idiom: a freshly inserted row
// has no transaction ID stamped on it, an updated (conflict) row does. A closed
// account returns no row. It keeps its UID until Firebase reports the identity
// as gone, so a token checked before the removal cannot create a new account.
const upsertUserByFirebaseUIDQuery = `
INSERT INTO users (firebase_uid, email)
VALUES ($1, $2)
ON CONFLICT (firebase_uid) DO UPDATE SET
    email = EXCLUDED.email,
    updated_at = NOW()
WHERE users.deleted_at IS NULL
RETURNING id, firebase_uid, email, created_at, updated_at, (xmax = 0) AS inserted
`

const lockActiveAccountQuery = `
SELECT firebase_uid
FROM users
WHERE id = $1::uuid AND deleted_at IS NULL
FOR UPDATE
`

const lockFirebaseUIDQuery = `
SELECT pg_advisory_xact_lock(hashtextextended($1, 0))
`

const getFirebaseUIDForActiveAccountQuery = `
SELECT firebase_uid
FROM users
WHERE id = $1::uuid AND deleted_at IS NULL
`

const hasActiveManagerCircleQuery = `
SELECT EXISTS (
    SELECT 1
    FROM circle_members cm
    JOIN circles c ON c.id = cm.circle_id
    WHERE cm.user_id = $1::uuid
      AND NOT c.is_archived
      AND cm.role IN ('teacher', 'supervisor')
) OR EXISTS (
    SELECT 1 FROM circles
    WHERE teacher_id = $1::uuid AND NOT is_archived
)
`

const hasActiveSessionParticipantQuery = `
SELECT EXISTS (
    SELECT 1
    FROM session_participant_presence p
    JOIN sessions s ON s.id = p.session_id
    WHERE p.user_id = $1::uuid
      AND p.removed_at IS NULL
      AND p.is_currently_present
      AND s.status = 'active'
)
`

const deleteUserSessionsQuery = `
DELETE FROM user_sessions WHERE user_id = $1::uuid
`

// markFirebaseIdentityRemovedQuery records, in updated_at, when Firebase
// confirmed the removal. Nothing else changes an erased account.
const markFirebaseIdentityRemovedQuery = `
UPDATE users
SET updated_at = NOW()
WHERE id = $1::uuid AND firebase_uid = $2 AND erased_at IS NOT NULL
`

// clearDeletedAccountFirebaseUIDQuery waits 10 minutes after the confirmed
// removal, by the database clock, so that a registration whose token was
// checked before it has finished on every server.
const clearDeletedAccountFirebaseUIDQuery = `
UPDATE users
SET firebase_uid = NULL, updated_at = NOW()
WHERE id = $1::uuid AND firebase_uid = $2 AND erased_at IS NOT NULL
  AND updated_at <= NOW() - INTERVAL '10 minutes'
`

// listPendingFirebaseDeletionsQuery selects on erased_at, never deleted_at: a
// deactivated or waiting person still needs their identity to return.
const listPendingFirebaseDeletionsQuery = `
SELECT id::text, firebase_uid
FROM users
WHERE erased_at IS NOT NULL AND firebase_uid IS NOT NULL
  AND ($1::uuid IS NULL OR id > $1::uuid)
ORDER BY id
LIMIT $2
`

// upsertProfileOnRegisterQuery writes the registration profile fields once.
// Replays (same Firebase UID) must not overwrite an existing profile.
const upsertProfileOnRegisterQuery = `
INSERT INTO profiles (user_id, display_name, preferred_language)
VALUES ($1, $2, $3)
ON CONFLICT (user_id) DO NOTHING
`

// getUserProfileByUserIDQuery projects the API UserProfile from users+profiles.
// The LEFT JOIN keeps pre-profile users readable; preferred_language falls
// back to the contract default.
const getUserProfileByUserIDQuery = `
SELECT
    u.id,
    u.firebase_uid,
    p.full_name,
    p.display_name,
    p.bio,
    p.country,
    p.avatar_url,
    p.phone,
    COALESCE(p.preferred_language, 'ar') AS preferred_language,
    COALESCE(p.timezone, 'UTC') AS timezone,
    p.birth_year,
    u.terms_version,
    u.is_staff,
    u.created_at
FROM users u
LEFT JOIN profiles p ON p.user_id = u.id
WHERE u.id = $1
  AND u.deleted_at IS NULL
`

const getUserByFirebaseUIDQuery = `
SELECT id, firebase_uid, email, created_at, updated_at
FROM users
WHERE firebase_uid = $1 AND deleted_at IS NULL
`

const getUserByEmailQuery = `
SELECT id, firebase_uid, email, created_at, updated_at
FROM users
WHERE email = $1 AND deleted_at IS NULL
`

const createEmptyProfileQuery = `
INSERT INTO profiles (user_id) VALUES ($1)
ON CONFLICT (user_id) DO NOTHING
`

// createSessionQuery stores as created_at when the person entered their
// credentials, from the token's auth_time. Both it and the reset time then come
// from Firebase's clock, and a sign-in checked before a reset but stored after
// it still counts as older.
const createSessionQuery = `
INSERT INTO user_sessions (
    session_id,
    user_id,
    device_name,
    last_activity_at,
    expires_at,
    revoked_at,
    updated_at,
    created_at
) VALUES ($1, $2, $3, $4, $5, NULL, NOW(), COALESCE($6, NOW()))
`

const revokeSessionsCreatedBeforeQuery = `
UPDATE user_sessions
SET revoked_at = NOW(), updated_at = NOW()
WHERE user_id = $1::uuid AND revoked_at IS NULL AND created_at < $2
`

// lockAccountQuery also locks a closed account.
const lockAccountQuery = `
SELECT 1 FROM users WHERE id = $1::uuid FOR UPDATE
`

const revokeAllSessionsQuery = `
UPDATE user_sessions
SET revoked_at = NOW(), updated_at = NOW()
WHERE user_id = $1::uuid AND revoked_at IS NULL
`

const deleteDeviceTokensCreatedBeforeQuery = `
DELETE FROM device_tokens
WHERE user_id = $1::uuid AND created_at < $2
`

const deleteAllDeviceTokensQuery = `
DELETE FROM device_tokens WHERE user_id = $1::uuid
`

// upsertDeviceTokenQuery locks the account, then the device session, in the
// order sign-in uses. Locking the session row, not only reading it, makes the
// query see a revocation that committed while it waited for the account. A new
// token takes the created_at of its session, to compare with a reset by the same
// clock.
const upsertDeviceTokenQuery = `
WITH active_user AS (
    SELECT u.id, s.created_at
    FROM users u
    JOIN user_sessions s ON s.user_id = u.id
    WHERE u.id = $1::uuid AND u.deleted_at IS NULL
      AND s.session_id = $5::uuid AND s.revoked_at IS NULL
    FOR UPDATE OF u, s
), registered AS (
INSERT INTO device_tokens (user_id, token, platform, device_label, created_at)
SELECT id, $2, $3, $4, created_at FROM active_user
ON CONFLICT (user_id, token) DO UPDATE SET
    platform = EXCLUDED.platform,
    device_label = EXCLUDED.device_label,
    last_seen_at = NOW()
RETURNING user_id
), woken AS (
    UPDATE notifications n
    SET delivery_state = 'pending_attempt', next_attempt_at = NOW()
    FROM registered r
    WHERE n.user_id = r.user_id
      AND n.delivery_state = 'pending_no_device'
      AND n.type NOT IN ('queue_next_soon', 'queue_your_turn')
      AND n.push_expires_at > NOW()
    RETURNING n.id
)
SELECT user_id FROM registered
`

const deleteDeviceTokenQuery = `
DELETE FROM device_tokens
WHERE user_id = $1::uuid AND token = $2
`

const getSessionByIDQuery = `
SELECT
    session_id,
    user_id,
    device_name,
    last_activity_at,
    expires_at,
    revoked_at,
    created_at,
    updated_at
FROM user_sessions
WHERE session_id = $1
`

const getSessionByIDAndUserIDQuery = `
SELECT
    session_id,
    user_id,
    device_name,
    last_activity_at,
    expires_at,
    revoked_at,
    created_at,
    updated_at
FROM user_sessions
WHERE session_id = $1
  AND user_id = $2
`

const getLocalUserIDByFirebaseUIDQuery = `
SELECT id::text
FROM users
WHERE firebase_uid = $1 AND deleted_at IS NULL
`

const touchSessionQuery = `
UPDATE user_sessions
SET
    last_activity_at = $2,
    updated_at = NOW()
WHERE session_id = $1
`

const revokeSessionQuery = `
UPDATE user_sessions
SET
    revoked_at = $2,
    updated_at = NOW()
WHERE session_id = $1
`

const getCircleMemberRoleQuery = `
SELECT cm.role
FROM circle_members cm
JOIN users u ON u.id = cm.user_id
WHERE cm.circle_id = $1::uuid
  AND cm.user_id = $2::uuid
  AND u.deleted_at IS NULL
`
