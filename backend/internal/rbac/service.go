package rbac

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/idempotency"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

const (
	circleNameMinLen     = 2
	circleNameMaxLen     = 100
	userSearchMinLen     = 2
	userSearchMaxLen     = 100
	userSearchLimit      = 20
	publicCirclePageSize = 20
	// maxActiveMemberships is how many active circles one person may belong to
	// at once, in any role (FR-008).
	maxActiveMemberships = 10
	// defaultCircleCapacity is both the default and the largest student
	// capacity of a circle (FR-002).
	defaultCircleCapacity = 30
	minCircleCapacity     = 2
	// inviteCodeAlphabet excludes visually ambiguous characters; 32 symbols
	// divide 256 exactly, so byte-to-symbol mapping stays uniform.
	//
	// inviteCodeLength sets the keyspace for newly generated codes:
	// 32^12 ≈ 2^60, which defeats brute-force invite guessing even with
	// rate limiting as a backstop. Circles created before this change keep
	// their stored 4-symbol codes; isInviteCode still accepts that legacy
	// length so existing invite links keep working.
	inviteCodeAlphabet       = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	inviteCodeLength         = 12
	inviteCodePrefix         = "HLQ-"
	inviteGenerationAttempts = 3
	// inviteLinkBase is the public join-link origin shared by all invite responses.
	inviteLinkBase = "https://halaqaty.app/join/"
)

var (
	// ErrCircleNotFound is returned when the target circle does not exist.
	ErrCircleNotFound = errors.New("circle not found")
	// ErrMemberNotFound is returned when the target user is not a circle member.
	ErrMemberNotFound = errors.New("circle member not found")
	// ErrSelfRoleChange is returned when a manager targets their own membership.
	ErrSelfRoleChange = errors.New("members cannot change their own role")
	// ErrFinalTeacher is returned when a change would leave the circle without a teacher.
	ErrFinalTeacher = errors.New("circle must retain at least one teacher")
	// ErrForbidden is returned when the actor may not manage roles in the circle.
	ErrForbidden = errors.New("forbidden")
	// ErrAlreadyMember is returned when a user joins a circle they already belong to.
	ErrAlreadyMember             = errors.New("user is already a circle member")
	ErrCircleArchived            = errors.New("circle is archived")
	ErrCircleSessionActive       = errors.New("circle has an active session")
	ErrCircleFull                = errors.New("circle is full")
	ErrCircleLimit               = errors.New("user has reached the circle limit")
	ErrCirclePrivate             = errors.New("circle is private")
	ErrInvitationNotFound        = errors.New("circle invitation not found")
	ErrInvitationConflict        = errors.New("circle invitation is no longer pending")
	ErrTeacherInvitationRequired = errors.New("teacher role requires recipient acceptance")
	// ErrLastTeacherLeave is returned when the circle's last teacher tries to leave.
	ErrLastTeacherLeave = errors.New("the last teacher must hand over or archive the circle before leaving")
	// ErrOwnerLeave is returned when the circle's owner tries to leave: ownership
	// moves only by an accepted transfer, or the owner archives the circle (OQ-006).
	ErrOwnerLeave = errors.New("the owner must transfer ownership or archive the circle before leaving")
	// ErrOwnerProtected is returned when someone tries to demote or remove the
	// circle's owner: ownership moves only by an accepted transfer (OQ-006).
	ErrOwnerProtected = errors.New("the circle owner cannot be demoted or removed")
	// ErrProfileIncomplete is returned when a person who has not finished the
	// profile and date of birth tries to create, join or accept a place in a
	// circle. Membership is what opens chat and live sessions (ADR-040).
	ErrProfileIncomplete = errors.New("profile and date of birth are not complete")
)

// ValidationError carries field-level circle validation failures.
type ValidationError struct {
	Fields map[string]string
}

type activeUserShareLocker interface {
	LockInviter(context.Context, string) error
}

// Error returns a stable top-level validation message.
func (e *ValidationError) Error() string {
	return httpconst.ErrorMessageValidationFailed
}

// Store is the circle RBAC persistence contract.
type Store interface {
	WithinTransaction(ctx context.Context, fn func(tx Store) error) error
	UsersExist(ctx context.Context, userIDs []string) (map[string]bool, error)
	LockUser(ctx context.Context, userID string) error
	ProfileComplete(ctx context.Context, userID string) (bool, error)
	RoleInCircle(ctx context.Context, circleID, userID string) (string, error)
	TeacherCandidateIDs(ctx context.Context, circleID, excludingID string) ([]string, error)
	InsertCircle(ctx context.Context, name, ownerID, inviteCode string, settings CircleSettings) (Circle, error)
	InsertMember(ctx context.Context, circleID, userID, role string) error
	CreateOnce(ctx context.Context, actorID, key, operation string, content any, create func() (string, error)) (id string, replayed bool, err error)
	FindCircleByInviteCode(ctx context.Context, inviteCode string) (Circle, error)
	FindCircleByID(ctx context.Context, circleID string) (Circle, error)
	FindCircleByIDForUpdate(ctx context.Context, circleID string) (Circle, error)
	ListPublicCircles(ctx context.Context, query, cursor string, limit int) ([]PublicCircleSummary, error)
	ListUserCircles(ctx context.Context, userID, role string) ([]PublicCircleSummary, error)
	UpdateCircle(ctx context.Context, circleID, name string, settings CircleSettings) (Circle, error)
	RefreshInviteCode(ctx context.Context, circleID, inviteCode string) error
	RemoveMember(ctx context.Context, circleID, userID string) error
	LockArchive(ctx context.Context, circleID string) error
	HasActiveSession(ctx context.Context, circleID string) (bool, error)
	ArchiveCircle(ctx context.Context, circleID string) error
	ListMembers(ctx context.Context, circleID string) ([]CircleMember, error)
	IsMember(ctx context.Context, circleID, userID string) (bool, error)
	CircleExists(ctx context.Context, circleID string) (bool, error)
	LockMembers(ctx context.Context, circleID string) ([]Member, error)
	CountActiveMemberships(ctx context.Context, userID string) (int, error)
	UpdateMemberRole(ctx context.Context, circleID, userID, role string) error
	SearchUsers(ctx context.Context, query string, limit int) ([]UserSearchResult, error)
}

type circleInvitationStore interface {
	ReplacePendingInvitation(ctx context.Context, circleID, inviterID, recipientID, role string) (CircleInvitation, error)
	ListPendingCircleInvitations(ctx context.Context, circleID string) ([]CircleInvitation, error)
	ListPendingUserInvitations(ctx context.Context, userID string) ([]CircleInvitation, error)
	FindInvitation(ctx context.Context, invitationID string) (CircleInvitation, error)
	LockInvitation(ctx context.Context, circleID, invitationID string) (CircleInvitation, error)
	SetInvitationState(ctx context.Context, invitationID, state string) error
}

type circleTeacherStore interface {
	SetPrimaryTeacher(ctx context.Context, circleID, userID string) error
}

