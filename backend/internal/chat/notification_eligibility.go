package chat

import (
	"context"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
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

// UnreadConversation stands for the unread notices of one circle's group, or of
// one person who wrote directly. Exactly one of CircleID and SenderID is set.
type UnreadConversation struct {
	Type            notifications.EventType
	LatestMessageID uuid.UUID
	Count           int
	LatestAt        time.Time
	CircleID        *string
	SenderID        *string
	SenderName      *string
}

// ListUnreadConversations returns the user's newest conversations with unread
// notices. It leaves out what they read, and what they may no longer see.
func (r *Repository) ListUnreadConversations(ctx context.Context, userID string, limit int) ([]UnreadConversation, error) {
	rows, err := r.pool.Query(ctx, listUnreadConversationsQuery, userID, limit)
	if err != nil {
		return nil, fmt.Errorf("list unread conversations: %w", err)
	}
	conversations, err := pgx.CollectRows(rows, pgx.RowToStructByPos[UnreadConversation])
	if err != nil {
		return nil, fmt.Errorf("read unread conversations: %w", err)
	}
	return conversations, nil
}
