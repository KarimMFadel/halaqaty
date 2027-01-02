package sessions

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"
)

const (
	// IdleTimeout ends a session that has had nobody in it for this long
	// (OQ-016). It is long enough that a short network drop does not end a class.
	IdleTimeout = 5 * time.Minute
	// MaxDuration ends a session however many people are in it (OQ-016).
	MaxDuration = 4 * time.Hour
	// connectionGrace is how long an admitted person may take to connect to
	// the media room before they count as absent.
	connectionGrace = time.Minute
	// endingSideEffectsTimeout bounds the steps after an ending is committed.
	endingSideEffectsTimeout = 10 * time.Second
	// eventNoticeTimeout bounds the delivery of a session event, so a slow
	// delivery never uses up the time to close the room.
	eventNoticeTimeout = 3 * time.Second
	// departureDisconnectTimeout is below the time the app waits for a departure
	// before coming back.
	departureDisconnectTimeout = 2 * time.Second
)

// Departure is the outcome of one person asking to leave.
type Departure struct {
	// Left is false only when the last present teacher or supervisor must
	// first choose between ending the session and just leaving.
	Left bool
	// OthersPresent counts the people that manager would leave behind. It is
	// zero for everyone else, who may no longer be entitled to know.
	OthersPresent int
}

// SessionEventNotifier delivers a live session event, such as its ending or a
// lock change, to everyone still subscribed to the session.
type SessionEventNotifier func(ctx context.Context, sessionID, eventID string, payload map[string]any) error

// PresenceChanges lists who a presence repair restored and who it recorded as
// gone.
type PresenceChanges struct {
	Restored []string
	Departed []string
}

// presenceStore is the persistence port for recorded departures and automatic
// endings.
type presenceStore interface {
	DatabaseTime(context.Context) (time.Time, error)
	FindRoomPresence(context.Context, MediaRoomRef, string) (string, bool, error)
	ReconcilePresence(context.Context, string, []string, time.Time) (PresenceChanges, error)
	BarredParticipants(context.Context, string, []string) ([]string, error)
	EndExpiredSession(context.Context, string, bool) (Session, bool, error)
	DepartSession(context.Context, string, string, bool) (Departure, error)
}

func (s *Service) presenceStore() (presenceStore, error) {
	store, ok := s.store.(presenceStore)
	if !ok {
		return nil, errors.New("session store does not support presence")
	}
	return store, nil
}

// SetSessionEventNotifier injects the realtime delivery used for every ending
// and every lock change.
func (s *Service) SetSessionEventNotifier(notify SessionEventNotifier) {
	if s != nil {
		s.notifyEvent = notify
	}
}

// LeaveSession records the caller's own departure. It needs no membership, so
// someone removed from the circle mid-session can still leave.
func (s *Service) LeaveSession(ctx context.Context, actorID, sessionID string, askIfLastManager bool) (Departure, error) {
	store, err := s.presenceStore()
	if err != nil {
		return Departure{}, err
	}
	departure, err := s.recordLeaving(ctx, store, sessionID, actorID, askIfLastManager)
	if err != nil || !departure.Left {
		return departure, err
	}
	s.disconnectDeparted(ctx, store, sessionID, actorID)
	return departure, nil
}

// recordLeaving records a departure and tells the others.
func (s *Service) recordLeaving(ctx context.Context, store presenceStore, sessionID, userID string, askIfLastManager bool) (Departure, error) {
	departure, err := store.DepartSession(ctx, sessionID, userID, askIfLastManager)
	if err != nil || !departure.Left {
		return departure, err
	}
	noticeCtx, cancel := noticeContext(ctx)
	defer cancel()
	s.announceLeft(noticeCtx, sessionID, userID)
	return departure, nil
}

// disconnectDeparted drops the media connection of someone who left. Their app
// is disconnecting too, but until it has, a sync would count them as present
// again. Best effort: the next sync settles whatever this misses, and someone
// disconnected while coming back can retry. It reports whether the provider
// needs another try.
func (s *Service) disconnectDeparted(ctx context.Context, store presenceStore, sessionID, userID string) (done bool) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), departureDisconnectTimeout)
	defer cancel()
	sess, err := s.store.GetSession(ctx, sessionID)
	if err != nil {
		return false
	}
	if sess.Status != SessionStatusActive || sess.MediaRoomRef == "" {
		return true
	}
	if _, returned, err := store.FindRoomPresence(ctx, sess.MediaRoomRef, userID); err != nil || returned {
		return err == nil
	}
	if err := s.gateway.RemoveParticipant(ctx, sess.MediaRoomRef, userID); err != nil {
		// IDs only: a provider error can name the media room.
		slog.WarnContext(ctx, "departed participant not disconnected", "session_id", sessionID, "user_id", userID)
		return false
	}
	return true
}

