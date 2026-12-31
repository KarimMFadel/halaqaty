package rbac

import (
	"bytes"
	"encoding/json"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
)

// CircleSettings contains validated persisted circle configuration.
type CircleSettings struct {
	Description       *string
	Rules             *string
	MaxCapacity       int
	IsPrivate         bool
	GenderRestriction string
	Language          string
	GradingPolicy     string
	JoinPolicy        string
}

// Join policies of a circle (ADR-039): open joins at once, approval needs a
// teacher or supervisor to accept the request.
const (
	JoinPolicyOpen     = "open"
	JoinPolicyApproval = "approval"
)

// Circle roles supported by circle_members.
const (
	RoleStudent    = "student"
	RoleSupervisor = "supervisor"
	RoleTeacher    = "teacher"
)

// CreateCircleRequest is the payload for POST /circles.
type CreateCircleRequest struct {
	Name                   string   `json:"name"`
	Description            *string  `json:"description"`
	Rules                  *string  `json:"rules"`
	MaxCapacity            int      `json:"max_capacity"`
	IsPrivate              bool     `json:"is_private"`
	GenderRestriction      string   `json:"gender_restriction"`
	Language               string   `json:"language"`
	GradingPolicy          string   `json:"grading_policy"`
	JoinPolicy             string   `json:"join_policy"`
	TeacherUserIDs         []string `json:"teacher_user_ids"`
	BackupSupervisorUserID *string  `json:"backup_supervisor_user_id"`
	// IdempotencyKey comes from the request header; empty means every request
	// creates a circle.
	IdempotencyKey string `json:"-"`
}

// NullableStringUpdate distinguishes an omitted field from an explicit JSON null.
type NullableStringUpdate struct {
	Value *string
	Set   bool
}

// UnmarshalJSON records whether a nullable update field was present.
func (u *NullableStringUpdate) UnmarshalJSON(data []byte) error {
	u.Set = true
	if bytes.Equal(bytes.TrimSpace(data), []byte("null")) {
		u.Value = nil
		return nil
	}
	var value string
	if err := json.Unmarshal(data, &value); err != nil {
		return err
	}
	u.Value = &value
	return nil
}

// UpdateCircleRequest is the partial payload for PUT /circles/{circleId}.
type UpdateCircleRequest struct {
	Name              *string              `json:"name"`
	Description       NullableStringUpdate `json:"description"`
	Rules             NullableStringUpdate `json:"rules"`
	MaxCapacity       *int                 `json:"max_capacity"`
	IsPrivate         *bool                `json:"is_private"`
	GenderRestriction *string              `json:"gender_restriction"`
	Language          *string              `json:"language"`
	GradingPolicy     *string              `json:"grading_policy"`
	JoinPolicy        *string              `json:"join_policy"`
}

// JoinCircleRequest is the payload for POST /circles/join.
type JoinCircleRequest struct {
	InviteCode string `json:"invite_code"`
}

// AssignCircleRoleRequest is the payload for PUT /circles/{circleId}/members/{userId}/role.
type AssignCircleRoleRequest struct {
	Role string `json:"role"`
}

// CreateCircleInvitationRequest is the payload for creating a named invitation.
type CreateCircleInvitationRequest struct {
	RecipientUserID string `json:"recipient_user_id"`
	Role            string `json:"role"`
}

// CircleInvitation is a recipient-bound, role-bound circle invitation.
type CircleInvitation struct {
	ID              string     `json:"id"`
	CircleID        string     `json:"circle_id"`
	InviterUserID   string     `json:"inviter_user_id"`
	RecipientUserID string     `json:"recipient_user_id"`
	Role            string     `json:"role"`
	State           string     `json:"state"`
	CreatedAt       time.Time  `json:"created_at"`
	ResolvedAt      *time.Time `json:"resolved_at"`
}

// CircleInvitationListResponse is the list of invitations visible to the caller.
type CircleInvitationListResponse struct {
	Data []CircleInvitation `json:"data"`
}

// OwnershipTransfer is a request to take over a circle. Its type lives in auth,
// because the closure status shows it too and this package already imports auth.
type OwnershipTransfer = auth.OwnershipTransfer

// CreateOwnershipTransferRequest is the payload for asking a member to own a circle.
type CreateOwnershipTransferRequest struct {
	RecipientUserID string `json:"recipient_user_id"`
}

