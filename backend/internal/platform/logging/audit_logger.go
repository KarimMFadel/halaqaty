package logging

import (
	"context"
	"log/slog"
	"strings"
	"time"
)

// Audit actions are standardized security-relevant event names.
const (
	ActionRegister             = "user.register"
	ActionSessionCreate        = "session.create"
	ActionLogout               = "session.logout"
	ActionLogoutAll            = "session.logout_all"
	ActionAccountDeactivate    = "account.deactivate"
	ActionAccountDeleteRequest = "account.delete_request"
	ActionAccountRestore       = "account.restore"
	ActionAccountErase         = "account.erase"
	// App staff decisions hold IDs only (F-022).
	ActionReportRead               = "report.read"
	ActionReportDismiss            = "report.dismiss"
	ActionReportRemoveMessage      = "report.remove_message"
	ActionAccountWarn              = "account.warn"
	ActionAccountCloseByStaff      = "account.close_by_staff"
	ActionAccountActionReverse     = "account.action_reverse"
	ActionProfileUpdate            = "profile.update"
	ActionCircleCreate             = "circle.create"
	ActionCircleJoin               = "circle.join"
	ActionRoleChange               = "circle.role_change"
	ActionInviteRefresh            = "circle.invite_refresh"
	ActionCircleInvitationSent     = "circle.invitation_sent"
	ActionCircleInvitationAccepted = "circle.invitation_accepted"
	ActionCircleInvitationRevoked  = "circle.invitation_revoked"
	ActionMemberRemoval            = "circle.member_remove"
	ActionCircleLeave              = "circle.leave"
	ActionCircleArchive            = "circle.archive"
	ActionCircleOwnershipChange    = "circle.ownership_change"
	ActionCircleTakeover           = "circle.takeover"

	// Queue audit actions carry redacted metadata only: no note text, no grade
	// values, no student display names, no media/room references.
	ActionQueuePolicyChange    = "queue.policy_change"
	ActionQueueOptOutRequest   = "queue.opt_out_request"
	ActionQueueOptOutDecision  = "queue.opt_out_decision"
	ActionQueueGradeCorrection = "queue.grade_correction"

	// Live-session moderation actions name who acted, on whom, in which
	// circle and session, and nothing else (F-005 FR-023).
	ActionLiveSessionMute    = "live_session.participant_mute"
	ActionLiveSessionMuteAll = "live_session.mute_all"
	ActionLiveSessionRemove  = "live_session.participant_remove"
)

// AuditEvent captures security-relevant state transitions.
type AuditEvent struct {
	Action      string
	ActorUserID string
	TargetUser  string
	CircleID    string
	// SessionID is the live-session (halaqah) resource ID for queue events.
	// It is distinct from auth-session identifiers, which stay on the
	// metadata deny-list as credential material.
	SessionID string
	Metadata  map[string]any
}

// AuditLogger emits structured logs for auth/profile/role-change events.
type AuditLogger struct {
	logger *slog.Logger
	nowFn  func() time.Time
}

// NewAuditLogger creates a structured audit logger.
func NewAuditLogger(logger *slog.Logger) *AuditLogger {
	if logger == nil {
		logger = slog.Default()
	}
	return &AuditLogger{
		logger: logger,
		nowFn:  time.Now,
	}
}

// Log writes one audit event. The nightly backup finds the lines by the message
// "audit_event" (docs/engineering/deployment/backup.sh); change both together.
func (l *AuditLogger) Log(ctx context.Context, event AuditEvent) {
	event.Metadata = sanitizeAuditMetadata(event.Metadata)
	l.logger.InfoContext(
		ctx,
		"audit_event",
		slog.String("action", event.Action),
		slog.String("actor_user_id", event.ActorUserID),
		slog.String("target_user_id", event.TargetUser),
		slog.String("circle_id", event.CircleID),
		slog.String("session_id", event.SessionID),
		slog.Any("metadata", event.Metadata),
		slog.Time("at", l.nowFn().UTC()),
	)
}