type circleNotificationProjector interface {
	ProjectStudentJoinedCircle(context.Context, string, string) error
	ProjectCircleArchived(context.Context, string) error
}

type circleInvitationNotificationProjector interface {
	ProjectCircleInvitation(context.Context, CircleInvitation) error
}

// ListCircles returns the authenticated user's active circle memberships.
func (s *Service) ListCircles(ctx context.Context, userID, role string) ([]PublicCircleSummary, error) {
	if role != "" && role != RoleStudent && role != RoleTeacher && role != RoleSupervisor {
		return nil, &ValidationError{Fields: map[string]string{"role": "invalid role"}}
	}
	circles, err := s.store.ListUserCircles(ctx, userID, role)
	if err != nil {
		return nil, fmt.Errorf("list user circles: %w", err)
	}
	if circles == nil {
		circles = []PublicCircleSummary{}
	}
	return circles, nil
}

// JoinCircle adds the authenticated user as a student using a circle invite
// code. A circle that needs approval answers with a waiting request instead.
func (s *Service) JoinCircle(ctx context.Context, userID, inviteCode string) (JoinResult, error) {
	inviteCode = strings.ToUpper(strings.TrimSpace(inviteCode))
	if !isInviteCode(inviteCode) {
		return JoinResult{}, &ValidationError{Fields: map[string]string{httpconst.FieldInviteCode: httpconst.ErrorMessageInviteCodeInvalid}}
	}

	return s.joinCircle(ctx, userID, JoinSourceLink, func(tx Store) (Circle, error) {
		return tx.FindCircleByInviteCode(ctx, inviteCode)
	})
}

// JoinPublicCircle adds the authenticated user as a student of an active public
// circle. A circle that needs approval answers with a waiting request instead.
func (s *Service) JoinPublicCircle(ctx context.Context, userID, circleID string) (JoinResult, error) {
	if !isUUID(circleID) {
		return JoinResult{}, &ValidationError{Fields: map[string]string{httpconst.FieldCircleID: httpconst.ErrorMessageCircleIDInvalid}}
	}
	return s.joinCircle(ctx, userID, JoinSourceDiscovery, func(tx Store) (Circle, error) {
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return Circle{}, err
		}
		if circle.IsPrivate {
			return Circle{}, ErrCirclePrivate
		}
		return circle, nil
	})
}

// joinCircle checks everything a join needs, so nobody waits for a request that
// could not be accepted (ADR-039), then joins or records the request.
func (s *Service) joinCircle(ctx context.Context, userID, source string, find func(Store) (Circle, error)) (JoinResult, error) {
	var circle Circle
	var request *JoinRequest
	err := s.store.WithinTransaction(ctx, func(tx Store) error {
		if err := tx.LockUser(ctx, userID); err != nil {
			return err
		}
		if err := requireCompleteProfile(ctx, tx, userID); err != nil {
			return err
		}
		found, err := find(tx)
		if err != nil {
			return err
		}
		if found.IsArchived {
			return ErrCircleArchived
		}
		members, err := tx.LockMembers(ctx, found.ID)
		if err != nil {
			return err
		}
		if _, exists := memberRole(members, userID); exists {
			return ErrAlreadyMember
		}
		if countStudents(members) >= circleCapacity(found) {
			return ErrCircleFull
		}
		membershipCount, err := tx.CountActiveMemberships(ctx, userID)
		if err != nil {
			return fmt.Errorf("count active memberships: %w", err)
		}
		if membershipCount >= maxActiveMemberships {
			return ErrCircleLimit
		}
		circle = found
		if found.JoinPolicy == JoinPolicyApproval {
			asked, err := askToJoin(ctx, tx, found, userID, source)
			request = &asked
			return err
		}
		if err := tx.InsertMember(ctx, found.ID, userID, RoleStudent); err != nil {
			return err
		}
		if projector, ok := tx.(circleNotificationProjector); ok {
			if err := projector.ProjectStudentJoinedCircle(ctx, found.ID, userID); err != nil {
				return fmt.Errorf("project student circle-join notification: %w", err)
			}
		}
		return nil
	})
	if err != nil {
		return JoinResult{}, fmt.Errorf("join circle: %w", err)
	}
	if request != nil {
		return JoinResult{Request: request}, nil
	}

	s.audit.Log(ctx, logging.CircleJoinEvent(userID, circle.ID))
	return JoinResult{CircleResponse: circleResponse(circle)}, nil
}

func circleResponse(circle Circle) CircleResponse {
	return CircleResponse{
		ID: circle.ID, Name: circle.Name, InviteCode: circle.InviteCode,
		InviteLink:  inviteLinkBase + circle.InviteCode,
		Description: circle.Description, Rules: circle.Rules, MaxCapacity: circle.MaxCapacity,
		IsPrivate: circle.IsPrivate, GenderRestriction: circle.GenderRestriction,
		Language: circle.Language, IsArchived: circle.IsArchived, CreatedAt: circle.CreatedAt,
		GradingPolicy: circle.GradingPolicy, JoinPolicy: circle.JoinPolicy,
	}
}

// AuditLogger records security-relevant circle events.
type AuditLogger interface {
	Log(ctx context.Context, event logging.AuditEvent)
}

// noopAuditLogger discards events when no audit logger is configured.
type noopAuditLogger struct{}

func (noopAuditLogger) Log(context.Context, logging.AuditEvent) {}

// DepartureObserver learns, after the commit, that someone left a circle or was
// removed from it. The sessions package implements it to drop that person from
// a live session of the circle; rbac does not import sessions (T100).
type DepartureObserver interface {
	MemberDeparted(ctx context.Context, circleID, userID string)
}

// Service groups circle role-management use cases.
type Service struct {
	store     Store
	audit     AuditLogger
	departure DepartureObserver
}

// SetDepartureObserver sets who is told about departures. It is best effort:
// a failure there never undoes the departure.
func (s *Service) SetDepartureObserver(observer DepartureObserver) {
	s.departure = observer
}

func (s *Service) memberDeparted(ctx context.Context, circleID, userID string) {
	if s.departure != nil {
		s.departure.MemberDeparted(ctx, circleID, userID)
	}
}

// NewService constructs a circle RBAC service.
func NewService(store Store, audit AuditLogger) *Service {
	if audit == nil {
		audit = noopAuditLogger{}
	}
	return &Service{store: store, audit: audit}
}

// SearchUsers returns registered users whose display name contains query.
func (s *Service) SearchUsers(ctx context.Context, query string) ([]UserSearchResult, error) {
	query = strings.TrimSpace(query)
	if length := utf8.RuneCountInString(query); length < userSearchMinLen || length > userSearchMaxLen {
		return nil, &ValidationError{Fields: map[string]string{
			httpconst.FieldQuery: httpconst.ErrorMessageUserSearchQueryInvalid,
		}}
	}
	query = strings.NewReplacer("\\", "\\\\", "%", "\\%", "_", "\\_").Replace(query)
	users, err := s.store.SearchUsers(ctx, query, userSearchLimit)
	if err != nil {
		return nil, fmt.Errorf("search users: %w", err)
	}
	if users == nil {
		users = []UserSearchResult{}
	}
	return users, nil
}