// ApplyMediaEvent handles a verified provider event. The event is only a hint:
// deliveries can be late, repeated or out of order, so a possible change is
// always settled from the people the provider has connected now.
func (s *Service) ApplyMediaEvent(ctx context.Context, event MediaWebhookEvent) error {
	store, err := s.presenceStore()
	if err != nil {
		return err
	}
	sessionID, present, err := store.FindRoomPresence(ctx, event.RoomRef, event.Identity)
	if errors.Is(err, ErrSessionNotFound) {
		return nil
	}
	if err != nil {
		return err
	}
	if (event.Type == EventParticipantJoined && present) || (event.Type == EventParticipantLeft && !present) {
		return nil
	}
	return s.syncPresence(ctx, store, sessionID, event.RoomRef)
}

// SettleActiveSession repairs the presence of one active session and ends it
// when it reached a limit. Without a fresh provider answer it never treats a
// session as empty; the duration limit applies regardless.
func (s *Service) SettleActiveSession(ctx context.Context, sess Session) error {
	store, err := s.presenceStore()
	if err != nil {
		return err
	}
	syncErr := s.syncPresence(ctx, store, sess.ID, sess.MediaRoomRef)
	ended, expired, err := store.EndExpiredSession(ctx, sess.ID, syncErr == nil)
	if err != nil {
		return errors.Join(syncErr, err)
	}
	if expired {
		s.announceEnding(ctx, ended, "")
	}
	return syncErr
}

func (s *Service) syncPresence(ctx context.Context, store presenceStore, sessionID string, roomRef MediaRoomRef) error {
	if roomRef == "" {
		return errors.New("sync presence: active session has no media room reference")
	}
	// Read before asking the provider, so a join or departure recorded in
	// between is newer than the answer and wins over it.
	observedAt, err := store.DatabaseTime(ctx)
	if err != nil {
		return err
	}
	listCtx, cancel := context.WithTimeout(ctx, RecoveryProviderTimeout)
	defer cancel()
	connected, err := s.gateway.ListParticipants(listCtx, roomRef)
	if err != nil {
		return fmt.Errorf("sync presence: %w", err)
	}
	changes, err := store.ReconcilePresence(ctx, sessionID, connected, observedAt)
	if err != nil {
		return err
	}
	noticeCtx, cancel := noticeContext(ctx)
	defer cancel()
	for _, userID := range changes.Restored {
		// Like a join: a round that started while they were away adds them.
		s.participantJoined(ctx, noticeCtx, sessionID, userID)
	}
	for _, userID := range changes.Departed {
		s.announceLeft(noticeCtx, sessionID, userID)
	}
	return s.disconnectBarred(ctx, store, sessionID, roomRef, connected)
}

// disconnectBarred drops connected people whose account was closed, who signed
// out of every device, or who were removed from the session or its circle: their media credential stays valid for up to an hour (ADR-024). The
// next sync retries whatever the provider refuses.
func (s *Service) disconnectBarred(ctx context.Context, store presenceStore, sessionID string, roomRef MediaRoomRef, connected []string) error {
	barred, err := store.BarredParticipants(ctx, sessionID, connected)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, RecoveryProviderTimeout)
	defer cancel()
	for _, userID := range barred {
		if err := s.gateway.RemoveParticipant(ctx, roomRef, userID); err != nil {
			// IDs only: a provider error can name the media room.
			slog.WarnContext(ctx, "barred participant not disconnected", "session_id", sessionID, "user_id", userID)
		}
	}
	return nil
}

// announceEnding runs the steps shared by manual and automatic endings once the
// ending is committed. endedBy is empty for automatic endings (OQ-044). None of
// them can undo the ending, and the caller going away must not skip them.
func (s *Service) announceEnding(ctx context.Context, ended Session, endedBy string) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), endingSideEffectsTimeout)
	defer cancel()
	if s.notifyEvent != nil {
		// Before closing the room, so people see an ending and not a lost call.
		// Someone who misses it learns it from the session list.
		noticeCtx, cancelNotice := context.WithTimeout(ctx, eventNoticeTimeout)
		_ = s.notifyEvent(noticeCtx, ended.ID, endedEventID(ended), endedEvent(ended, endedBy))
		cancelNotice()
	}
	if ended.MediaRoomRef != "" {
		// The reconciler retries cleanup of ended sessions.
		closeCtx, cancelClose := context.WithTimeout(ctx, RecoveryProviderTimeout)
		_ = s.gateway.CloseRoom(closeCtx, ended.MediaRoomRef)
		cancelClose()
	}
	if s.queueObserver != nil {
		// The bounded observer swallows failures; queue reconciliation repairs them.
		_ = s.queueObserver.OnSessionEnded(ctx, ended.ID)
	}
}

func endedEventID(ended Session) string { return sessionEventEnded + ":" + ended.ID }

func endedEvent(ended Session, endedBy string) map[string]any {
	endedAt := time.Now()
	if ended.ActualEnd != nil {
		endedAt = *ended.ActualEnd
	}
	var duration int64
	if ended.ActualStart != nil {
		duration = int64(endedAt.Sub(*ended.ActualStart).Seconds())
	}
	return map[string]any{
		"type":      sessionEventEnded,
		"event_id":  endedEventID(ended),
		"timestamp": endedAt.UTC().Format(time.RFC3339),
		"payload": map[string]any{
			"session_id": ended.ID, "ended_by": optionalString(endedBy),
			"end_reason": ended.EndReason, "duration_seconds": duration,
		},
	}
}