func sanitizeAuditMetadata(metadata map[string]any) map[string]any {
	if len(metadata) == 0 {
		return nil
	}
	clean := make(map[string]any, len(metadata))
	for key, value := range metadata {
		switch strings.ToLower(key) {
		case "invite_code", "token", "access_token", "authorization", "session_id", "password",
			"note", "notes", "teacher_notes", "note_text", "grade", "grades", "grade_value",
			"media", "room", "room_ref", "media_room_ref", "credential", "media_credential",
			"endpoint", "provider", "provider_id", "provider_identifier", "url":
			continue
		default:
			clean[key] = sanitizeAuditValue(value)
		}
	}
	return clean
}

func sanitizeAuditValue(value any) any {
	switch value := value.(type) {
	case map[string]any:
		return sanitizeAuditMetadata(value)
	case []any:
		clean := make([]any, len(value))
		for i, item := range value {
			clean[i] = sanitizeAuditValue(item)
		}
		return clean
	default:
		return value
	}
}

// RegisterEvent builds a user registration audit event. Logs outlive a closed
// account, so it names no email.
func RegisterEvent(actorUserID string) AuditEvent {
	return AuditEvent{
		Action:      ActionRegister,
		ActorUserID: actorUserID,
	}
}

// AccountClosureEvent builds the audit event for a deactivation, or for a
// deletion request when deletion is true.
func AccountClosureEvent(actorUserID string, deletion bool) AuditEvent {
	action := ActionAccountDeactivate
	if deletion {
		action = ActionAccountDeleteRequest
	}
	return AuditEvent{Action: action, ActorUserID: actorUserID}
}

// AccountRestoreEvent builds the audit event for an account opened again.
func AccountRestoreEvent(actorUserID string) AuditEvent {
	return AuditEvent{Action: ActionAccountRestore, ActorUserID: actorUserID}
}

// AccountEraseEvent builds the audit event for personal data removed after the
// waiting period. The worker acts, not a person, so it has no actor.
func AccountEraseEvent(targetUserID string) AuditEvent {
	return AuditEvent{Action: ActionAccountErase, TargetUser: targetUserID}
}

// ReportReadEvent builds the audit event for app staff opening a report.
func ReportReadEvent(staffID, reportID string) AuditEvent {
	return AuditEvent{Action: ActionReportRead, ActorUserID: staffID, Metadata: map[string]any{"report_id": reportID}}
}

// StaffDecisionEvent builds the audit event for an app staff decision or its
// reversal. subject names the report or the account action.
func StaffDecisionEvent(action, staffID, targetUserID, subject, subjectID string) AuditEvent {
	return AuditEvent{Action: action, ActorUserID: staffID, TargetUser: targetUserID, Metadata: map[string]any{subject: subjectID}}
}

// SessionCreateEvent builds a backend session creation audit event.
func SessionCreateEvent(actorUserID, sessionID string) AuditEvent {
	return AuditEvent{
		Action:      ActionSessionCreate,
		ActorUserID: actorUserID,
		Metadata:    map[string]any{"session_id": sessionID},
	}
}

// LogoutEvent builds a session logout/revocation audit event.
func LogoutEvent(actorUserID, sessionID string) AuditEvent {
	return AuditEvent{
		Action:      ActionLogout,
		ActorUserID: actorUserID,
		Metadata:    map[string]any{"session_id": sessionID},
	}
}

// LogoutAllEvent builds the audit event for signing out of every device.
// failure names what did not end, and is empty after success.
func LogoutAllEvent(actorUserID, failure string) AuditEvent {
	event := AuditEvent{Action: ActionLogoutAll, ActorUserID: actorUserID}
	if failure != "" {
		event.Metadata = map[string]any{"failure": failure}
	}
	return event
}

// ProfileUpdateEvent builds a profile update audit event.
func ProfileUpdateEvent(actorUserID string, changedFields []string) AuditEvent {
	return AuditEvent{
		Action:      ActionProfileUpdate,
		ActorUserID: actorUserID,
		Metadata:    map[string]any{"changed_fields": changedFields},
	}
}