// DiscoverPublicCircles returns one redacted public-circle page.
func (s *Service) DiscoverPublicCircles(ctx context.Context, query, cursor string) (PublicCircleListResponse, error) {
	query = strings.TrimSpace(query)
	if utf8.RuneCountInString(query) > userSearchMaxLen {
		return PublicCircleListResponse{}, &ValidationError{Fields: map[string]string{httpconst.FieldDiscoverQuery: httpconst.ErrorMessageDiscoverQueryInvalid}}
	}
	query = strings.NewReplacer("\\", "\\\\", "%", "\\%", "_", "\\_").Replace(query)
	cursor = strings.TrimSpace(cursor)
	if cursor != "" && !isUUID(cursor) {
		return PublicCircleListResponse{}, &ValidationError{Fields: map[string]string{httpconst.FieldCursor: httpconst.ErrorMessageCursorInvalid}}
	}

	circles, err := s.store.ListPublicCircles(ctx, query, cursor, publicCirclePageSize+1)
	if err != nil {
		return PublicCircleListResponse{}, fmt.Errorf("discover public circles: %w", err)
	}
	response := PublicCircleListResponse{Data: circles}
	if len(circles) > publicCirclePageSize {
		response.Data = circles[:publicCirclePageSize]
		nextCursor := response.Data[len(response.Data)-1].ID
		response.NextCursor = &nextCursor
	}
	if response.Data == nil {
		response.Data = []PublicCircleSummary{}
	}
	return response, nil
}

// CreateCircle creates a circle and its initial memberships in one transaction.
// A repeated request with the same key answers with the circle it already made.
func (s *Service) CreateCircle(ctx context.Context, creatorID string, req CreateCircleRequest) (CircleResponse, error) {
	name, backupSupervisorID, fields := validateCreateCircleRequest(creatorID, req)
	settings, settingFields := normalizeCircleSettings(req)
	for field, message := range settingFields {
		fields[field] = message
	}

	if len(fields) == 0 {
		existenceFields, err := s.validateBackupSupervisorExists(ctx, backupSupervisorID)
		if err != nil {
			return CircleResponse{}, fmt.Errorf("validate circle assignees: %w", err)
		}
		fields = existenceFields
	}
	if len(fields) > 0 {
		return CircleResponse{}, &ValidationError{Fields: fields}
	}

	var circle Circle
	var replayed bool
	var err error
	for attempt := 0; attempt < inviteGenerationAttempts; attempt++ {
		inviteCode, generationErr := generateInviteCode()
		if generationErr != nil {
			return CircleResponse{}, generationErr
		}
		err = s.store.WithinTransaction(ctx, func(tx Store) error {
			userIDs := []string{creatorID}
			if backupSupervisorID != "" {
				userIDs = append(userIDs, backupSupervisorID)
			}
			sort.Strings(userIDs)
			for _, userID := range userIDs {
				if err := tx.LockUser(ctx, userID); err != nil {
					return fmt.Errorf("lock circle assignee: %w", err)
				}
			}
			if err := requireCompleteProfile(ctx, tx, creatorID); err != nil {
				return err
			}
			create := func() (string, error) {
				var createErr error
				circle, createErr = insertCircleWithMembers(ctx, tx, creatorID, backupSupervisorID, name, inviteCode, settings)
				return circle.ID, createErr
			}
			if req.IdempotencyKey == "" {
				_, err := create()
				return err
			}
			var id string
			var err error
			id, replayed, err = tx.CreateOnce(ctx, creatorID, req.IdempotencyKey, "create-circle", req, create)
			if err != nil || !replayed {
				return err
			}
			circle, err = replayedCircle(ctx, tx, creatorID, id)
			return err
		})
		if !isUniqueViolation(err) {
			break
		}
	}
	if err != nil {
		return CircleResponse{}, fmt.Errorf("create circle: %w", err)
	}

	if replayed {
		return circleResponse(circle), nil
	}

	s.audit.Log(ctx, logging.CircleCreateEvent(creatorID, circle.ID, 1, backupSupervisorID != ""))

	return CircleResponse{
		ID:                circle.ID,
		Name:              circle.Name,
		InviteCode:        circle.InviteCode,
		InviteLink:        inviteLinkBase + circle.InviteCode,
		Description:       settings.Description,
		Rules:             settings.Rules,
		MaxCapacity:       settings.MaxCapacity,
		IsPrivate:         settings.IsPrivate,
		GenderRestriction: settings.GenderRestriction,
		Language:          settings.Language,
		GradingPolicy:     settings.GradingPolicy,
		JoinPolicy:        settings.JoinPolicy,
		IsArchived:        circle.IsArchived,
		CreatedAt:         circle.CreatedAt,
	}, nil
}

// insertCircleWithMembers checks the people of a new circle, whose accounts the
// caller has locked, and inserts the circle with them.
func insertCircleWithMembers(ctx context.Context, tx Store, creatorID, backupSupervisorID, name, inviteCode string, settings CircleSettings) (Circle, error) {
	userIDs := []string{creatorID}
	if backupSupervisorID != "" {
		userIDs = append(userIDs, backupSupervisorID)
		complete, err := tx.ProfileComplete(ctx, backupSupervisorID)
		if err != nil {
			return Circle{}, fmt.Errorf("check backup supervisor profile: %w", err)
		}
		if !complete {
			// Same answer as an unknown account: the creator learns
			// nothing about another person's profile.
			return Circle{}, &ValidationError{Fields: map[string]string{httpconst.FieldBackupSupervisor: httpconst.ErrorMessageCircleAssigneeUnknown}}
		}
	}
	for _, userID := range userIDs {
		count, err := tx.CountActiveMemberships(ctx, userID)
		if err != nil {
			return Circle{}, fmt.Errorf("count circle assignee memberships: %w", err)
		}
		if count >= maxActiveMemberships {
			return Circle{}, ErrCircleLimit
		}
	}
	circle, err := tx.InsertCircle(ctx, name, creatorID, inviteCode, settings)
	if err != nil {
		return Circle{}, err
	}
	if backupSupervisorID != "" {
		if err := tx.InsertMember(ctx, circle.ID, backupSupervisorID, RoleSupervisor); err != nil {
			return Circle{}, err
		}
	}
	return circle, tx.InsertMember(ctx, circle.ID, creatorID, RoleTeacher)
}

// replayedCircle loads the circle an earlier request made. Its creator may have
// left or archived it since; then the key is refused instead of showing it.
func replayedCircle(ctx context.Context, tx Store, creatorID, circleID string) (Circle, error) {
	member, err := tx.IsMember(ctx, circleID, creatorID)
	if err != nil {
		return Circle{}, err
	}
	if !member {
		return Circle{}, idempotency.ErrReplayConflict
	}
	circle, err := tx.FindCircleByID(ctx, circleID)
	if err != nil {
		return Circle{}, err
	}
	if circle.IsArchived {
		return Circle{}, idempotency.ErrReplayConflict
	}
	return circle, nil
}

