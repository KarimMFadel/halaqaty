package auth

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/pgtx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ErrNameAnswerRequired rejects a deletion that leaves the name question open.
var ErrNameAnswerRequired = errors.New("the question about keeping the name needs an answer")

// ErrCirclesUnsettled rejects an archive list that differs from the owned active circles.
var ErrCirclesUnsettled = errors.New("circles to archive differ from the owned active circles")

// ClosureKind separates a pause from a request to erase the account.
type ClosureKind int

const (
	// ClosureDeactivation pauses the account with no time limit.
	ClosureDeactivation ClosureKind = iota + 1
	// ClosureDeletion starts the 30-day wait before erasure.
	ClosureDeletion
)

// AccountClosure is one confirmed request to close an account.
type AccountClosure struct {
	Kind             ClosureKind
	ArchiveCircleIDs []uuid.UUID
	// KeepName answers the name question. Nil means not answered.
	KeepName *bool
}

// OwnedCircle is an active circle its owner must settle before closing.
type OwnedCircle struct {
	ID               uuid.UUID `json:"circle_id"`
	Name             string    `json:"name"`
	HasActiveSession bool      `json:"has_active_session"`
}

// AccountClosureStatus tells a person what stands between them and closing.
type AccountClosureStatus struct {
	Available     bool          `json:"available"`
	InLiveSession bool          `json:"in_live_session"`
	AskKeepName   bool          `json:"ask_keep_name"`
	OwnedCircles  []OwnedCircle `json:"owned_circles"`
}

// CloseAccount ends access in one transaction and returns the erasure date,
// which is nil for a deactivation. It retries once after a deadlock. Accounts
// with a staff role or an owned circle are refused until T118 and T140.
func (r *SessionRepository) CloseAccount(ctx context.Context, userID string, closure AccountClosure) (*time.Time, error) {
	return pgtx.RetryDeadlock(func() (*time.Time, error) { return r.closeAccountOnce(ctx, userID, closure) })
}

func (r *SessionRepository) closeAccountOnce(ctx context.Context, userID string, closure AccountClosure) (*time.Time, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return nil, fmt.Errorf("begin account closure: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	if err := lockAccountForClosure(ctx, tx, userID); err != nil {
		return nil, err
	}
	keepName, err := checkAccountMayClose(ctx, tx, userID, closure)
	if err != nil {
		return nil, err
	}
	var eraseAfter *time.Time
	if err := tx.QueryRow(ctx, closeAccountQuery, userID, closure.Kind == ClosureDeletion, keepName).Scan(&eraseAfter); err != nil {
		return nil, fmt.Errorf("set closure state: %w", err)
	}
	if _, err := tx.Exec(ctx, deleteUserSessionsQuery, userID); err != nil {
		return nil, fmt.Errorf("revoke sessions: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, fmt.Errorf("commit account closure: %w", err)
	}
	return eraseAfter, nil
}

// lockAccountForClosure takes the identity lock before the user row, the order
// registration uses.
func lockAccountForClosure(ctx context.Context, tx pgx.Tx, userID string) error {
	var firebaseUID, lockedUID string
	err := tx.QueryRow(ctx, getFirebaseUIDForActiveAccountQuery, userID).Scan(&firebaseUID)
	if err == nil {
		if _, err := tx.Exec(ctx, lockFirebaseUIDQuery, firebaseUID); err != nil {
			return fmt.Errorf("lock sign-in identity: %w", err)
		}
		err = tx.QueryRow(ctx, lockActiveAccountQuery, userID).Scan(&lockedUID)
	}
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrAccountDeleted
	}
	if err != nil {
		return fmt.Errorf("lock account: %w", err)
	}
	if lockedUID != firebaseUID {
		return errors.New("sign-in identity changed while locking")
	}
	return nil
}

// checkAccountMayClose returns the answer to store for the name question.
func checkAccountMayClose(ctx context.Context, tx pgx.Tx, userID string, closure AccountClosure) (bool, error) {
	staff, err := accountFlag(ctx, tx, hasActiveManagerCircleQuery, userID)
	if err != nil {
		return false, err
	}
	if staff {
		return false, ErrAccountIneligible
	}
	if len(closure.ArchiveCircleIDs) != 0 {
		return false, ErrCirclesUnsettled
	}
	present, err := accountFlag(ctx, tx, hasActiveSessionParticipantQuery, userID)
	if err != nil {
		return false, err
	}
	if present {
		return false, ErrAccountActiveSession
	}
	if closure.Kind != ClosureDeletion {
		return false, nil
	}
	ask, err := accountFlag(ctx, tx, hasWrittenAboutOthersQuery, userID)
	if err != nil || !ask {
		return false, err
	}
	if closure.KeepName == nil {
		return false, ErrNameAnswerRequired
	}
	return *closure.KeepName, nil
}

type rowQuerier interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}

func accountFlag(ctx context.Context, db rowQuerier, query, userID string) (bool, error) {
	var flag bool
	if err := db.QueryRow(ctx, query, userID).Scan(&flag); err != nil {
		return false, fmt.Errorf("check account before closure: %w", err)
	}
	return flag, nil
}

// AccountClosureStatus reads what the person must settle. CloseAccount checks
// everything again under its locks.
func (r *SessionRepository) AccountClosureStatus(ctx context.Context, userID string) (AccountClosureStatus, error) {
	staff, err := accountFlag(ctx, r.pool, hasActiveManagerCircleQuery, userID)
	if err != nil {
		return AccountClosureStatus{}, err
	}
	present, err := accountFlag(ctx, r.pool, hasActiveSessionParticipantQuery, userID)
	if err != nil {
		return AccountClosureStatus{}, err
	}
	ask, err := accountFlag(ctx, r.pool, hasWrittenAboutOthersQuery, userID)
	if err != nil {
		return AccountClosureStatus{}, err
	}
	rows, err := r.pool.Query(ctx, ownedCirclesToSettleQuery, userID)
	if err != nil {
		return AccountClosureStatus{}, fmt.Errorf("list owned circles: %w", err)
	}
	circles, err := pgx.CollectRows(rows, pgx.RowToStructByPos[OwnedCircle])
	if err != nil {
		return AccountClosureStatus{}, fmt.Errorf("read owned circles: %w", err)
	}
	return AccountClosureStatus{Available: !staff, InLiveSession: present, AskKeepName: ask, OwnedCircles: circles}, nil
}
