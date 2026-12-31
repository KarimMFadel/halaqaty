package rbac

// circleMemberRoleQuery returns one active membership role, including
// membership in an archived circle. It backs membership-only authorization
// such as moderation and reads of a lingering active session.
const circleMemberRoleQuery = `
SELECT cm.role
FROM circle_members cm
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE cm.circle_id = $1::uuid AND cm.user_id = $2::uuid
LIMIT 1`

// activeCircleMemberRoleQuery returns the membership role only while the
// circle has not been archived; archived circles answer with no row so
// new-activity authorization fails closed (ADR-011, F-005 edge cases).
const activeCircleMemberRoleQuery = `
SELECT cm.role
FROM circle_members cm
JOIN circles c ON c.id = cm.circle_id
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE cm.circle_id = $1::uuid AND cm.user_id = $2::uuid
  AND c.is_archived = FALSE
LIMIT 1`

const circleIDsForUserQuery = `
SELECT cm.circle_id::text
FROM circle_members cm
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE cm.user_id = $1::uuid
ORDER BY cm.circle_id`

// insertCircleQuery creates the circle row; the owner is stored in teacher_id.
const insertCircleQuery = `
INSERT INTO circles (name, teacher_id, invite_code, description, rules, max_capacity, is_private, gender_restriction, language, grading_policy, join_policy)
VALUES ($1, $2::uuid, $3, $4, $5, $6, $7, $8, $9, $10, COALESCE(NULLIF($11, ''), 'open'))
RETURNING id::text, created_at
`

const listUserCirclesQuery = `
SELECT c.id::text, c.name, c.description, c.max_capacity,
       c.gender_restriction, c.language, c.join_policy, c.created_at
FROM circle_members cm
JOIN circles c ON c.id = cm.circle_id
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE cm.user_id = $1::uuid
  AND c.is_archived = FALSE
  AND ($2 = '' OR cm.role = $2)
ORDER BY cm.joined_at ASC, c.id ASC
`

// insertCircleMemberQuery adds one membership; replays keep the existing role.
const insertCircleMemberQuery = `
INSERT INTO circle_members (circle_id, user_id, role)
VALUES ($1::uuid, $2::uuid, $3)
ON CONFLICT (circle_id, user_id) DO NOTHING
`

// usersExistQuery resolves which of the candidate user IDs are registered.
const usersExistQuery = `
SELECT id::text
FROM users
WHERE id = ANY($1::uuid[]) AND deleted_at IS NULL
`

const searchUsersQuery = `
SELECT u.id::text, COALESCE(p.display_name, p.full_name)
FROM users u
JOIN profiles p ON p.user_id = u.id
WHERE u.deleted_at IS NULL
  AND COALESCE(p.display_name, p.full_name) ILIKE '%' || $1 || '%' ESCAPE E'\\'
ORDER BY COALESCE(p.display_name, p.full_name), u.id
LIMIT $2
`

// lockUserQuery serializes membership changes of one user with each other and
// with account closure. It must not be stronger than FOR NO KEY UPDATE: session
// start holds the circle while its foreign keys reference users, and FOR UPDATE
// would block those checks and deadlock.
const lockUserQuery = `
SELECT id::text
FROM users
WHERE id = $1::uuid AND deleted_at IS NULL
FOR NO KEY UPDATE
`

// profileCompleteQuery reports whether a person finished the profile with a
// date of birth. Only then may they create, join or accept a place in a circle
// (OQ-069, ADR-040).
const profileCompleteQuery = `
SELECT EXISTS (
    SELECT 1
    FROM profiles
    WHERE user_id = $1::uuid AND completed_at IS NOT NULL AND birth_year IS NOT NULL
)
`

const lockInviterQuery = `
SELECT id::text
FROM users
WHERE id = $1::uuid AND deleted_at IS NULL
FOR SHARE
`

// teacherCandidateIDsQuery reads potential successors before user and circle locks.
// Role membership is rechecked after the circle lock is acquired.
const teacherCandidateIDsQuery = `
SELECT user_id::text
FROM circle_members
WHERE circle_id = $1::uuid AND user_id <> $2::uuid AND role = 'teacher'
ORDER BY user_id
`

