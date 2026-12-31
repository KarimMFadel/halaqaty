package rbac

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/idempotency"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

// querier is satisfied by both *pgxpool.Pool and pgx.Tx.
type querier interface {
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}

// RoleInCircle returns the current membership role, or an empty string when
// the user is not a member. Archived circles still answer for retained
// members; this backs membership-only authorization (reads and moderation of
// a lingering active session). It implements the sessions authorization port.
func (r *Repository) RoleInCircle(ctx context.Context, circleID, userID string) (string, error) {
	var role string
	err := r.q.QueryRow(ctx, circleMemberRoleQuery, circleID, userID).Scan(&role)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil
	}
	if err != nil {
		return "", fmt.Errorf("read circle role: %w", err)
	}
	return role, nil
}

// ActiveRoleInCircle returns the membership role only when the circle has not
// been archived, or an empty string when the user is not a member or the
// circle is archived. It backs new-activity authorization: session
// create/start/join and realtime session-topic subscription (ADR-011).
func (r *Repository) ActiveRoleInCircle(ctx context.Context, circleID, userID string) (string, error) {
	var role string
	err := r.q.QueryRow(ctx, activeCircleMemberRoleQuery, circleID, userID).Scan(&role)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil
	}
	if err != nil {
		return "", fmt.Errorf("read active circle role: %w", err)
	}
	return role, nil
}

// ListCircleIDs returns the caller's active circle memberships for realtime
// topic authorization.
func (r *Repository) ListCircleIDs(ctx context.Context, userID string) ([]string, error) {
	rows, err := r.q.Query(ctx, circleIDsForUserQuery, userID)
	if err != nil {
		return nil, fmt.Errorf("list user circles: %w", err)
	}
	defer rows.Close()
	ids := []string{}
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan user circle: %w", err)
		}
		ids = append(ids, id)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate user circles: %w", err)
	}
	return ids, nil
}

// ListUserCircles returns the active circles a user belongs to.
func (r *Repository) ListUserCircles(ctx context.Context, userID, role string) ([]PublicCircleSummary, error) {
	rows, err := r.q.Query(ctx, listUserCirclesQuery, userID, role)
	if err != nil {
		return nil, fmt.Errorf("list user circles: %w", err)
	}
	defer rows.Close()
	result := []PublicCircleSummary{}
	for rows.Next() {
		var circle PublicCircleSummary
		if err := rows.Scan(&circle.ID, &circle.Name, &circle.Description, &circle.MaxCapacity, &circle.GenderRestriction, &circle.Language, &circle.JoinPolicy, &circle.CreatedAt); err != nil {
			return nil, fmt.Errorf("scan user circle: %w", err)
		}
		result = append(result, circle)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate user circles: %w", err)
	}
	return result, nil
}

// FindCircleByInviteCode returns the circle associated with an invite code.
func (r *Repository) FindCircleByInviteCode(ctx context.Context, inviteCode string) (Circle, error) {
	return r.scanCircle(ctx, findCircleByInviteCodeQuery, inviteCode)
}

// FindCircleByID returns a circle by its stable identifier.
func (r *Repository) FindCircleByID(ctx context.Context, circleID string) (Circle, error) {
	return r.scanCircle(ctx, findCircleByIDQuery, circleID)
}

// FindCircleByIDForUpdate returns a circle while holding its row lock in a transaction.
func (r *Repository) FindCircleByIDForUpdate(ctx context.Context, circleID string) (Circle, error) {
	return r.scanCircle(ctx, findCircleByIDForUpdateQuery, circleID)
}

func (r *Repository) scanCircle(ctx context.Context, query string, args ...any) (Circle, error) {
	var circle Circle
	err := r.q.QueryRow(ctx, query, args...).Scan(&circle.ID, &circle.Name, &circle.TeacherID, &circle.InviteCode, &circle.Description, &circle.Rules, &circle.MaxCapacity, &circle.IsPrivate, &circle.GenderRestriction, &circle.Language, &circle.GradingPolicy, &circle.JoinPolicy, &circle.IsArchived, &circle.CreatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return Circle{}, ErrCircleNotFound
	}
	if err != nil {
		return Circle{}, fmt.Errorf("find circle: %w", err)
	}
	return circle, nil
}

