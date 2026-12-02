package chat

import (
	"context"
	"fmt"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
)

// NotificationEligibilityRecheck checks current visibility of a message before push delivery.
func (r *Repository) NotificationEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
	if intent.SourceRef.Type != notifications.SourceMessage || intent.SourceRef.ID == uuid.Nil {
		return false, nil
	}
	var query string
	switch intent.Type {
	case notifications.EventGroupMessage:
		query = groupNotificationEligibleQuery
	case notifications.EventPrivateMessage:
		query = directNotificationEligibleQuery
	default:
		return false, nil
	}
	var eligible bool
	if err := r.pool.QueryRow(ctx, query, intent.SourceRef.ID, intent.UserID).Scan(&eligible); err != nil {
		return false, fmt.Errorf("check message notification eligibility: %w", err)
	}
	return eligible, nil
}
