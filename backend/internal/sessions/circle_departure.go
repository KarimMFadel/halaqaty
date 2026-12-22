package sessions

import (
	"context"
	"errors"
	"fmt"
	"log/slog"

	"github.com/jackc/pgx/v5"
)

// activeCircleSessionFinder finds the running session of a circle.
type activeCircleSessionFinder interface {
	ActiveSessionInCircle(ctx context.Context, circleID string) (string, bool, error)
}

// ActiveSessionInCircle returns the ID of the circle's active session, if any.
func (r *Repository) ActiveSessionInCircle(ctx context.Context, circleID string) (string, bool, error) {
	var id string
	err := r.pool.QueryRow(ctx, activeCircleSessionQuery, circleID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", false, nil
	}
	if err != nil {
		return "", false, fmt.Errorf("find active circle session: %w", err)
	}
	return id, true, nil
}

// MemberDeparted takes someone who left a circle, or was removed from it, out
// of the circle's live session: it records their departure and drops their
// media connection, whose credential would otherwise last up to an hour (T100).
// Their queue entry stays. Best effort: the presence sync drops anyone it
// misses, because they are no longer a member.
func (s *Service) MemberDeparted(ctx context.Context, circleID, userID string) {
	finder, ok := s.store.(activeCircleSessionFinder)
	if !ok {
		return
	}
	store, err := s.presenceStore()
	if err != nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), departureDisconnectTimeout)
	defer cancel()
	sessionID, active, err := finder.ActiveSessionInCircle(ctx, circleID)
	if err != nil || !active {
		return
	}
	if _, err := store.DepartSession(ctx, sessionID, userID, false); err != nil {
		// IDs only, as for any provider or presence failure.
		slog.WarnContext(ctx, "departed member not taken out of session", "session_id", sessionID, "user_id", userID)
		return
	}
	s.disconnectDeparted(ctx, store, sessionID, userID)
}