// circleExistsQuery reports whether the circle row exists.
const circleExistsQuery = `
SELECT EXISTS(SELECT 1 FROM circles WHERE id = $1::uuid)
`

const findCircleByInviteCodeQuery = `
SELECT id::text, name, teacher_id::text, invite_code, description, rules, max_capacity, is_private,
       gender_restriction, language, grading_policy, join_policy, is_archived, created_at
FROM circles
WHERE invite_code = $1
FOR UPDATE
`

const findCircleByIDQuery = `
SELECT id::text, name, teacher_id::text, invite_code, description, rules, max_capacity, is_private,
       gender_restriction, language, grading_policy, join_policy, is_archived, created_at
FROM circles WHERE id = $1::uuid
`

const findCircleByIDForUpdateQuery = `
SELECT id::text, name, teacher_id::text, invite_code, description, rules, max_capacity, is_private,
       gender_restriction, language, grading_policy, join_policy, is_archived, created_at
FROM circles WHERE id = $1::uuid FOR UPDATE
`

const listPublicCirclesQuery = `
SELECT id::text, name, description, max_capacity, gender_restriction, language, join_policy, created_at
FROM circles
WHERE is_private = FALSE AND is_archived = FALSE
  AND ($1 = '' OR name ILIKE '%' || $1 || '%' ESCAPE E'\\')
  AND ($2 = '' OR id < $2::uuid)
ORDER BY id DESC
LIMIT $3
`

const updateCircleQuery = `
UPDATE circles
SET name = $2, description = $3, rules = $4, max_capacity = $5, is_private = $6,
    gender_restriction = $7, language = $8, grading_policy = $9, join_policy = COALESCE(NULLIF($10, ''), join_policy), updated_at = NOW()
WHERE id = $1::uuid
RETURNING id::text, name, teacher_id::text, invite_code, description, rules, max_capacity, is_private,
          gender_restriction, language, grading_policy, join_policy, is_archived, created_at
`

const refreshInviteCodeQuery = `
UPDATE circles SET invite_code = $2, updated_at = NOW() WHERE id = $1::uuid
`

const removeCircleMemberQuery = `
DELETE FROM circle_members WHERE circle_id = $1::uuid AND user_id = $2::uuid
`

// lockCircleArchiveQuery waits for running queue and grade changes of the circle
// and keeps new ones out. The shared side is lockSessionCircleOpenQuery in the
// queue package; both build the key from the canonical UUID text.
const lockCircleArchiveQuery = `
SELECT pg_advisory_xact_lock(hashtextextended('circle-archive:' || $1::uuid::text, 0))
`

// hasActiveSessionQuery takes no session lock: session start activates only
// while holding the circle lock, so a caller that already holds it sees every
// start that committed first (ADR-011).
const hasActiveSessionQuery = `
SELECT EXISTS (SELECT 1 FROM sessions WHERE circle_id = $1::uuid AND status = 'active')
`

const archiveCircleQuery = `
UPDATE circles SET is_archived = TRUE, updated_at = NOW() WHERE id = $1::uuid
`

// isMemberQuery checks if a user belongs to a circle, returning their role.
const isMemberQuery = `
SELECT cm.role
FROM circle_members cm
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE cm.circle_id = $1::uuid AND cm.user_id = $2::uuid
LIMIT 1
`

const membershipStartedAtQuery = `SELECT cm.joined_at FROM circle_members cm JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL WHERE cm.circle_id = $1::uuid AND cm.user_id = $2::uuid LIMIT 1`

const listCircleMembersQuery = `
SELECT
    cm.user_id::text,
    COALESCE(NULLIF(BTRIM(p.display_name), ''), NULLIF(BTRIM(p.full_name), ''), 'Member'),
    cm.role,
    cm.joined_at
FROM circle_members cm
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
LEFT JOIN profiles p ON p.user_id = cm.user_id
WHERE cm.circle_id = $1::uuid
ORDER BY cm.joined_at ASC
`

