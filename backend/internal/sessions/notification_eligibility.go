package sessions

import (
	"context"
	"fmt"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
)

// LifecycleNotificationEligibilityRecheck checks current session notification recipient authorization.
func (r *Repository) LifecycleNotificationEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
	if intent.SourceRef.Type != notifications.SourceSession || intent.SourceRef.ID == uuid.Nil {
		return false, nil
	}
	var query string
	switch intent.Type {
	case notifications.EventSessionStarted:
		query = sessionStartedNotificationEligibleQuery
	case notifications.EventSessionEnded:
		query = sessionEndedNotificationEligibleQuery
	default:
		return false, nil
	}
	var eligible bool
	if err := r.pool.QueryRow(ctx, query, intent.SourceRef.ID, intent.UserID).Scan(&eligible); err != nil {
		return false, fmt.Errorf("check session notification eligibility: %w", err)
	}
	return eligible, nil
}