// CircleCreateEvent builds a circle creation audit event.
func CircleCreateEvent(actorUserID, circleID string, teacherCount int, hasSupervisor bool) AuditEvent {
	metadata := map[string]any{
		"circle_id":     circleID,
		"teacher_count": teacherCount,
	}
	if hasSupervisor {
		metadata["has_supervisor"] = true
	}
	return AuditEvent{
		Action:      ActionCircleCreate,
		ActorUserID: actorUserID,
		Metadata:    metadata,
	}
}

// RoleChangeEvent builds a circle role change audit event.
func RoleChangeEvent(actorUserID, targetUserID, circleID, oldRole, newRole string) AuditEvent {
	return AuditEvent{
		Action:      ActionRoleChange,
		ActorUserID: actorUserID,
		TargetUser:  targetUserID,
		CircleID:    circleID,
		Metadata: map[string]any{
			"old_role": oldRole,
			"new_role": newRole,
		},
	}
}

// CircleJoinEvent builds a circle-join audit event without logging invite data.
func CircleJoinEvent(actorUserID, circleID string) AuditEvent {
	return AuditEvent{Action: ActionCircleJoin, ActorUserID: actorUserID, CircleID: circleID}
}

// InviteRefreshEvent builds an invite-refresh audit event without logging the code.
func InviteRefreshEvent(actorUserID, circleID string) AuditEvent {
	return AuditEvent{Action: ActionInviteRefresh, ActorUserID: actorUserID, CircleID: circleID}
}

// CircleInvitationSentEvent records a named role offer without exposing its ID.
func CircleInvitationSentEvent(actorUserID, targetUserID, circleID, role string) AuditEvent {
	return AuditEvent{Action: ActionCircleInvitationSent, ActorUserID: actorUserID, TargetUser: targetUserID, CircleID: circleID, Metadata: map[string]any{"role": role}}
}

// CircleInvitationAcceptedEvent records a recipient's consent transition.
func CircleInvitationAcceptedEvent(actorUserID, circleID, role string) AuditEvent {
	return AuditEvent{Action: ActionCircleInvitationAccepted, ActorUserID: actorUserID, CircleID: circleID, Metadata: map[string]any{"role": role}}
}

// CircleInvitationRevokedEvent records manager revocation without exposing invite contents.
func CircleInvitationRevokedEvent(actorUserID, circleID, invitationID string) AuditEvent {
	return AuditEvent{Action: ActionCircleInvitationRevoked, ActorUserID: actorUserID, CircleID: circleID, Metadata: map[string]any{"invitation_id": invitationID}}
}

// MemberRemovalEvent builds a member-removal audit event.
func MemberRemovalEvent(actorUserID, targetUserID, circleID string) AuditEvent {
	return AuditEvent{Action: ActionMemberRemoval, ActorUserID: actorUserID, TargetUser: targetUserID, CircleID: circleID}
}

// CircleLeaveEvent records a member leaving a circle by their own choice.
func CircleLeaveEvent(actorUserID, circleID string) AuditEvent {
	return AuditEvent{Action: ActionCircleLeave, ActorUserID: actorUserID, CircleID: circleID}
}

// LiveSessionMuteEvent records a manager muting one participant.
func LiveSessionMuteEvent(actorUserID, targetUserID, circleID, sessionID string) AuditEvent {
	return AuditEvent{Action: ActionLiveSessionMute, ActorUserID: actorUserID, TargetUser: targetUserID, CircleID: circleID, SessionID: sessionID}
}

// LiveSessionMuteAllEvent records a manager muting everyone in the session.
func LiveSessionMuteAllEvent(actorUserID, circleID, sessionID string) AuditEvent {
	return AuditEvent{Action: ActionLiveSessionMuteAll, ActorUserID: actorUserID, CircleID: circleID, SessionID: sessionID}
}

// LiveSessionRemoveEvent records a manager removing a participant from the
// session.
func LiveSessionRemoveEvent(actorUserID, targetUserID, circleID, sessionID string) AuditEvent {
	return AuditEvent{Action: ActionLiveSessionRemove, ActorUserID: actorUserID, TargetUser: targetUserID, CircleID: circleID, SessionID: sessionID}
}