const countActiveMembershipsQuery = `
SELECT COUNT(*)
FROM circle_members cm
JOIN circles c ON c.id = cm.circle_id
WHERE cm.user_id = $1::uuid
  AND c.is_archived = FALSE
`

// lockCircleMembersQuery locks the full membership set of one circle for a
// role-change transaction. ORDER BY keeps lock acquisition deterministic so
// concurrent role changes serialize instead of deadlocking.
const lockCircleMembersQuery = `
SELECT cm.user_id::text, cm.role, u.deleted_at IS NOT NULL
FROM circle_members cm
JOIN users u ON u.id = cm.user_id
WHERE cm.circle_id = $1::uuid
ORDER BY cm.user_id
FOR UPDATE OF cm
`

// updateCircleMemberRoleQuery applies a validated role change.
const updateCircleMemberRoleQuery = `
UPDATE circle_members
SET role = $3, updated_at = NOW()
WHERE circle_id = $1::uuid
  AND user_id = $2::uuid
`

const setCircleTeacherIDQuery = `
UPDATE circles
SET teacher_id = $2::uuid, updated_at = NOW()
WHERE id = $1::uuid
`

const supersedePendingCircleInvitationQuery = `
UPDATE circle_invitations
SET state = 'superseded', resolved_at = NOW()
WHERE circle_id = $1::uuid
  AND recipient_user_id = $2::uuid
  AND state = 'pending'
`

const insertCircleInvitationQuery = `
INSERT INTO circle_invitations (circle_id, inviter_user_id, recipient_user_id, role)
VALUES ($1::uuid, $2::uuid, $3::uuid, $4)
RETURNING id::text, circle_id::text, inviter_user_id::text, recipient_user_id::text,
          role, state, created_at, resolved_at
`

const listPendingCircleInvitationsQuery = `
SELECT id::text, circle_id::text, inviter_user_id::text, recipient_user_id::text,
       role, state, created_at, resolved_at
FROM circle_invitations
WHERE circle_id = $1::uuid AND state = 'pending'
ORDER BY created_at DESC, id DESC
`

const listPendingUserInvitationsQuery = `
SELECT i.id::text, i.circle_id::text, i.inviter_user_id::text, i.recipient_user_id::text,
       i.role, i.state, i.created_at, i.resolved_at
FROM circle_invitations i
JOIN circles c ON c.id = i.circle_id
JOIN users u ON u.id = i.recipient_user_id AND u.deleted_at IS NULL
WHERE i.recipient_user_id = $1::uuid AND i.state = 'pending' AND c.is_archived = FALSE
ORDER BY i.created_at DESC, i.id DESC
`

const findCircleInvitationQuery = `
SELECT id::text, circle_id::text, inviter_user_id::text, recipient_user_id::text,
       role, state, created_at, resolved_at
FROM circle_invitations
WHERE id = $1::uuid
`

const lockCircleInvitationQuery = `
SELECT id::text, circle_id::text, inviter_user_id::text, recipient_user_id::text,
       role, state, created_at, resolved_at
FROM circle_invitations
WHERE circle_id = $1::uuid AND id = $2::uuid
FOR UPDATE
`

const setCircleInvitationStateQuery = `
UPDATE circle_invitations
SET state = $2, resolved_at = NOW()
WHERE id = $1::uuid AND state = 'pending'
`