// UpdateCircle applies a partial settings update. Teachers may change every
// setting; supervisors may change only the join policy (ADR-039).
func (s *Service) UpdateCircle(ctx context.Context, actorID, circleID string, req UpdateCircleRequest) (CircleResponse, error) {
	if !isUUID(circleID) {
		return CircleResponse{}, ErrCircleNotFound
	}
	var updated Circle
	err := s.store.WithinTransaction(ctx, func(tx Store) error {
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}
		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}
		if err := requireActiveMember(ctx, tx, circleID, actorID); err != nil {
			return err
		}
		role, ok := memberRole(members, actorID)
		if !ok || !mayUpdateCircle(role, req) {
			return ErrForbidden
		}

		name, settings, fields := mergeCircleUpdate(circle, req)
		if len(fields) > 0 {
			return &ValidationError{Fields: fields}
		}
		updated, err = tx.UpdateCircle(ctx, circleID, name, settings)
		return err
	})
	if err != nil {
		return CircleResponse{}, fmt.Errorf("update circle: %w", err)
	}
	return circleResponse(updated), nil
}

// mayUpdateCircle lets a teacher change any setting and a supervisor change only
// whether joining needs approval.
func mayUpdateCircle(role string, req UpdateCircleRequest) bool {
	switch role {
	case RoleTeacher:
		return true
	case RoleSupervisor:
		return req.JoinPolicy != nil && req.Name == nil && !req.Description.Set && !req.Rules.Set &&
			req.MaxCapacity == nil && req.IsPrivate == nil && req.GenderRestriction == nil &&
			req.Language == nil && req.GradingPolicy == nil
	default:
		return false
	}
}

func mergeCircleUpdate(circle Circle, req UpdateCircleRequest) (string, CircleSettings, map[string]string) {
	name := circle.Name
	if req.Name != nil {
		name = strings.TrimSpace(*req.Name)
	}
	create := CreateCircleRequest{
		Name: name, Description: circle.Description, Rules: circle.Rules,
		MaxCapacity: circle.MaxCapacity, IsPrivate: circle.IsPrivate,
		GenderRestriction: circle.GenderRestriction, Language: circle.Language,
		GradingPolicy: circle.GradingPolicy, JoinPolicy: circle.JoinPolicy,
	}
	if req.Description.Set {
		create.Description = req.Description.Value
	}
	if req.Rules.Set {
		create.Rules = req.Rules.Value
	}
	if req.MaxCapacity != nil {
		create.MaxCapacity = *req.MaxCapacity
	}
	if req.IsPrivate != nil {
		create.IsPrivate = *req.IsPrivate
	}
	if req.GenderRestriction != nil {
		create.GenderRestriction = *req.GenderRestriction
	}
	if req.Language != nil {
		create.Language = *req.Language
	}
	if req.GradingPolicy != nil {
		create.GradingPolicy = *req.GradingPolicy
	}
	if req.JoinPolicy != nil {
		create.JoinPolicy = *req.JoinPolicy
	}

	_, _, fields := validateCreateCircleRequest("", create)
	settings, settingFields := normalizeCircleSettings(create)
	for field, message := range settingFields {
		fields[field] = message
	}
	if req.JoinPolicy != nil && *req.JoinPolicy != JoinPolicyOpen && *req.JoinPolicy != JoinPolicyApproval {
		fields[httpconst.FieldJoinPolicy] = httpconst.ErrorMessageCircleJoinPolicyInvalid
	}
	return name, settings, fields
}

func normalizeCircleSettings(req CreateCircleRequest) (CircleSettings, map[string]string) {
	settings := CircleSettings{
		Description:       req.Description,
		Rules:             req.Rules,
		MaxCapacity:       req.MaxCapacity,
		IsPrivate:         req.IsPrivate,
		GenderRestriction: req.GenderRestriction,
		Language:          req.Language,
		GradingPolicy:     req.GradingPolicy,
		JoinPolicy:        req.JoinPolicy,
	}
	if settings.MaxCapacity == 0 {
		settings.MaxCapacity = defaultCircleCapacity
	}
	if settings.GenderRestriction == "" {
		settings.GenderRestriction = "unspecified"
	}
	if settings.Language == "" {
		settings.Language = "ar"
	}
	if settings.GradingPolicy == "" {
		settings.GradingPolicy = "required"
	}
	if settings.JoinPolicy == "" {
		settings.JoinPolicy = JoinPolicyOpen
	}
	fields := make(map[string]string)
	if settings.Description != nil && utf8.RuneCountInString(*settings.Description) > 500 {
		fields[httpconst.FieldDescription] = httpconst.ErrorMessageCircleDescriptionInvalid
	}
	if settings.Rules != nil && utf8.RuneCountInString(*settings.Rules) > 1000 {
		fields[httpconst.FieldRules] = httpconst.ErrorMessageCircleRulesInvalid
	}
	if settings.MaxCapacity < minCircleCapacity || settings.MaxCapacity > defaultCircleCapacity {
		fields[httpconst.FieldMaxCapacity] = httpconst.ErrorMessageCircleCapacityInvalid
	}
	if settings.GenderRestriction != "male" && settings.GenderRestriction != "female" && settings.GenderRestriction != "mixed" && settings.GenderRestriction != "unspecified" {
		fields[httpconst.FieldGenderRestriction] = httpconst.ErrorMessageCircleGenderInvalid
	}
	if utf8.RuneCountInString(settings.Language) > 10 {
		fields[httpconst.FieldLanguage] = httpconst.ErrorMessageCircleLanguageInvalid
	}
	if settings.GradingPolicy != "required" && settings.GradingPolicy != "optional" {
		fields[httpconst.FieldGradingPolicy] = httpconst.ErrorMessageCircleGradingInvalid
	}
	if settings.JoinPolicy != JoinPolicyOpen && settings.JoinPolicy != JoinPolicyApproval {
		fields[httpconst.FieldJoinPolicy] = httpconst.ErrorMessageCircleJoinPolicyInvalid
	}
	return settings, fields
}