// Circle is the persistence record for one circle.
type Circle struct {
	ID                string
	Name              string
	TeacherID         string
	InviteCode        string
	Description       *string
	Rules             *string
	MaxCapacity       int
	IsPrivate         bool
	GenderRestriction string
	Language          string
	GradingPolicy     string
	JoinPolicy        string
	IsArchived        bool
	CreatedAt         time.Time
}

// Member is one circle membership projection.
type Member struct {
	UserID string
	Role   string
	// Closed marks a closed account, which keeps its membership but takes no place.
	Closed bool
}

// CircleResponse is the POST /circles 201 response body.
type CircleResponse struct {
	ID                string  `json:"id"`
	Name              string  `json:"name"`
	InviteCode        string  `json:"invite_code"`
	InviteLink        string  `json:"invite_link"`
	Description       *string `json:"description,omitempty"`
	Rules             *string `json:"rules,omitempty"`
	MaxCapacity       int     `json:"max_capacity"`
	IsPrivate         bool    `json:"is_private"`
	GenderRestriction string  `json:"gender_restriction"`
	Language          string  `json:"language"`
	GradingPolicy     string  `json:"grading_policy"`
	JoinPolicy        string  `json:"join_policy"`
	IsArchived        bool    `json:"is_archived"`
	// CanTakeOver is true when the caller may take this archived circle over:
	// they are its teacher or supervisor and its owner's account is erased.
	CanTakeOver bool      `json:"can_take_over"`
	CreatedAt   time.Time `json:"created_at"`
}

// PublicCircleSummary is the redacted projection used by public discovery.
// It intentionally has no invite code or membership fields.
type PublicCircleSummary struct {
	ID                string    `json:"id"`
	Name              string    `json:"name"`
	Description       *string   `json:"description,omitempty"`
	MaxCapacity       int       `json:"max_capacity"`
	GenderRestriction string    `json:"gender_restriction"`
	Language          string    `json:"language"`
	JoinPolicy        string    `json:"join_policy"`
	CreatedAt         time.Time `json:"created_at"`
}

// PublicCircleListResponse is the paginated public discovery response.
type PublicCircleListResponse struct {
	Data       []PublicCircleSummary `json:"data"`
	NextCursor *string               `json:"next_cursor"`
}

// RoleAssignment is the PUT role 200 response body.
type RoleAssignment struct {
	CircleID string `json:"circle_id"`
	UserID   string `json:"user_id"`
	Role     string `json:"role"`
}

// InviteResponse contains the active shareable invite details.
type InviteResponse struct {
	InviteCode string `json:"invite_code"`
	InviteLink string `json:"invite_link"`
}

// UserSearchResult is the minimal registered-user projection used during circle creation.
type UserSearchResult struct {
	ID          string `json:"id"`
	DisplayName string `json:"display_name"`
}

// UserSearchResponse is the authenticated user-search response body.
type UserSearchResponse struct {
	Data []UserSearchResult `json:"data"`
}

// CircleMember is the detailed projection for a member returned in the list.
type CircleMember struct {
	UserID      string    `json:"user_id"`
	DisplayName string    `json:"display_name"`
	Role        string    `json:"role"`
	JoinedAt    time.Time `json:"joined_at"`
}

// MemberListResponse is the GET /circles/{circleId}/members response body.
type MemberListResponse struct {
	Data []CircleMember `json:"data"`
}

// Join request states and sources (ADR-039).
const (
	JoinRequestPending   = "pending"
	JoinRequestAccepted  = "accepted"
	JoinRequestDeclined  = "declined"
	JoinRequestCancelled = "cancelled"

	JoinSourceDiscovery = "discovery"
	JoinSourceLink      = "link"
)

// JoinRequest is one person's request to join a circle that needs approval.
// It carries no message: a free-text note would be new personal data.
type JoinRequest struct {
	ID                   string     `json:"id"`
	CircleID             string     `json:"circle_id"`
	CircleName           string     `json:"circle_name"`
	RequesterUserID      string     `json:"requester_user_id"`
	RequesterDisplayName string     `json:"requester_display_name"`
	Source               string     `json:"source"`
	State                string     `json:"state"`
	CreatedAt            time.Time  `json:"created_at"`
	ResolvedAt           *time.Time `json:"resolved_at"`
}

// JoinRequestListResponse is a list of join requests.
type JoinRequestListResponse struct {
	Data []JoinRequest `json:"data"`
}

// JoinResult is the answer to a join: the circle when the person joined, or the
// waiting request when the circle needs approval.
type JoinResult struct {
	CircleResponse
	Request *JoinRequest `json:"-"`
}