// ownershipTransferSelect computes the state people see. A stored pending row is
// valid only while it is unexpired, the circle is active and still owned by the
// sender, both accounts are open, and the recipient is still staff there. A
// change that breaks this cancels the row, so a cancelled request whose
// recipient can no longer take the circle also reads as unavailable.
const ownershipTransferSelect = `
SELECT t.id::text, t.circle_id::text, c.name,
       t.from_user_id::text, COALESCE(NULLIF(BTRIM(sp.display_name), ''), NULLIF(BTRIM(sp.full_name), ''), 'Member'),
       t.to_user_id::text, COALESCE(NULLIF(BTRIM(rp.display_name), ''), NULLIF(BTRIM(rp.full_name), ''), 'Member'),
       CASE WHEN t.state NOT IN ('pending', 'cancelled') THEN t.state
            WHEN t.expires_at <= NOW() THEN CASE t.state WHEN 'pending' THEN 'expired' ELSE t.state END
            WHEN NOT c.is_archived AND c.teacher_id = t.from_user_id
                 AND sender.deleted_at IS NULL AND recipient.deleted_at IS NULL
                 AND EXISTS (SELECT 1 FROM circle_members m
                             WHERE m.circle_id = t.circle_id AND m.user_id = t.to_user_id
                               AND m.role IN ('teacher', 'supervisor')) THEN t.state
            ELSE 'unavailable' END AS shown_state,
       t.created_at, t.expires_at
FROM circle_ownership_transfers t
JOIN circles c ON c.id = t.circle_id
JOIN users sender ON sender.id = t.from_user_id
JOIN users recipient ON recipient.id = t.to_user_id
LEFT JOIN profiles sp ON sp.user_id = t.from_user_id
LEFT JOIN profiles rp ON rp.user_id = t.to_user_id
`

const findOwnershipTransferQuery = ownershipTransferSelect + `WHERE t.id = $1::uuid`

const pendingOwnershipTransferQuery = ownershipTransferSelect + `WHERE t.circle_id = $1::uuid AND t.state = 'pending'`

const listReceivedOwnershipTransfersQuery = `SELECT * FROM (` + ownershipTransferSelect + `
WHERE t.to_user_id = $1::uuid AND t.state = 'pending') received
WHERE shown_state = 'pending'
ORDER BY created_at DESC, id DESC`

// ownedCircleTransfersQuery reads the last request of each circle to settle. It
// skips an answer that gave the circle away before it came back, and never
// names an erased person.
const ownedCircleTransfersQuery = ownershipTransferSelect + `
WHERE c.teacher_id = $1::uuid AND NOT c.is_archived
  AND t.from_user_id = $1::uuid AND t.state <> 'accepted' AND recipient.erased_at IS NULL
  AND NOT EXISTS (SELECT 1 FROM circle_ownership_transfers later
                  WHERE later.circle_id = t.circle_id AND later.created_at > t.created_at)
`

const lockOwnershipTransferQuery = `
SELECT 1 FROM circle_ownership_transfers WHERE id = $1::uuid FOR UPDATE
`

// insertOwnershipTransferQuery uses hours, so that 7 days do not depend on the
// time zone of the database session.
const insertOwnershipTransferQuery = `
INSERT INTO circle_ownership_transfers (circle_id, from_user_id, to_user_id, expires_at)
VALUES ($1::uuid, $2::uuid, $3::uuid, NOW() + INTERVAL '168 hours')
RETURNING id::text
`

// cancelBrokenOwnershipTransferQuery ends a circle's waiting request once its
// sender no longer owns the circle or its recipient is no longer staff there.
// Otherwise it would become valid again when that is undone.
const cancelBrokenOwnershipTransferQuery = `
UPDATE circle_ownership_transfers t
SET state = 'cancelled', resolved_at = NOW()
FROM circles c
WHERE t.circle_id = $1::uuid AND c.id = t.circle_id
  AND t.state = 'pending' AND t.expires_at > NOW()
  AND (c.teacher_id <> t.from_user_id
       OR NOT EXISTS (SELECT 1 FROM circle_members m
                      WHERE m.circle_id = t.circle_id AND m.user_id = t.to_user_id
                        AND m.role IN ('teacher', 'supervisor')))
`

const resolveOwnershipTransferQuery = `
UPDATE circle_ownership_transfers
SET state = $2, resolved_at = NOW()
WHERE id = $1::uuid AND state = 'pending'
`

const listActiveMembershipsQuery = `
SELECT c.id::text, c.name, cm.role
FROM circle_members cm
JOIN circles c ON c.id = cm.circle_id
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE cm.user_id = $1::uuid AND c.is_archived = FALSE
ORDER BY c.name, c.id
`