// AssignRole changes another member's role under circle row locks.
func (s *Service) AssignRole(ctx context.Context, actorID, circleID, targetUserID, role string) (RoleAssignment, error) {
	if role != RoleStudent && role != RoleSupervisor && role != RoleTeacher {
		return RoleAssignment{}, &ValidationError{Fields: map[string]string{
			httpconst.FieldRole: httpconst.ErrorMessageCircleRoleInvalid,
		}}
	}
	if actorID == targetUserID {
		return RoleAssignment{}, ErrSelfRoleChange
	}
	if !isUUID(circleID) {
		return RoleAssignment{}, ErrCircleNotFound
	}
	if !isUUID(targetUserID) {
		return RoleAssignment{}, ErrMemberNotFound
	}
	// Authorize before locking the target so an unauthorized caller cannot
	// distinguish a missing account from an existing one.
	if _, err := s.store.FindCircleByID(ctx, circleID); err != nil {
		return RoleAssignment{}, err
	}
	actorRole, err := s.store.RoleInCircle(ctx, circleID, actorID)
	if err != nil {
		return RoleAssignment{}, fmt.Errorf("read role assignment actor: %w", err)
	}
	if actorRole != RoleTeacher && actorRole != RoleSupervisor {
		return RoleAssignment{}, ErrForbidden
	}

	var oldRole string
	err = s.store.WithinTransaction(ctx, func(tx Store) error {
		if _, err := lockTeacherCandidates(ctx, tx, circleID, targetUserID, targetUserID); err != nil {
			return err
		}
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}

		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}

		if err := requireActiveMember(ctx, tx, circleID, actorID); err != nil {
			return err
		}
		actorRole, ok := memberRole(members, actorID)
		if !ok || (actorRole != RoleTeacher && actorRole != RoleSupervisor) {
			return ErrForbidden
		}

		targetRole, ok := memberRole(members, targetUserID)
		if !ok {
			return ErrMemberNotFound
		}
		oldRole = targetRole
		if targetRole == role {
			return nil
		}
		if role == RoleTeacher {
			return ErrTeacherInvitationRequired
		}
		if circle.TeacherID == targetUserID {
			return ErrOwnerProtected
		}
		if targetRole == RoleTeacher && countTeachers(members) <= 1 {
			return ErrFinalTeacher
		}
		return tx.UpdateMemberRole(ctx, circleID, targetUserID, role)
	})
	if err != nil {
		return RoleAssignment{}, fmt.Errorf("assign role: %w", err)
	}

	if oldRole != role {
		s.audit.Log(ctx, logging.RoleChangeEvent(actorID, targetUserID, circleID, oldRole, role))
	}
	return RoleAssignment{CircleID: circleID, UserID: targetUserID, Role: role}, nil
}

// CreateCircleInvitation records a recipient-bound role offer and its notification atomically.
func (s *Service) CreateCircleInvitation(ctx context.Context, actorID, circleID string, request CreateCircleInvitationRequest) (CircleInvitation, error) {
	if recipientID, err := uuid.Parse(request.RecipientUserID); err == nil {
		request.RecipientUserID = recipientID.String()
	}
	fields := validateCircleInvitationRequest(actorID, circleID, request)
	if len(fields) > 0 {
		return CircleInvitation{}, &ValidationError{Fields: fields}
	}
	var invitation CircleInvitation
	err := s.store.WithinTransaction(ctx, func(tx Store) error {
		locker, ok := tx.(activeUserShareLocker)
		if !ok {
			return errors.New("circle inviter lock is not configured")
		}
		userIDs := []string{actorID, request.RecipientUserID}
		sort.Strings(userIDs)
		for i, id := range userIDs {
			if i > 0 && id == userIDs[i-1] {
				continue
			}
			if err := locker.LockInviter(ctx, id); err != nil && !errors.Is(err, ErrMemberNotFound) {
				return err
			}
		}
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}
		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}
		if err := requireActiveMember(ctx, tx, circleID, actorID); err != nil {
			return err
		}
		actorRole, ok := memberRole(members, actorID)
		if !ok || !canInviteRole(actorRole, request.Role) {
			return ErrForbidden
		}
		existing, err := tx.UsersExist(ctx, []string{request.RecipientUserID})
		if err != nil {
			return fmt.Errorf("check invitation recipient: %w", err)
		}
		if !existing[request.RecipientUserID] {
			return &ValidationError{Fields: map[string]string{httpconst.FieldRecipientUserID: httpconst.ErrorMessageCircleAssigneeUnknown}}
		}
		invitationStore, ok := tx.(circleInvitationStore)
		if !ok {
			return errors.New("circle invitation store is not configured")
		}
		invitation, err = invitationStore.ReplacePendingInvitation(ctx, circleID, actorID, request.RecipientUserID, request.Role)
		if err != nil {
			return err
		}
		if projector, ok := tx.(circleInvitationNotificationProjector); ok {
			if err := projector.ProjectCircleInvitation(ctx, invitation); err != nil {
				return fmt.Errorf("project circle invitation notification: %w", err)
			}
		}
		return nil
	})
	if err != nil {
		return CircleInvitation{}, fmt.Errorf("create circle invitation: %w", err)
	}
	s.audit.Log(ctx, logging.CircleInvitationSentEvent(actorID, invitation.RecipientUserID, circleID, invitation.Role))
	return invitation, nil
}

// ListCircleInvitations returns pending invitations visible to an active member.
func (s *Service) ListCircleInvitations(ctx context.Context, actorID, circleID string) (CircleInvitationListResponse, error) {
	if !isUUID(circleID) {
		return CircleInvitationListResponse{}, ErrCircleNotFound
	}
	if _, err := s.store.FindCircleByID(ctx, circleID); err != nil {
		return CircleInvitationListResponse{}, fmt.Errorf("find circle for invitations: %w", err)
	}
	members, err := s.store.LockMembers(ctx, circleID)
	if err != nil {
		return CircleInvitationListResponse{}, fmt.Errorf("list circle invitation members: %w", err)
	}
	if err := requireActiveMember(ctx, s.store, circleID, actorID); err != nil {
		return CircleInvitationListResponse{}, err
	}
	role, ok := memberRole(members, actorID)
	if !ok {
		return CircleInvitationListResponse{}, ErrForbidden
	}
	invitationStore, ok := s.store.(circleInvitationStore)
	if !ok {
		return CircleInvitationListResponse{}, errors.New("circle invitation store is not configured")
	}
	invitations, err := invitationStore.ListPendingCircleInvitations(ctx, circleID)
	if err != nil {
		return CircleInvitationListResponse{}, fmt.Errorf("list circle invitations: %w", err)
	}
	if role == RoleStudent {
		visible := invitations[:0]
		for _, invitation := range invitations {
			if invitation.InviterUserID == actorID {
				visible = append(visible, invitation)
			}
		}
		invitations = visible
	}
	return CircleInvitationListResponse{Data: invitations}, nil
}

// ListMyCircleInvitations returns only pending invitations addressed to the caller.
func (s *Service) ListMyCircleInvitations(ctx context.Context, userID string) (CircleInvitationListResponse, error) {
	invitationStore, ok := s.store.(circleInvitationStore)
	if !ok {
		return CircleInvitationListResponse{}, errors.New("circle invitation store is not configured")
	}
	invitations, err := invitationStore.ListPendingUserInvitations(ctx, userID)
	if err != nil {
		return CircleInvitationListResponse{}, fmt.Errorf("list invitations addressed to user: %w", err)
	}
	return CircleInvitationListResponse{Data: invitations}, nil
}