// CircleArchiveEvent builds a circle-archive audit event.
func CircleArchiveEvent(actorUserID, circleID string) AuditEvent {
	return AuditEvent{Action: ActionCircleArchive, ActorUserID: actorUserID, CircleID: circleID}
}

// CircleOwnershipChangeEvent builds the audit event for a circle that has a new
// owner, by an accepted transfer or because its owner was demoted or removed.
func CircleOwnershipChangeEvent(actorUserID, newOwnerID, previousOwnerID, circleID string) AuditEvent {
	return AuditEvent{Action: ActionCircleOwnershipChange, ActorUserID: actorUserID, TargetUser: newOwnerID, CircleID: circleID, Metadata: map[string]any{"previous_owner_id": previousOwnerID}}
}

// CircleTakeoverEvent builds the audit event for an archived circle whose
// erased owner was replaced by the teacher or supervisor who took it over and
// reopened it (F-001 T149).
func CircleTakeoverEvent(newOwnerID, previousOwnerID, circleID string) AuditEvent {
	return AuditEvent{Action: ActionCircleTakeover, ActorUserID: newOwnerID, TargetUser: newOwnerID, CircleID: circleID, Metadata: map[string]any{"previous_owner_id": previousOwnerID}}
}

// QueuePolicyChangeEvent builds a queue policy-change audit event. Each
// changes entry maps a policy dimension to its {prior, current} values; values
// must be manager-controlled closed enums (never free text).
func QueuePolicyChangeEvent(actorUserID, sessionID string, changes map[string][2]string) AuditEvent {
	return AuditEvent{
		Action:      ActionQueuePolicyChange,
		ActorUserID: actorUserID,
		SessionID:   sessionID,
		Metadata:    map[string]any{"changes": changes},
	}
}

// QueueOptOutRequestEvent builds a queue opt-out request audit event.
func QueueOptOutRequestEvent(actorUserID, sessionID, entryID string) AuditEvent {
	return AuditEvent{
		Action:      ActionQueueOptOutRequest,
		ActorUserID: actorUserID,
		SessionID:   sessionID,
		Metadata:    map[string]any{"entry_id": entryID},
	}
}

// QueueOptOutDecisionEvent builds a queue opt-out decision audit event.
// decision must be a closed status enum (e.g. approved/declined/auto).
func QueueOptOutDecisionEvent(actorUserID, sessionID, requestID, decision string) AuditEvent {
	return AuditEvent{
		Action:      ActionQueueOptOutDecision,
		ActorUserID: actorUserID,
		SessionID:   sessionID,
		Metadata:    map[string]any{"request_id": requestID, "decision": decision},
	}
}

// GradeCorrectionShape records only the change shape of a grade/note
// correction — never note text or grade values.
type GradeCorrectionShape struct {
	// FieldsChanged names the corrected fields ("grade" and/or "note").
	FieldsChanged []string
	// GradeChanged reports whether the grade value was replaced.
	GradeChanged bool
	// NoteChanged reports whether the note was set or replaced.
	NoteChanged bool
	// NoteCleared reports whether the note was cleared to null.
	NoteCleared bool
	// PriorGradePresent reports whether a grade existed before the correction.
	PriorGradePresent bool
}

// QueueGradeCorrectionEvent builds a redacted grade/note correction audit
// event carrying only the change shape.
func QueueGradeCorrectionEvent(actorUserID, sessionID, entryID string, shape GradeCorrectionShape) AuditEvent {
	return AuditEvent{
		Action:      ActionQueueGradeCorrection,
		ActorUserID: actorUserID,
		SessionID:   sessionID,
		Metadata: map[string]any{
			"entry_id":            entryID,
			"fields_changed":      shape.FieldsChanged,
			"grade_changed":       shape.GradeChanged,
			"note_changed":        shape.NoteChanged,
			"note_cleared":        shape.NoteCleared,
			"prior_grade_present": shape.PriorGradePresent,
		},
	}
}
