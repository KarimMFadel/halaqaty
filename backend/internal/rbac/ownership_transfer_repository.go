package rbac

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// PendingOwnershipTransfer returns the stored pending request of a circle. Its
// State says whether it is still valid.
func (r *Repository) PendingOwnershipTransfer(ctx context.Context, circleID string) (OwnershipTransfer, error) {
	return r.findOwnershipTransfer(ctx, pendingOwnershipTransferQuery, circleID)
}

// FindOwnershipTransfer returns one request by its ID.
func (r *Repository) FindOwnershipTransfer(ctx context.Context, transferID string) (OwnershipTransfer, error) {
	return r.findOwnershipTransfer(ctx, findOwnershipTransferQuery, transferID)
}

// LockOwnershipTransfer locks one request and reads it again. Lock both people
// and the circle first, so that its State cannot change afterwards.
func (r *Repository) LockOwnershipTransfer(ctx context.Context, transferID string) (OwnershipTransfer, error) {
	if _, err := r.q.Exec(ctx, lockOwnershipTransferQuery, transferID); err != nil {
		return OwnershipTransfer{}, fmt.Errorf("lock ownership transfer: %w", err)
	}
	return r.FindOwnershipTransfer(ctx, transferID)
}

func (r *Repository) findOwnershipTransfer(ctx context.Context, query, id string) (OwnershipTransfer, error) {
	transfer, err := scanOwnershipTransfer(r.q.QueryRow(ctx, query, id))
	if errors.Is(err, pgx.ErrNoRows) {
		return OwnershipTransfer{}, ErrTransferNotFound
	}
	if err != nil {
		return OwnershipTransfer{}, fmt.Errorf("find ownership transfer: %w", err)
	}
	return transfer, nil
}

// InsertOwnershipTransfer stores a request that expires after 7 days.
func (r *Repository) InsertOwnershipTransfer(ctx context.Context, circleID, fromID, toID string) (OwnershipTransfer, error) {
	var id string
	if err := r.q.QueryRow(ctx, insertOwnershipTransferQuery, circleID, fromID, toID).Scan(&id); err != nil {
		return OwnershipTransfer{}, fmt.Errorf("insert ownership transfer: %w", err)
	}
	return r.FindOwnershipTransfer(ctx, id)
}

// ResolveOwnershipTransfer ends one pending request.
func (r *Repository) ResolveOwnershipTransfer(ctx context.Context, transferID, state string) error {
	result, err := r.q.Exec(ctx, resolveOwnershipTransferQuery, transferID, state)
	if err != nil {
		return fmt.Errorf("resolve ownership transfer: %w", err)
	}
	if result.RowsAffected() != 1 {
		return ErrTransferConflict
	}
	return nil
}

// cancelBrokenOwnershipTransfer runs in the transaction that changed the role,
// the membership, or the owner. The circle must be locked first.
func (r *Repository) cancelBrokenOwnershipTransfer(ctx context.Context, circleID string) error {
	if _, err := r.q.Exec(ctx, cancelBrokenOwnershipTransferQuery, circleID); err != nil {
		return fmt.Errorf("cancel broken ownership transfer: %w", err)
	}
	return nil
}

// ListReceivedOwnershipTransfers returns the valid requests waiting for one
// person's answer, newest first.
func (r *Repository) ListReceivedOwnershipTransfers(ctx context.Context, userID string) ([]OwnershipTransfer, error) {
	return r.listOwnershipTransfers(ctx, listReceivedOwnershipTransfersQuery, userID)
}

// OwnedCircleTransfers returns the last request the owner sent for each circle
// that is still theirs to settle, by circle ID.
func (r *Repository) OwnedCircleTransfers(ctx context.Context, ownerID string) (map[uuid.UUID]OwnershipTransfer, error) {
	transfers, err := r.listOwnershipTransfers(ctx, ownedCircleTransfersQuery, ownerID)
	if err != nil {
		return nil, err
	}
	byCircle := make(map[uuid.UUID]OwnershipTransfer, len(transfers))
	for _, transfer := range transfers {
		circleID, err := uuid.Parse(transfer.CircleID)
		if err != nil {
			return nil, fmt.Errorf("parse circle of ownership transfer: %w", err)
		}
		byCircle[circleID] = transfer
	}
	return byCircle, nil
}

func (r *Repository) listOwnershipTransfers(ctx context.Context, query, userID string) ([]OwnershipTransfer, error) {
	rows, err := r.q.Query(ctx, query, userID)
	if err != nil {
		return nil, fmt.Errorf("list ownership transfers: %w", err)
	}
	transfers, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (OwnershipTransfer, error) {
		return scanOwnershipTransfer(row)
	})
	if err != nil {
		return nil, fmt.Errorf("read ownership transfers: %w", err)
	}
	return transfers, nil
}

func scanOwnershipTransfer(row pgx.Row) (OwnershipTransfer, error) {
	var t OwnershipTransfer
	err := row.Scan(&t.ID, &t.CircleID, &t.CircleName, &t.FromUserID, &t.FromDisplayName,
		&t.ToUserID, &t.ToDisplayName, &t.State, &t.CreatedAt, &t.ExpiresAt)
	t.CreatedAt, t.ExpiresAt = t.CreatedAt.UTC(), t.ExpiresAt.UTC()
	return t, err
}