// AcceptCircleInvitation grants the stored role only to the named recipient.
func (s *Service) AcceptCircleInvitation(ctx context.Context, userID, invitationID string) (CircleInvitation, error) {
	if !isUUID(invitationID) {
		return CircleInvitation{}, ErrInvitationNotFound
	}
	invitationStore, ok := s.store.(circleInvitationStore)
	if !ok {
		return CircleInvitation{}, errors.New("circle invitation store is not configured")
	}
	initial, err := invitationStore.FindInvitation(ctx, invitationID)
	if err != nil {
		return CircleInvitation{}, fmt.Errorf("find circle invitation: %w", err)
	}
	if initial.RecipientUserID != userID {
		return CircleInvitation{}, ErrInvitationNotFound
	}
	var accepted CircleInvitation
	err = s.store.WithinTransaction(ctx, func(tx Store) error {
		inviterLocker, ok := tx.(activeUserShareLocker)
		if !ok {
			return errors.New("circle inviter lock is not configured")
		}
		userIDs := []string{userID, initial.InviterUserID}
		sort.Strings(userIDs)
		for i, id := range userIDs {
			if i > 0 && id == userIDs[i-1] {
				continue
			}
			lock := tx.LockUser
			if id == initial.InviterUserID && id != userID {
				lock = inviterLocker.LockInviter
			}
			if err := lock(ctx, id); err != nil {
				if id == initial.InviterUserID && errors.Is(err, ErrMemberNotFound) {
					return ErrInvitationConflict
				}
				return err
			}
		}
		if err := requireCompleteProfile(ctx, tx, userID); err != nil {
			return err
		}
		circle, err := tx.FindCircleByIDForUpdate(ctx, initial.CircleID)
		if err != nil {
			return err
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}
		transactionInvitationStore, ok := tx.(circleInvitationStore)
		if !ok {
			return errors.New("circle invitation store is not configured")
		}
		invitation, err := transactionInvitationStore.LockInvitation(ctx, initial.CircleID, invitationID)
		if err != nil {
			return err
		}
		if invitation.RecipientUserID != userID {
			return ErrInvitationNotFound
		}
		if invitation.InviterUserID != initial.InviterUserID {
			return ErrInvitationConflict
		}
		if invitation.State != "pending" {
			return ErrInvitationConflict
		}
		members, err := tx.LockMembers(ctx, invitation.CircleID)
		if err != nil {
			return err
		}
		inviterRole, ok := memberRole(members, invitation.InviterUserID)
		if !ok || !canInviteRole(inviterRole, invitation.Role) {
			return ErrInvitationConflict
		}
		if err := s.acceptInvitationMembership(ctx, tx, circle, members, invitation); err != nil {
			return err
		}
		if err := transactionInvitationStore.SetInvitationState(ctx, invitation.ID, "accepted"); err != nil {
			return err
		}
		invitation.State = "accepted"
		now := time.Now().UTC()
		invitation.ResolvedAt = &now
		accepted = invitation
		return nil
	})
	if err != nil {
		return CircleInvitation{}, fmt.Errorf("accept circle invitation: %w", err)
	}
	s.audit.Log(ctx, logging.CircleInvitationAcceptedEvent(userID, accepted.CircleID, accepted.Role))
	return accepted, nil
}

func (s *Service) acceptInvitationMembership(ctx context.Context, tx Store, circle Circle, members []Member, invitation CircleInvitation) error {
	currentRole, isMember := memberRole(members, invitation.RecipientUserID)
	if invitation.Role == RoleTeacher {
		if isMember {
			if currentRole != RoleTeacher {
				return tx.UpdateMemberRole(ctx, invitation.CircleID, invitation.RecipientUserID, RoleTeacher)
			}
			return nil
		}
		return s.insertInvitedMember(ctx, tx, circle, members, invitation, RoleTeacher)
	}
	if isMember {
		return nil
	}
	if countTeachers(members) == 0 {
		return ErrFinalTeacher
	}
	if countStudents(members) >= circleCapacity(circle) {
		return ErrCircleFull
	}
	return s.insertInvitedMember(ctx, tx, circle, members, invitation, RoleStudent)
}

func (s *Service) insertInvitedMember(ctx context.Context, tx Store, circle Circle, members []Member, invitation CircleInvitation, role string) error {
	count, err := tx.CountActiveMemberships(ctx, invitation.RecipientUserID)
	if err != nil {
		return fmt.Errorf("count recipient memberships: %w", err)
	}
	if count >= maxActiveMemberships {
		return ErrCircleLimit
	}
	return tx.InsertMember(ctx, circle.ID, invitation.RecipientUserID, role)
}

// RevokeCircleInvitation revokes a pending invitation as an active manager.
func (s *Service) RevokeCircleInvitation(ctx context.Context, actorID, circleID, invitationID string) error {
	if !isUUID(circleID) || !isUUID(invitationID) {
		return ErrInvitationNotFound
	}
	err := s.store.WithinTransaction(ctx, func(tx Store) error {
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}
		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}
		if err := requireActiveMember(ctx, tx, circleID, actorID); err != nil {
			return err
		}
		actorRole, ok := memberRole(members, actorID)
		if !ok || (actorRole != RoleTeacher && actorRole != RoleSupervisor) {
			return ErrForbidden
		}
		invitationStore, ok := tx.(circleInvitationStore)
		if !ok {
			return errors.New("circle invitation store is not configured")
		}
		invitation, err := invitationStore.LockInvitation(ctx, circleID, invitationID)
		if err != nil {
			return err
		}
		if invitation.State != "pending" {
			return ErrInvitationConflict
		}
		return invitationStore.SetInvitationState(ctx, invitation.ID, "revoked")
	})
	if err != nil {
		return fmt.Errorf("revoke circle invitation: %w", err)
	}
	s.audit.Log(ctx, logging.CircleInvitationRevokedEvent(actorID, circleID, invitationID))
	return nil
}

func validateCircleInvitationRequest(actorID, circleID string, request CreateCircleInvitationRequest) map[string]string {
	fields := make(map[string]string)
	if !isUUID(circleID) {
		fields[httpconst.FieldCircleID] = httpconst.ErrorMessageCircleIDInvalid
	}
	if request.Role != RoleStudent && request.Role != RoleTeacher {
		fields[httpconst.FieldRole] = httpconst.ErrorMessageCircleInvitationRoleInvalid
	}
	if !isUUID(request.RecipientUserID) || request.RecipientUserID == actorID {
		fields[httpconst.FieldRecipientUserID] = httpconst.ErrorMessageCircleInvitationRecipientInvalid
	}
	return fields
}

func canInviteRole(actorRole, inviteRole string) bool {
	if inviteRole == RoleStudent {
		return actorRole == RoleStudent || actorRole == RoleSupervisor || actorRole == RoleTeacher
	}
	return inviteRole == RoleTeacher && (actorRole == RoleSupervisor || actorRole == RoleTeacher)
}

