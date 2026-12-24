package profile

const getProfileByUserIDQuery = `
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
    u.created_at,
    p.completed_at
FROM users u
LEFT JOIN profiles p ON p.user_id = u.id
WHERE u.id = $1 AND u.deleted_at IS NULL
`

// updateProfileFieldsByUserIDQuery updates only supplied fields via COALESCE.
// Parameters: $1=user_id, $2=full_name, $3=display_name, $4=bio, $5=country,
//
//	$6=phone, $7=preferred_language, $8=completed_at, $9=timezone,
//	$10=birth_year.
//
// Passing NULL for a parameter leaves the existing column value unchanged.
// avatar_url is never written (T156); erasure still clears it.
const updateProfileFieldsByUserIDQuery = `
INSERT INTO profiles (
    user_id,
    full_name,
    display_name,
    bio,
    country,
    phone,
    preferred_language,
    completed_at,
    timezone,
    birth_year,
    updated_at
) SELECT $1, $2, $3, $4, $5, $6, COALESCE($7, 'ar'), $8, COALESCE($9, 'UTC'), $10, NOW()
WHERE EXISTS (SELECT 1 FROM users WHERE id = $1::uuid AND deleted_at IS NULL)
ON CONFLICT (user_id) DO UPDATE SET
    full_name          = COALESCE($2, profiles.full_name),
    display_name       = COALESCE($3, profiles.display_name),
    bio                = COALESCE($4, profiles.bio),
    country            = COALESCE($5, profiles.country),
    phone              = COALESCE($6, profiles.phone),
    preferred_language = COALESCE($7, profiles.preferred_language),
    completed_at       = COALESCE($8, profiles.completed_at),
    timezone           = COALESCE($9, profiles.timezone),
    birth_year         = COALESCE($10, profiles.birth_year),
    updated_at         = NOW()
`

// acceptTermsQuery stores the accepted terms version and time on an open
// account. A repeat of the stored version changes nothing, so the first
// acceptance time stays (OQ-078). The second query tells a repeat from a
// closed account.
const acceptTermsQuery = `
UPDATE users
SET terms_version = $2, terms_accepted_at = NOW(), updated_at = NOW()
WHERE id = $1::uuid AND deleted_at IS NULL AND terms_version IS DISTINCT FROM $2
`

const openUserExistsQuery = `SELECT EXISTS (SELECT 1 FROM users WHERE id = $1::uuid AND deleted_at IS NULL)`