// ListPublicCircles returns only redacted active public circle projections.
func (r *Repository) ListPublicCircles(ctx context.Context, query, cursor string, limit int) ([]PublicCircleSummary, error) {
	if limit <= 0 || limit > 100 {
		limit = 50
	}
	rows, err := r.q.Query(ctx, listPublicCirclesQuery, query, cursor, limit)
	if err != nil {
		return nil, fmt.Errorf("list public circles: %w", err)
	}
	defer rows.Close()
	var result []PublicCircleSummary
	for rows.Next() {
		var circle PublicCircleSummary
		if err := rows.Scan(&circle.ID, &circle.Name, &circle.Description, &circle.MaxCapacity, &circle.GenderRestriction, &circle.Language, &circle.JoinPolicy, &circle.CreatedAt); err != nil {
			return nil, fmt.Errorf("scan public circle: %w", err)
		}
		result = append(result, circle)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate public circles: %w", err)
	}
	return result, nil
}

// UpdateCircle persists validated circle settings.
func (r *Repository) UpdateCircle(ctx context.Context, circleID, name string, settings CircleSettings) (Circle, error) {
	return r.scanCircle(ctx, updateCircleQuery, circleID, name, settings.Description, settings.Rules, settings.MaxCapacity, settings.IsPrivate, settings.GenderRestriction, settings.Language, settings.GradingPolicy, settings.JoinPolicy)
}

// RefreshInviteCode atomically replaces the current invite code.
func (r *Repository) RefreshInviteCode(ctx context.Context, circleID, inviteCode string) error {
	if _, err := r.q.Exec(ctx, refreshInviteCodeQuery, circleID, inviteCode); err != nil {
		return fmt.Errorf("refresh invite code: %w", err)
	}
	return nil
}

// RemoveMember removes only the active membership row and preserves circle
// history. It ends an ownership request that waits for the member.
func (r *Repository) RemoveMember(ctx context.Context, circleID, userID string) error {
	if _, err := r.q.Exec(ctx, removeCircleMemberQuery, circleID, userID); err != nil {
		return fmt.Errorf("remove circle member: %w", err)
	}
	return r.cancelBrokenOwnershipTransfer(ctx, circleID)
}

// LockArchive keeps queue and grade changes out of the circle until the
// transaction ends. Take it before any row lock: those changes hold the shared
// side while they wait for session, user, and circle rows.
func (r *Repository) LockArchive(ctx context.Context, circleID string) error {
	if _, err := r.q.Exec(ctx, lockCircleArchiveQuery, circleID); err != nil {
		return fmt.Errorf("lock circle archive: %w", err)
	}
	return nil
}

// HasActiveSession reports whether the circle has a running session. Call it
// while holding the circle lock when the answer guards a write.
func (r *Repository) HasActiveSession(ctx context.Context, circleID string) (bool, error) {
	var active bool
	if err := r.q.QueryRow(ctx, hasActiveSessionQuery, circleID).Scan(&active); err != nil {
		return false, fmt.Errorf("check active circle session: %w", err)
	}
	return active, nil
}

// ArchiveCircle marks a circle retired without deleting any data, and cancels
// its waiting join requests (ADR-039).
func (r *Repository) ArchiveCircle(ctx context.Context, circleID string) error {
	if _, err := r.q.Exec(ctx, archiveCircleQuery, circleID); err != nil {
		return fmt.Errorf("archive circle: %w", err)
	}
	if _, err := r.q.Exec(ctx, cancelCircleJoinRequestsQuery, circleID); err != nil {
		return fmt.Errorf("cancel join requests of archived circle: %w", err)
	}
	return nil
}

// IsMember reports whether userID is an active member of circleID.
func (r *Repository) IsMember(ctx context.Context, circleID, userID string) (bool, error) {
	var role string
	err := r.q.QueryRow(ctx, isMemberQuery, circleID, userID).Scan(&role)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, fmt.Errorf("check circle membership: %w", err)
	}
	return true, nil
}

// MembershipStartedAt returns the current membership period start.
func (r *Repository) MembershipStartedAt(ctx context.Context, circleID, userID string) (time.Time, error) {
	var joined time.Time
	if err := r.q.QueryRow(ctx, membershipStartedAtQuery, circleID, userID).Scan(&joined); err != nil {
		return time.Time{}, fmt.Errorf("load membership period: %w", err)
	}
	return joined, nil
}

// ListMembers returns all members of a circle with their display names and roles.
func (r *Repository) ListMembers(ctx context.Context, circleID string) ([]CircleMember, error) {
	rows, err := r.q.Query(ctx, listCircleMembersQuery, circleID)
	if err != nil {
		return nil, fmt.Errorf("list circle members: %w", err)
	}
	defer rows.Close()
	var members []CircleMember
	for rows.Next() {
		var member CircleMember
		if err := rows.Scan(&member.UserID, &member.DisplayName, &member.Role, &member.JoinedAt); err != nil {
			return nil, fmt.Errorf("scan circle member: %w", err)
		}
		members = append(members, member)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate circle members: %w", err)
	}
	return members, nil
}

