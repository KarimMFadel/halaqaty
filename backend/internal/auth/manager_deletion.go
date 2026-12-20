package auth

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"sort"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/pgtx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// ManagerNoticeProjector writes one mandatory notice inside the closure transaction.
type ManagerNoticeProjector func(context.Context, pgx.Tx, uuid.UUID, uuid.UUID, time.Time) error

// SetManagerNoticeProjector installs the required durable notification handoff.
func (r *SessionRepository) SetManagerNoticeProjector(projector ManagerNoticeProjector) {
	r.managerNoticeProjector = projector
}

// SetNotificationTransactionWrapper enables post-commit notification signals.
func (r *SessionRepository) SetNotificationTransactionWrapper(wrap func(pgx.Tx) pgx.Tx) {
	r.wrapNotificationTx = wrap
}

// SupervisorHandoff carries a request-only supervisor selection for one owned circle.
type SupervisorHandoff struct {
	CircleID         uuid.UUID `json:"circle_id"`
	SupervisorUserID uuid.UUID `json:"supervisor_user_id"`
}

// ErrSupervisorHandoffRequired rejects incomplete or ineligible manager handoffs.
var ErrSupervisorHandoffRequired = errors.New("designated supervisor required for every owned active circle")

// ErrManagerAccountRequired rejects manager closure for a non-manager account.
var ErrManagerAccountRequired = errors.New("manager account required")

// ErrManagerClosureBusy indicates a concurrent recipient operation; retry closure.
var ErrManagerClosureBusy = errors.New("manager closure recipient is busy; retry")

// CloseManagerAccount atomically archives owned circles, creates mandatory
// member notices, and tombstones the account. It is not wired to the HTTP path
// until operational readiness and security review are complete. It retries once
// after a deadlock.
func (r *SessionRepository) CloseManagerAccount(ctx context.Context, userID string, handoffs []SupervisorHandoff) (string, error) {
	return pgtx.RetryDeadlock(func() (string, error) { return r.closeManagerAccountOnce(ctx, userID, handoffs) })
}