// AddStudentMember inserts a student membership idempotently (invite acceptance).
func (s *Service) AddStudentMember(ctx context.Context, circleID, userID string) error {
	if !isUUID(circleID) {
		return fmt.Errorf("add student member: %w", ErrCircleNotFound)
	}

	err := s.store.WithinTransaction(ctx, func(tx Store) error {
		if err := tx.LockUser(ctx, userID); err != nil {
			return err
		}
		if err := requireCompleteProfile(ctx, tx, userID); err != nil {
			return err
		}
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}
		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}
		if _, exists := memberRole(members, userID); exists {
			return nil
		}
		if countStudents(members) >= circleCapacity(circle) {
			return ErrCircleFull
		}
		count, err := tx.CountActiveMemberships(ctx, userID)
		if err != nil {
			return err
		}
		if count >= maxActiveMemberships {
			return ErrCircleLimit
		}
		return tx.InsertMember(ctx, circleID, userID, RoleStudent)
	})
	if err != nil {
		return fmt.Errorf("add student member: %w", err)
	}
	return nil
}

// RefreshInviteCode rotates the current code for a circle manager.
func (s *Service) RefreshInviteCode(ctx context.Context, actorID, circleID string) (string, error) {
	if !isUUID(circleID) {
		return "", ErrCircleNotFound
	}
	code, err := generateInviteCode()
	if err != nil {
		return "", err
	}
	err = s.store.WithinTransaction(ctx, func(tx Store) error {
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}
		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}
		if err := requireActiveMember(ctx, tx, circleID, actorID); err != nil {
			return err
		}
		role, ok := memberRole(members, actorID)
		if !ok || role != RoleTeacher {
			return ErrForbidden
		}
		return tx.RefreshInviteCode(ctx, circleID, code)
	})
	if err != nil {
		return "", fmt.Errorf("refresh invite code: %w", err)
	}
	s.audit.Log(ctx, logging.InviteRefreshEvent(actorID, circleID))
	return code, nil
}

// RemoveMember removes a non-self member while preserving circle history.
func (s *Service) RemoveMember(ctx context.Context, actorID, circleID, targetID string) error {
	if actorID == targetID {
		return ErrSelfRoleChange
	}
	if !isUUID(circleID) {
		return ErrCircleNotFound
	}
	if !isUUID(targetID) {
		return ErrMemberNotFound
	}
	err := s.store.WithinTransaction(ctx, func(tx Store) error {
		if _, err := lockTeacherCandidates(ctx, tx, circleID, targetID); err != nil {
			return err
		}
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}
		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}
		if err := requireActiveMember(ctx, tx, circleID, actorID); err != nil {
			return err
		}
		role, ok := memberRole(members, actorID)
		if !ok || role != RoleTeacher {
			return ErrForbidden
		}
		targetRole, ok := memberRole(members, targetID)
		if !ok {
			return ErrMemberNotFound
		}
		if circle.TeacherID == targetID {
			return ErrOwnerProtected
		}
		if targetRole == RoleTeacher && countTeachers(members) <= 1 {
			return ErrFinalTeacher
		}
		return tx.RemoveMember(ctx, circleID, targetID)
	})
	if err != nil {
		return fmt.Errorf("remove circle member: %w", err)
	}
	s.audit.Log(ctx, logging.MemberRemovalEvent(actorID, targetID, circleID))
	s.memberDeparted(ctx, circleID, targetID)
	return nil
}

// LeaveCircle removes the caller's own membership and keeps the circle's
// recitation and attendance history (OQ-067). The owner is refused until an
// accepted transfer or archiving settles the circle (OQ-006); another teacher
// is refused when no other eligible teacher would remain.
func (s *Service) LeaveCircle(ctx context.Context, userID, circleID string) error {
	if !isUUID(circleID) {
		return ErrCircleNotFound
	}
	err := s.store.WithinTransaction(ctx, func(tx Store) error {
		eligible, err := lockTeacherCandidates(ctx, tx, circleID, userID, userID)
		if err != nil {
			return err
		}
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}
		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}
		role, ok := memberRole(members, userID)
		if !ok {
			return ErrForbidden
		}
		if circle.TeacherID == userID {
			return ErrOwnerLeave
		}
		if role == RoleTeacher && !hasOtherEligibleTeacher(members, eligible, userID) {
			return ErrLastTeacherLeave
		}
		return tx.RemoveMember(ctx, circleID, userID)
	})
	if err != nil {
		return fmt.Errorf("leave circle: %w", err)
	}
	s.audit.Log(ctx, logging.CircleLeaveEvent(userID, circleID))
	s.memberDeparted(ctx, circleID, userID)
	return nil
}

func hasOtherEligibleTeacher(members []Member, eligible map[string]bool, userID string) bool {
	for _, member := range members {
		if member.Role == RoleTeacher && member.UserID != userID && eligible[member.UserID] && !member.Closed {
			return true
		}
	}
	return false
}

// lockTeacherCandidates serializes active replacement teachers with account closure.
// Every user lock precedes the circle lock, including the role-change target.
func lockTeacherCandidates(ctx context.Context, tx Store, circleID, targetID string, additionalUserIDs ...string) (map[string]bool, error) {
	ids, err := tx.TeacherCandidateIDs(ctx, circleID, targetID)
	if err != nil {
		return nil, fmt.Errorf("list replacement teachers: %w", err)
	}
	ids = append(ids, additionalUserIDs...)
	sort.Strings(ids)
	eligible := make(map[string]bool, len(ids))
	for _, id := range ids {
		err := tx.LockUser(ctx, id)
		if errors.Is(err, ErrMemberNotFound) && id != targetID {
			continue
		}
		if err != nil {
			return nil, fmt.Errorf("lock role assignment user: %w", err)
		}
		eligible[id] = true
	}
	return eligible, nil
}

// ArchiveCircle retires a circle without deleting its memberships or history.
// It is refused while the circle has an active session; archiving an archived
// circle again is a no-op.
func (s *Service) ArchiveCircle(ctx context.Context, actorID, circleID string) error {
	if !isUUID(circleID) {
		return ErrCircleNotFound
	}
	// Authorize before taking the archive lock so a refused caller cannot delay
	// the circle's queue changes. The role is checked again under the locks.
	if _, err := s.store.FindCircleByID(ctx, circleID); err != nil {
		return fmt.Errorf("archive circle: %w", err)
	}
	actorRole, err := s.store.RoleInCircle(ctx, circleID, actorID)
	if err != nil {
		return fmt.Errorf("read archive actor: %w", err)
	}
	if actorRole != RoleTeacher {
		return ErrForbidden
	}
	archived := false
	err = s.store.WithinTransaction(ctx, func(tx Store) error {
		if err := tx.LockArchive(ctx, circleID); err != nil {
			return err
		}
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}
		if err := requireActiveMember(ctx, tx, circleID, actorID); err != nil {
			return err
		}
		role, ok := memberRole(members, actorID)
		if !ok || role != RoleTeacher {
			return ErrForbidden
		}
		if circle.IsArchived {
			return nil
		}
		active, err := tx.HasActiveSession(ctx, circleID)
		if err != nil {
			return err
		}
		if active {
			return ErrCircleSessionActive
		}
		if err := tx.ArchiveCircle(ctx, circleID); err != nil {
			return err
		}
		if projector, ok := tx.(circleNotificationProjector); ok {
			if err := projector.ProjectCircleArchived(ctx, circleID); err != nil {
				return fmt.Errorf("project circle archive notifications: %w", err)
			}
		}
		archived = true
		return nil
	})
	if err != nil {
		return fmt.Errorf("archive circle: %w", err)
	}
	if archived {
		s.audit.Log(ctx, logging.CircleArchiveEvent(actorID, circleID))
	}
	return nil
}