// Repository is the PostgreSQL persistence boundary for circle RBAC data.
type Repository struct {
	pool          *pgxpool.Pool
	q             querier
	notifications *notifications.Repository
}

// NewRepository constructs a circle RBAC repository.
func NewRepository(pool *pgxpool.Pool) *Repository {
	return &Repository{pool: pool, q: pool}
}

// SetNotificationRepository enables atomic circle lifecycle notice projections.
func (r *Repository) SetNotificationRepository(repository *notifications.Repository) {
	r.notifications = repository
}

// InTx returns a repository that reads and writes through the caller's open
// transaction, so that the caller needs no second connection. It cannot open a
// transaction of its own.
func (r *Repository) InTx(tx pgx.Tx) *Repository {
	return &Repository{q: tx, notifications: r.notifications}
}

// WithinTransaction runs fn against a transaction-scoped store and commits on
// success. It must only be called on the root repository, never inside fn.
func (r *Repository) WithinTransaction(ctx context.Context, fn func(Store) error) error {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin circle transaction: %w", err)
	}
	tx = r.notifications.WrapCreationTx(tx)
	defer func() { _ = tx.Rollback(ctx) }()

	if err := fn(r.InTx(tx)); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit circle transaction: %w", err)
	}
	return nil
}

// ProfileComplete reports whether the user finished the profile, date of birth
// included (ADR-040).
func (r *Repository) ProfileComplete(ctx context.Context, userID string) (bool, error) {
	var complete bool
	if err := r.q.QueryRow(ctx, profileCompleteQuery, userID).Scan(&complete); err != nil {
		return false, fmt.Errorf("check profile completion: %w", err)
	}
	return complete, nil
}

// UsersExist resolves which candidate IDs belong to registered users.
func (r *Repository) UsersExist(ctx context.Context, userIDs []string) (map[string]bool, error) {
	existing := make(map[string]bool, len(userIDs))
	for _, id := range userIDs {
		existing[id] = false
	}
	rows, err := r.q.Query(ctx, usersExistQuery, userIDs)
	if err != nil {
		return nil, fmt.Errorf("query users existence: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan user id: %w", err)
		}
		existing[id] = true
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate user ids: %w", err)
	}
	return existing, nil
}

// SearchUsers returns registered users matching a display-name query.
func (r *Repository) SearchUsers(ctx context.Context, query string, limit int) ([]UserSearchResult, error) {
	rows, err := r.q.Query(ctx, searchUsersQuery, query, limit)
	if err != nil {
		return nil, fmt.Errorf("search users: %w", err)
	}
	defer rows.Close()

	var users []UserSearchResult
	for rows.Next() {
		var user UserSearchResult
		if err := rows.Scan(&user.ID, &user.DisplayName); err != nil {
			return nil, fmt.Errorf("scan user search result: %w", err)
		}
		users = append(users, user)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate user search results: %w", err)
	}
	return users, nil
}

// LockUser serializes membership-limit checks for one user.
func (r *Repository) LockUser(ctx context.Context, userID string) error {
	var id string
	if err := r.q.QueryRow(ctx, lockUserQuery, userID).Scan(&id); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrMemberNotFound
		}
		return fmt.Errorf("lock user: %w", err)
	}
	return nil
}

// LockInviter serializes invitation acceptance with account closure while allowing foreign key checks.
func (r *Repository) LockInviter(ctx context.Context, userID string) error {
	var id string
	if err := r.q.QueryRow(ctx, lockInviterQuery, userID).Scan(&id); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrMemberNotFound
		}
		return fmt.Errorf("lock inviter: %w", err)
	}
	return nil
}

// TeacherCandidateIDs returns possible replacement teachers for a role change.
func (r *Repository) TeacherCandidateIDs(ctx context.Context, circleID, excludingID string) ([]string, error) {
	rows, err := r.q.Query(ctx, teacherCandidateIDsQuery, circleID, excludingID)
	if err != nil {
		return nil, fmt.Errorf("list teacher candidates: %w", err)
	}
	defer rows.Close()
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan teacher candidate: %w", err)
		}
		ids = append(ids, id)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate teacher candidates: %w", err)
	}
	return ids, nil
}