func (r *SessionRepository) closeManagerAccountOnce(ctx context.Context, userID string, handoffs []SupervisorHandoff) (string, error) {
	if r.managerNoticeProjector == nil {
		return "", errors.New("manager notification handoff is unavailable")
	}
	ownerID, err := uuid.Parse(userID)
	if err != nil {
		return "", fmt.Errorf("parse manager id: %w", err)
	}
	selected := make(map[uuid.UUID]uuid.UUID, len(handoffs))
	lockedUsers := map[uuid.UUID]struct{}{ownerID: {}}
	for _, handoff := range handoffs {
		if handoff.CircleID == uuid.Nil || handoff.SupervisorUserID == uuid.Nil || selected[handoff.CircleID] != uuid.Nil {
			return "", ErrSupervisorHandoffRequired
		}
		selected[handoff.CircleID] = handoff.SupervisorUserID
		lockedUsers[handoff.SupervisorUserID] = struct{}{}
	}
	userLocks := make([]uuid.UUID, 0, len(lockedUsers))
	for id := range lockedUsers {
		userLocks = append(userLocks, id)
	}
	sort.Slice(userLocks, func(i, j int) bool { return userLocks[i].String() < userLocks[j].String() })
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return "", fmt.Errorf("begin manager closure transaction: %w", err)
	}
	if r.wrapNotificationTx != nil {
		tx = r.wrapNotificationTx(tx)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var firebaseUID string
	if err := tx.QueryRow(ctx, getFirebaseUIDForActiveAccountQuery, userID).Scan(&firebaseUID); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return "", ErrAccountDeleted
		}
		return "", fmt.Errorf("load manager identity: %w", err)
	}
	if _, err := tx.Exec(ctx, lockFirebaseUIDQuery, firebaseUID); err != nil {
		return "", fmt.Errorf("lock manager identity: %w", err)
	}
	var lockedUID string
	for _, id := range userLocks {
		var currentUID string
		if err := tx.QueryRow(ctx, lockActiveAccountQuery, id).Scan(&currentUID); err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				if id == ownerID {
					return "", ErrAccountDeleted
				}
				return "", ErrSupervisorHandoffRequired
			}
			return "", fmt.Errorf("lock manager handoff account: %w", err)
		}
		if id == ownerID {
			lockedUID = currentUID
		}
	}
	if lockedUID != firebaseUID {
		return "", errors.New("manager identity changed while locking")
	}
	var activeParticipant bool
	if err := tx.QueryRow(ctx, hasActiveSessionParticipantQuery, userID).Scan(&activeParticipant); err != nil {
		return "", fmt.Errorf("check active sessions: %w", err)
	}
	if activeParticipant {
		return "", ErrAccountActiveSession
	}

	rows, err := tx.Query(ctx, ownedActiveCirclesForDeletionQuery, userID)
	if err != nil {
		return "", fmt.Errorf("lock owned circles: %w", err)
	}
	var circles []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			return "", fmt.Errorf("scan owned circle: %w", err)
		}
		circles = append(circles, id)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return "", fmt.Errorf("list owned circles: %w", err)
	}
	rows.Close()
	if len(selected) != len(circles) {
		return "", ErrSupervisorHandoffRequired
	}
	if len(circles) == 0 {
		var manager bool
		if err := tx.QueryRow(ctx, hasActiveManagerCircleQuery, userID).Scan(&manager); err != nil {
			return "", fmt.Errorf("check manager circles: %w", err)
		}
		if !manager {
			return "", ErrManagerAccountRequired
		}
	}

	for _, circleID := range circles {
		supervisorID := selected[circleID]
		if supervisorID == uuid.Nil {
			return "", ErrSupervisorHandoffRequired
		}
		var lockedSupervisor uuid.UUID
		if err := tx.QueryRow(ctx, activeSupervisorForDeletionQuery, circleID, supervisorID).Scan(&lockedSupervisor); err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				return "", ErrSupervisorHandoffRequired
			}
			return "", fmt.Errorf("validate designated supervisor: %w", err)
		}
	}
	allRecipients := make(map[uuid.UUID][]uuid.UUID, len(circles))
	for _, circleID := range circles {
		recipients, err := tx.Query(ctx, circleDeletionRecipientsQuery, circleID, userID)
		if err != nil {
			return "", fmt.Errorf("list deletion notice recipients: %w", err)
		}
		var memberIDs []uuid.UUID
		for recipients.Next() {
			var memberID uuid.UUID
			if err := recipients.Scan(&memberID); err != nil {
				recipients.Close()
				return "", fmt.Errorf("scan deletion notice recipient: %w", err)
			}
			memberIDs = append(memberIDs, memberID)
		}
		if err := recipients.Err(); err != nil {
			recipients.Close()
			return "", fmt.Errorf("iterate deletion notice recipients: %w", err)
		}
		recipients.Close()
		allRecipients[circleID] = memberIDs
	}
	for _, memberIDs := range allRecipients {
		for _, memberID := range memberIDs {
			var lockedID uuid.UUID
			if err := tx.QueryRow(ctx, lockDeletionRecipientQuery, memberID).Scan(&lockedID); err != nil {
				var pgErr *pgconn.PgError
				if errors.Is(err, pgx.ErrNoRows) || (errors.As(err, &pgErr) && pgErr.Code == "55P03") {
					return "", ErrManagerClosureBusy
				}
				return "", fmt.Errorf("lock deletion notice recipient: %w", err)
			}
		}
	}
	now := time.Now().UTC()
	for _, circleID := range circles {
		for _, memberID := range allRecipients[circleID] {
			err := r.managerNoticeProjector(ctx, tx, memberID, circleID, now)
			if err != nil {
				return "", fmt.Errorf("create required member notice: %w", err)
			}
		}
		result, err := tx.Exec(ctx, archiveCircleForManagerDeletionQuery, circleID, userID)
		if err != nil {
			return "", fmt.Errorf("archive owned circle: %w", err)
		}
		if result.RowsAffected() != 1 {
			return "", ErrSupervisorHandoffRequired
		}
	}
	uidHash := sha256.Sum256([]byte(firebaseUID))
	if _, err := tx.Exec(ctx, closeAccountQuery, userID, uidHash[:]); err != nil {
		return "", fmt.Errorf("tombstone manager: %w", err)
	}
	if _, err := tx.Exec(ctx, scrubClosedProfileQuery, userID); err != nil {
		return "", fmt.Errorf("scrub manager profile: %w", err)
	}
	if _, err := tx.Exec(ctx, deleteUserSessionsQuery, userID); err != nil {
		return "", fmt.Errorf("revoke manager sessions: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return "", fmt.Errorf("commit manager closure: %w", err)
	}
	return firebaseUID, nil
}
