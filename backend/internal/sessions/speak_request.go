package sessions

import (
	"context"
	"errors"
	"sync"
	"time"

	"github.com/google/uuid"
)

const (
	// speakRequestInterval is the minimum gap between requests to the same
	// participant, whoever asks (XF-006).
	speakRequestInterval = 15 * time.Second
	// speakRequestLifetime is how long the participant's prompt stays open.
	speakRequestLifetime = 20 * time.Second
)

// SpeakRequestNotifier delivers one live event to one participant of a session.
type SpeakRequestNotifier func(ctx context.Context, sessionID, userID string, payload map[string]any) error

// speakRequestLimiter remembers recent requests per session participant. State
// is per process, like the chat send limiter.
type speakRequestLimiter struct {
	now func() time.Time

	mu   sync.Mutex
	last map[string]time.Time
}

func newSpeakRequestLimiter() *speakRequestLimiter {
	return &speakRequestLimiter{now: time.Now, last: map[string]time.Time{}}
}

// reserve claims the interval for key and drops expired entries.
func (l *speakRequestLimiter) reserve(key string) (time.Time, bool) {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := l.now()
	for k, at := range l.last {
		if now.Sub(at) >= speakRequestInterval {
			delete(l.last, k)
		}
	}
	if _, limited := l.last[key]; limited {
		return now, false
	}
	l.last[key] = now
	return now, true
}

// release undoes a reservation whose delivery failed.
func (l *speakRequestLimiter) release(key string) {
	l.mu.Lock()
	defer l.mu.Unlock()
	delete(l.last, key)
}

// SetSpeakRequestNotifier injects the realtime delivery used by RequestToSpeak.
func (s *Service) SetSpeakRequestNotifier(notify SpeakRequestNotifier) {
	if s != nil {
		s.notifySpeakRequest = notify
	}
}

// RequestToSpeak asks one present participant to open their own microphone. It
// never touches media or the recitation queue, and nothing is stored.
func (s *Service) RequestToSpeak(ctx context.Context, actorID, sessionID, targetID string) error {
	sess, err := s.store.GetSession(ctx, sessionID)
	if err != nil {
		return err
	}
	role, err := s.authorize(ctx, sess.CircleID, actorID, true)
	if err != nil {
		return err
	}
	if err := validateActive(sess); err != nil {
		return err
	}
	if targetID == actorID {
		return ErrSpeakRequestSelf
	}
	store, err := s.moderationStore()
	if err != nil {
		return err
	}
	participants, err := store.ListSessionParticipants(ctx, sess.ID)
	if err != nil {
		return err
	}
	if !isPresent(participants, targetID) {
		return ErrSessionNotFound
	}
	if s.notifySpeakRequest == nil {
		return errors.New("speak request delivery is not configured")
	}
	// Someone removed from the circle can still be connected for a moment.
	targetRole, err := s.roles.RoleInCircle(ctx, sess.CircleID, targetID)
	if err != nil {
		return err
	}
	if targetRole == "" {
		return ErrSessionNotFound
	}
	key := sess.ID + ":" + targetID
	now, ok := s.speakRequests.reserve(key)
	if !ok {
		return ErrSpeakRequestLimited
	}
	if err := s.notifySpeakRequest(ctx, sess.ID, targetID, map[string]any{
		"type":        sessionEventSpeakRequested,
		"event_id":    uuid.NewString(),
		"occurred_at": now.UTC().Format(time.RFC3339),
		"payload": map[string]any{
			"session_id":        sess.ID,
			"requested_by_role": role,
			"expires_at":        now.Add(speakRequestLifetime).UTC().Format(time.RFC3339),
		},
	}); err != nil {
		s.speakRequests.release(key)
		return err
	}
	return nil
}

func isPresent(participants []ParticipantPresence, userID string) bool {
	for _, p := range participants {
		if p.UserID == userID {
			return p.IsCurrentlyPresent
		}
	}
	return false
}