// InsertCircle creates one circle owned by ownerID.
func (r *Repository) InsertCircle(ctx context.Context, name, ownerID, inviteCode string, settings CircleSettings) (Circle, error) {
	circle := Circle{Name: name, TeacherID: ownerID, InviteCode: inviteCode, Description: settings.Description, Rules: settings.Rules, MaxCapacity: settings.MaxCapacity, IsPrivate: settings.IsPrivate, GenderRestriction: settings.GenderRestriction, Language: settings.Language, GradingPolicy: settings.GradingPolicy, JoinPolicy: settings.JoinPolicy}
	err := r.q.QueryRow(ctx, insertCircleQuery, name, ownerID, inviteCode, settings.Description, settings.Rules, settings.MaxCapacity, settings.IsPrivate, settings.GenderRestriction, settings.Language, settings.GradingPolicy, settings.JoinPolicy).Scan(&circle.ID, &circle.CreatedAt)
	if err != nil {
		return Circle{}, fmt.Errorf("insert circle: %w", err)
	}
	return circle, nil
}

// CreateOnce runs create once for each key of the actor. It must be called
// inside WithinTransaction.
func (r *Repository) CreateOnce(ctx context.Context, actorID, key, operation string, content any, create func() (string, error)) (string, bool, error) {
	return idempotency.CreateOnce(ctx, r.q, actorID, key, operation, content, create)
}

// InsertMember adds one membership; existing memberships keep their role. It
// also ends the person's waiting join request for the circle (ADR-039).
func (r *Repository) InsertMember(ctx context.Context, circleID, userID, role string) error {
	if _, err := r.q.Exec(ctx, insertCircleMemberQuery, circleID, userID, role); err != nil {
		return fmt.Errorf("insert circle member: %w", err)
	}
	if _, err := r.q.Exec(ctx, endMemberJoinRequestQuery, circleID, userID); err != nil {
		return fmt.Errorf("end member join request: %w", err)
	}
	return nil
}

// CircleExists reports whether the circle row exists.
func (r *Repository) CircleExists(ctx context.Context, circleID string) (bool, error) {
	var exists bool
	if err := r.q.QueryRow(ctx, circleExistsQuery, circleID).Scan(&exists); err != nil {
		return false, fmt.Errorf("check circle existence: %w", err)
	}
	return exists, nil
}

// LockMembers locks and returns the full membership set of one circle.
func (r *Repository) LockMembers(ctx context.Context, circleID string) ([]Member, error) {
	rows, err := r.q.Query(ctx, lockCircleMembersQuery, circleID)
	if err != nil {
		return nil, fmt.Errorf("lock circle members: %w", err)
	}
	defer rows.Close()

	var members []Member
	for rows.Next() {
		var member Member
		if err := rows.Scan(&member.UserID, &member.Role, &member.Closed); err != nil {
			return nil, fmt.Errorf("scan circle member: %w", err)
		}
		members = append(members, member)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate circle members: %w", err)
	}
	return members, nil
}

// CountActiveMemberships returns the user's active circle count.
func (r *Repository) CountActiveMemberships(ctx context.Context, userID string) (int, error) {
	var count int
	if err := r.q.QueryRow(ctx, countActiveMembershipsQuery, userID).Scan(&count); err != nil {
		return 0, fmt.Errorf("count active memberships: %w", err)
	}
	return count, nil
}

// UpdateMemberRole applies a validated role change to one membership. It ends an
// ownership request whose recipient is no longer staff.
func (r *Repository) UpdateMemberRole(ctx context.Context, circleID, userID, role string) error {
	if _, err := r.q.Exec(ctx, updateCircleMemberRoleQuery, circleID, userID, role); err != nil {
		return fmt.Errorf("update circle member role: %w", err)
	}
	return r.cancelBrokenOwnershipTransfer(ctx, circleID)
}

// SetPrimaryTeacher updates the legacy circle teacher reference. It ends an
// ownership request that the former owner sent.
func (r *Repository) SetPrimaryTeacher(ctx context.Context, circleID, userID string) error {
	if _, err := r.q.Exec(ctx, setCircleTeacherIDQuery, circleID, userID); err != nil {
		return fmt.Errorf("update primary circle teacher: %w", err)
	}
	return r.cancelBrokenOwnershipTransfer(ctx, circleID)
}

