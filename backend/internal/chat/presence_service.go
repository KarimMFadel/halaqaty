package chat

import (
	"context"
	"fmt"
	"slices"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/pgtx"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

// PresenceService records durable chat presence facts.
type PresenceService struct {
	repo       *Repository
	membership MembershipReader
}

// NewPresenceService constructs the chat presence service.
func NewPresenceService(repo *Repository, membership MembershipReader) *PresenceService {
	return &PresenceService{repo: repo, membership: membership}
}

// MaxReadBatch is the most messages one request can mark as read: the largest
// history page.
const MaxReadBatch = MaxHistoryPageSize

// MarkGroupMessagesRead records the reader's read facts idempotently. The
// circle membership, archive state, and visibility of each message are
// rechecked and locked in the same transaction immediately before persistence.
// Messages the reader cannot mark are skipped; if none is left, it fails.
func (s *PresenceService) MarkGroupMessagesRead(ctx context.Context, readerID, circleID uuid.UUID, messageIDs ...uuid.UUID) error {
	if err := authorizeActiveCircleMember(ctx, s.membership, readerID, circleID, func(metrics.ChatDenial) {}); err != nil {
		return err
	}
	err := s.markRead(ctx, readerID, func(tx *Tx) ([]readTarget, error) {
		if err := tx.LockActiveCircleMember(ctx, circleID, readerID); err != nil {
			return nil, err
		}
		return tx.LockVisibleGroupMessagesForRead(ctx, circleID, readerID, messageIDs...)
	})
	if err != nil {
		return fmt.Errorf("mark group messages read: %w", err)
	}
	return nil
}

// MarkDirectMessagesRead records an eligible recipient's read facts
// idempotently. The pair relationship and each message are rechecked in the
// transaction immediately before persistence. Messages the reader cannot mark
// are skipped; if none is left, it fails.
func (s *PresenceService) MarkDirectMessagesRead(ctx context.Context, readerID, peerID uuid.UUID, messageIDs ...uuid.UUID) error {
	err := s.markRead(ctx, readerID, func(tx *Tx) ([]readTarget, error) {
		return tx.LockEligibleDirectMessagesForRead(ctx, readerID, peerID, messageIDs...)
	})
	if err != nil {
		return fmt.Errorf("mark direct messages read: %w", err)
	}
	return nil
}

// markRead locks and records in one transaction. It holds many messages at
// once, so a deletion that takes them in another order can block it.
func (s *PresenceService) markRead(ctx context.Context, readerID uuid.UUID, lock func(*Tx) ([]readTarget, error)) error {
	_, err := pgtx.RetryDeadlock(func() (struct{}, error) {
		return struct{}{}, s.repo.WithTx(ctx, func(tx *Tx) error {
			targets, err := lock(tx)
			if err != nil {
				return err
			}
			return recordReads(ctx, tx, readerID, targets)
		})
	})
	return err
}

// recordReads stores the read facts of targets, which come newest first, and
// one event for each sender with a new fact. The event names the newest of
// them; FindReadBatch finds the others.
func recordReads(ctx context.Context, tx *Tx, readerID uuid.UUID, targets []readTarget) error {
	ids := make([]uuid.UUID, len(targets))
	for i, target := range targets {
		ids[i] = target.messageID
	}
	inserted, err := tx.InsertMessageReads(ctx, readerID, ids...)
	if err != nil {
		return err
	}
	told := map[uuid.UUID]bool{}
	for _, target := range targets {
		if told[target.senderID] || !slices.Contains(inserted, target.messageID) {
			continue
		}
		told[target.senderID] = true
		if err := tx.InsertOutboxEvent(ctx, target.messageID, realtime.EventChatMessageRead, &readerID); err != nil {
			return err
		}
	}
	return nil
}