func isUniqueViolation(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == "23505"
}

// validateCreateCircleRequest checks shape-level rules: name bounds, duplicate
// teachers, creator inclusion, and teacher/supervisor overlap.
func validateCreateCircleRequest(creatorID string, req CreateCircleRequest) (string, string, map[string]string) {
	fields := make(map[string]string)
	backupSupervisorID := ""

	name := strings.TrimSpace(req.Name)
	if length := utf8.RuneCountInString(name); length < circleNameMinLen || length > circleNameMaxLen {
		fields[httpconst.FieldName] = httpconst.ErrorMessageCircleNameInvalid
	}

	if len(req.TeacherUserIDs) > 0 {
		fields[httpconst.FieldTeacherUserIDs] = httpconst.ErrorMessageTeacherConsentRequired
	}

	if req.BackupSupervisorUserID != nil {
		backupID := strings.TrimSpace(*req.BackupSupervisorUserID)
		switch {
		case !isUUID(backupID):
			fields[httpconst.FieldBackupSupervisor] = httpconst.ErrorMessageCircleAssigneeUnknown
		case backupID == creatorID:
			fields[httpconst.FieldBackupSupervisor] = httpconst.ErrorMessageCircleAssigneeConflict
		default:
			backupSupervisorID = backupID
		}
	}

	return name, backupSupervisorID, fields
}

// validateBackupSupervisorExists rejects an unknown optional supervisor.
func (s *Service) validateBackupSupervisorExists(ctx context.Context, backupID string) (map[string]string, error) {
	fields := make(map[string]string)
	if backupID == "" {
		return fields, nil
	}

	existing, err := s.store.UsersExist(ctx, []string{backupID})
	if err != nil {
		return nil, fmt.Errorf("query assignee existence: %w", err)
	}

	if !existing[backupID] {
		fields[httpconst.FieldBackupSupervisor] = httpconst.ErrorMessageCircleAssigneeUnknown
	}
	return fields, nil
}

// requireCompleteProfile refuses a person who has not finished the profile and
// date of birth. Callers check it after taking the user lock, inside the
// transaction that adds the membership (ADR-040).
func requireCompleteProfile(ctx context.Context, store Store, userID string) error {
	complete, err := store.ProfileComplete(ctx, userID)
	if err != nil {
		return fmt.Errorf("check profile completion: %w", err)
	}
	if !complete {
		return ErrProfileIncomplete
	}
	return nil
}

// requireActiveMember rejects retained memberships belonging to closed users.
func requireActiveMember(ctx context.Context, store Store, circleID, userID string) error {
	role, err := store.RoleInCircle(ctx, circleID, userID)
	if err != nil {
		return fmt.Errorf("check active member: %w", err)
	}
	if role == "" {
		return ErrForbidden
	}
	return nil
}
func memberRole(members []Member, userID string) (string, bool) {
	for _, member := range members {
		if member.UserID == userID {
			return member.Role, true
		}
	}
	return "", false
}

func countTeachers(members []Member) int {
	count := 0
	for _, member := range members {
		if member.Role == RoleTeacher {
			count++
		}
	}
	return count
}

// circleCapacity returns the circle's student capacity, treating an unset value as the default.
func circleCapacity(circle Circle) int {
	if circle.MaxCapacity == 0 {
		return defaultCircleCapacity
	}
	return circle.MaxCapacity
}

func countStudents(members []Member) int {
	count := 0
	for _, member := range members {
		if member.Role == RoleStudent && !member.Closed {
			count++
		}
	}
	return count
}

func generateInviteCode() (string, error) {
	buf := make([]byte, inviteCodeLength)
	if _, err := rand.Read(buf); err != nil {
		return "", fmt.Errorf("generate invite code: %w", err)
	}
	var code strings.Builder
	code.WriteString(inviteCodePrefix)
	for _, b := range buf {
		code.WriteByte(inviteCodeAlphabet[int(b)&31])
	}
	return code.String(), nil
}

// legacyInviteCodeLength is the symbol count of codes generated before the
// 12-symbol format; existing circles keep these codes until refreshed.
const legacyInviteCodeLength = 4

func isInviteCode(value string) bool {
	symbolCount := len(value) - len(inviteCodePrefix)
	if symbolCount != inviteCodeLength && symbolCount != legacyInviteCodeLength {
		return false
	}
	if !strings.HasPrefix(value, inviteCodePrefix) {
		return false
	}
	for _, char := range value[len(inviteCodePrefix):] {
		if !strings.ContainsRune(inviteCodeAlphabet, char) {
			return false
		}
	}
	return true
}

func isUUID(value string) bool {
	_, err := uuid.Parse(value)
	return err == nil
}

// GetCircle returns full circle details to authorized members.
func (s *Service) GetCircle(ctx context.Context, userID, circleID string) (CircleResponse, error) {
	if !isUUID(circleID) {
		return CircleResponse{}, &ValidationError{Fields: map[string]string{httpconst.FieldCircleID: httpconst.ErrorMessageCircleIDInvalid}}
	}

	circle, err := s.store.FindCircleByID(ctx, circleID)
	if err != nil {
		return CircleResponse{}, fmt.Errorf("get circle: find circle: %w", err)
	}

	ok, err := s.store.IsMember(ctx, circleID, userID)
	if err != nil {
		return CircleResponse{}, fmt.Errorf("get circle: check membership: %w", err)
	}
	if !ok {
		return CircleResponse{}, ErrForbidden
	}

	response := circleResponse(circle)
	if response.CanTakeOver, err = s.canTakeOver(ctx, circle, userID); err != nil {
		return CircleResponse{}, fmt.Errorf("get circle: %w", err)
	}
	return response, nil
}

// ListMembers returns the circle's member list to authorized members.
func (s *Service) ListMembers(ctx context.Context, userID, circleID string) ([]CircleMember, error) {
	if !isUUID(circleID) {
		return nil, &ValidationError{Fields: map[string]string{httpconst.FieldCircleID: httpconst.ErrorMessageCircleIDInvalid}}
	}

	_, err := s.store.FindCircleByID(ctx, circleID)
	if err != nil {
		return nil, fmt.Errorf("list members: find circle: %w", err)
	}

	ok, err := s.store.IsMember(ctx, circleID, userID)
	if err != nil {
		return nil, fmt.Errorf("list members: check membership: %w", err)
	}
	if !ok {
		return nil, ErrForbidden
	}

	members, err := s.store.ListMembers(ctx, circleID)
	if err != nil {
		return nil, fmt.Errorf("list members: query members: %w", err)
	}
	return members, nil
}