// ReplacePendingInvitation supersedes the prior pending invitation before inserting its replacement.
func (r *Repository) ReplacePendingInvitation(ctx context.Context, circleID, inviterID, recipientID, role string) (CircleInvitation, error) {
	if _, err := r.q.Exec(ctx, supersedePendingCircleInvitationQuery, circleID, recipientID); err != nil {
		return CircleInvitation{}, fmt.Errorf("supersede pending circle invitation: %w", err)
	}
	invitation, err := scanCircleInvitation(r.q.QueryRow(ctx, insertCircleInvitationQuery, circleID, inviterID, recipientID, role))
	if err != nil {
		return CircleInvitation{}, fmt.Errorf("insert circle invitation: %w", err)
	}
	return invitation, nil
}

// ListPendingCircleInvitations returns pending invitations for one circle.
func (r *Repository) ListPendingCircleInvitations(ctx context.Context, circleID string) ([]CircleInvitation, error) {
	return r.listCircleInvitations(ctx, listPendingCircleInvitationsQuery, circleID)
}

// ListPendingUserInvitations returns active-circle invitations addressed to one user.
func (r *Repository) ListPendingUserInvitations(ctx context.Context, userID string) ([]CircleInvitation, error) {
	return r.listCircleInvitations(ctx, listPendingUserInvitationsQuery, userID)
}

func (r *Repository) listCircleInvitations(ctx context.Context, query, userID string) ([]CircleInvitation, error) {
	rows, err := r.q.Query(ctx, query, userID)
	if err != nil {
		return nil, fmt.Errorf("list pending circle invitations: %w", err)
	}
	defer rows.Close()
	invitations := make([]CircleInvitation, 0)
	for rows.Next() {
		invitation, scanErr := scanCircleInvitation(rows)
		if scanErr != nil {
			return nil, fmt.Errorf("scan circle invitation: %w", scanErr)
		}
		invitations = append(invitations, invitation)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate circle invitations: %w", err)
	}
	return invitations, nil
}

// FindInvitation returns an invitation by its opaque ID.
func (r *Repository) FindInvitation(ctx context.Context, invitationID string) (CircleInvitation, error) {
	invitation, err := scanCircleInvitation(r.q.QueryRow(ctx, findCircleInvitationQuery, invitationID))
	if errors.Is(err, pgx.ErrNoRows) {
		return CircleInvitation{}, ErrInvitationNotFound
	}
	if err != nil {
		return CircleInvitation{}, fmt.Errorf("find circle invitation: %w", err)
	}
	return invitation, nil
}

// LockInvitation locks one invitation scoped to its circle.
func (r *Repository) LockInvitation(ctx context.Context, circleID, invitationID string) (CircleInvitation, error) {
	invitation, err := scanCircleInvitation(r.q.QueryRow(ctx, lockCircleInvitationQuery, circleID, invitationID))
	if errors.Is(err, pgx.ErrNoRows) {
		return CircleInvitation{}, ErrInvitationNotFound
	}
	if err != nil {
		return CircleInvitation{}, fmt.Errorf("lock circle invitation: %w", err)
	}
	return invitation, nil
}

// SetInvitationState resolves one pending invitation.
func (r *Repository) SetInvitationState(ctx context.Context, invitationID, state string) error {
	result, err := r.q.Exec(ctx, setCircleInvitationStateQuery, invitationID, state)
	if err != nil {
		return fmt.Errorf("resolve circle invitation: %w", err)
	}
	if result.RowsAffected() != 1 {
		return ErrInvitationConflict
	}
	return nil
}

func scanCircleInvitation(row pgx.Row) (CircleInvitation, error) {
	var invitation CircleInvitation
	err := row.Scan(
		&invitation.ID, &invitation.CircleID, &invitation.InviterUserID,
		&invitation.RecipientUserID, &invitation.Role, &invitation.State,
		&invitation.CreatedAt, &invitation.ResolvedAt,
	)
	return invitation, err
}

// ActiveMembership is one active circle of a user, with their role in it.
type ActiveMembership struct {
	CircleID   string
	CircleName string
	Role       string
}

// ListActiveMemberships returns the user's active circles by name.
func (r *Repository) ListActiveMemberships(ctx context.Context, userID string) ([]ActiveMembership, error) {
	rows, err := r.q.Query(ctx, listActiveMembershipsQuery, userID)
	if err != nil {
		return nil, fmt.Errorf("list active memberships: %w", err)
	}
	memberships, err := pgx.CollectRows(rows, pgx.RowToStructByPos[ActiveMembership])
	if err != nil {
		return nil, fmt.Errorf("read active memberships: %w", err)
	}
	return memberships, nil
}
