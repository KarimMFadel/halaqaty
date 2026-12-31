package sessions

import (
	"context"
	"fmt"
	"log/slog"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// CircleEventNotifier delivers a circle-wide event, such as a session going
// live, to the circle's current members.
type CircleEventNotifier func(ctx context.Context, circleID, eventID string, payload map[string]any) error

// auditLog records security-relevant moderation actions.
type auditLog interface {
	Log(ctx context.Context, event logging.AuditEvent)
}

// SetCircleEventNotifier injects the delivery used to announce a session start.
func (s *Service) SetCircleEventNotifier(notify CircleEventNotifier) {
	if s != nil {
		s.notifyCircle = notify
	}
}

// SetAuditLogger injects the audit sink for mutes and removals (FR-023).
func (s *Service) SetAuditLogger(audit *logging.AuditLogger) {
	if s != nil && audit != nil {
		s.audit = audit
	}
}

// SessionStartCommitted runs the steps that follow a committed start: the
// queue opens its first prepared round (F-003 FR-001), the circle learns the
// session is live, and the session learns the starter is in it. A caller that
// starts a session inside its own transaction calls it after the commit.
func (s *Service) SessionStartCommitted(ctx context.Context, sess Session, starterID string) {
	if s == nil {
		return
	}
	if s.queueObserver != nil {
		if err := s.queueObserver.OnSessionStarted(ctx, sess.ID); err != nil {
			slog.ErrorContext(ctx, "queue not opened at session start", "session_id", sess.ID, "error", logging.SafeError(err))
		}
	}
	noticeCtx, cancel := noticeContext(ctx)
	defer cancel()
	s.announceStarted(noticeCtx, sess)
	s.announceJoined(noticeCtx, sess.ID, starterID)
}

// noticeContext bounds the live events that follow one committed change. It
// outlives the caller's request, and all events of that change share its time,
// so announcing never holds a request longer than eventNoticeTimeout.
func noticeContext(ctx context.Context) (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.WithoutCancel(ctx), eventNoticeTimeout)
}

// announceStarted tells the circle the session is live. Every start of one
// session shares an event ID, so the hub delivers it once. noticeCtx comes
// from noticeContext, as for every announce helper below.
func (s *Service) announceStarted(noticeCtx context.Context, sess Session) {
	if s.notifyCircle == nil {
		return
	}
	eventID := sessionEventStarted + ":" + sess.ID
	err := s.notifyCircle(noticeCtx, sess.CircleID, eventID, map[string]any{
		"type":      sessionEventStarted,
		"event_id":  eventID,
		"timestamp": time.Now().UTC().Format(time.RFC3339),
		"payload":   map[string]any{"session_id": sess.ID, "circle_id": sess.CircleID},
	})
	if err != nil {
		slog.WarnContext(noticeCtx, "session start not announced", "session_id", sess.ID, "error", logging.SafeError(err))
	}
}

// announceJoined tells the session who is now in it, with the name and role
// the participant list shows. Someone the store does not show as present is
// not announced.
func (s *Service) announceJoined(noticeCtx context.Context, sessionID, userID string) {
	if s.notifyEvent == nil {
		return
	}
	store, err := s.moderationStore()
	if err != nil {
		return
	}
	participants, err := store.ListSessionParticipants(noticeCtx, sessionID)
	if err != nil {
		slog.WarnContext(noticeCtx, "participant join not announced", "session_id", sessionID, "user_id", userID, "error", logging.SafeError(err))
		return
	}
	for _, p := range participants {
		if p.UserID == userID && p.IsCurrentlyPresent {
			s.sendSessionEvent(noticeCtx, sessionID, sessionEventParticipantJoined, userID, map[string]any{
				"session_id": sessionID, "user_id": userID, "display_name": p.DisplayName, "role": p.Role,
			})
			return
		}
	}
}

// announceLeft tells the session that someone is no longer in it.
func (s *Service) announceLeft(noticeCtx context.Context, sessionID, userID string) {
	s.sendSessionEvent(noticeCtx, sessionID, sessionEventParticipantLeft, userID, map[string]any{
		"session_id": sessionID, "user_id": userID,
	})
}

// announceModeration tells the session a manager muted or removed someone.
func (s *Service) announceModeration(noticeCtx context.Context, eventType, sessionID, userID, changedBy string) {
	s.sendSessionEvent(noticeCtx, sessionID, eventType, userID, map[string]any{
		"session_id": sessionID, "user_id": userID, "changed_by": changedBy,
	})
}

// sendSessionEvent delivers one live event to everyone in the session. The
// change is already committed: a failed delivery does not undo it, and a
// reconnecting client reads the current state from its snapshot. Every
// occurrence gets its own event ID; subject keeps two people's events apart.
func (s *Service) sendSessionEvent(noticeCtx context.Context, sessionID, eventType, subject string, payload map[string]any) {
	if s.notifyEvent == nil {
		return
	}
	now := time.Now().UTC()
	eventID := fmt.Sprintf("%s:%s:%s:%d", eventType, sessionID, subject, now.UnixNano())
	err := s.notifyEvent(noticeCtx, sessionID, eventID, map[string]any{
		"type":      eventType,
		"event_id":  eventID,
		"timestamp": now.Format(time.RFC3339),
		"payload":   payload,
	})
	if err != nil {
		slog.WarnContext(noticeCtx, "session event not delivered", "type", eventType, "session_id", sessionID, "error", logging.SafeError(err))
	}
}

// recordAudit writes one moderation audit event when a sink is configured.
func (s *Service) recordAudit(ctx context.Context, event logging.AuditEvent) {
	if s.audit != nil {
		s.audit.Log(ctx, event)
	}
}
