package auth

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
)

// ErrNotPendingDeletion rejects a restore for an account that is not waiting
// for erasure.
var ErrNotPendingDeletion = errors.New("account is not waiting for erasure")

// ErrAccountNotRegistered means that no account has this sign-in identity. It
// wraps ErrAccountDeleted, so only a caller that asks for it tells them apart.
var ErrAccountNotRegistered = fmt.Errorf("no account has this identity: %w", ErrAccountDeleted)

// PendingDeletionError tells a sign-in made after the closure when the account
// will be erased. Nothing changed.
type PendingDeletionError struct {
	EraseAfter time.Time
}

func (e *PendingDeletionError) Error() string {
	return "account is waiting for erasure after " + e.EraseAfter.UTC().Format(time.RFC3339)
}

// SignIn is a verified Firebase sign-in asking for a backend session.
type SignIn struct {
	FirebaseUID string
	// Email is compared with the fingerprints of closed accounts when no account
	// matches the identity.
	Email string
	// AuthTime is when the person last entered their credentials. The session
	// counts from it, or from now if the token does not carry it.
	AuthTime time.Time
	// TokensValidAfter ends every backend session created before it (FR-063).
	TokensValidAfter time.Time
	// Session carries the new session; its UserID is set from the account.
	Session Session
	// CancelDeletion confirms the restore of an account waiting for erasure.
	CancelDeletion bool
}

// closedAccount is the closure state of the account a sign-in reached.
type closedAccount struct {
	userID     string
	deletedAt  *time.Time
	eraseAfter *time.Time
	gone       bool
	// closedByStaffAt is set while app staff keep the account closed (F-022).
	closedByStaffAt *time.Time
}

// keptClosed is true while only app staff can open the account.
func (a closedAccount) keptClosed() bool { return a.closedByStaffAt != nil && !a.gone }

// StartSession opens a backend session for a sign-in. A deactivated account is
// restored by a sign-in made after its closure. An account waiting for erasure
// returns a PendingDeletionError unless the sign-in confirms the restore. One
// that app staff closed returns a ClosedByStaffError. The
// sign-in ends the devices from before the last password reset. The account,
// its restore, and the sessions change together under the user lock.
func (r *SessionRepository) StartSession(ctx context.Context, in SignIn) (userID string, restored bool, err error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return "", false, fmt.Errorf("begin sign-in: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	account, err := lockAccountForSignIn(ctx, tx, in.FirebaseUID)
	if errors.Is(err, ErrAccountDeleted) {
		if closed := r.refuseClosedEmail(ctx, tx, in.Email); closed != nil {
			return "", false, closed
		}
	}
	if err != nil {
		return "", false, err
	}
	if account.keptClosed() {
		return "", false, staffClosureAnswer(ctx, tx, account)
	}
	restore, err := account.mayStart(in)
	if err != nil {
		return "", false, err
	}
	if restore {
		if _, err := tx.Exec(ctx, restoreAccountQuery, account.userID); err != nil {
			return "", false, fmt.Errorf("restore account: %w", err)
		}
	}
	if err := endDevicesFromBefore(ctx, tx, account.userID, in.TokensValidAfter); err != nil {
		return "", false, err
	}
	var signedInAt *time.Time
	if !in.AuthTime.IsZero() {
		signedInAt = &in.AuthTime
	}
	s := in.Session
	if _, err := tx.Exec(ctx, createSessionQuery, s.ID, account.userID, s.DeviceName, s.LastActivityAt.UTC(), s.ExpiresAt.UTC(), signedInAt); err != nil {
		return "", false, fmt.Errorf("create session: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return "", false, fmt.Errorf("commit sign-in: %w", err)
	}
	return account.userID, restore, nil
}

// endDevicesFromBefore revokes the sessions created before Firebase revoked the
// account's tokens, and stops their push. A signed-out device could register a
// new push token in the last hour of its ID token, and a push token does not
// name its session, so one revoked session ends all of them.
func endDevicesFromBefore(ctx context.Context, tx pgx.Tx, userID string, tokensValidAfter time.Time) error {
	revoked, err := tx.Exec(ctx, revokeSessionsCreatedBeforeQuery, userID, tokensValidAfter)
	if err != nil {
		return fmt.Errorf("revoke sessions from before the reset: %w", err)
	}
	if revoked.RowsAffected() > 0 {
		_, err = tx.Exec(ctx, deleteAllDeviceTokensQuery, userID)
	} else {
		_, err = tx.Exec(ctx, deleteDeviceTokensCreatedBeforeQuery, userID, tokensValidAfter)
	}
	if err != nil {
		return fmt.Errorf("delete push tokens from before the reset: %w", err)
	}
	return nil
}

// mayStart decides whether the sign-in gets a session and whether that
// restores the account.
func (a closedAccount) mayStart(in SignIn) (restore bool, err error) {
	if a.deletedAt == nil {
		if in.CancelDeletion {
			return false, ErrNotPendingDeletion
		}
		return false, nil
	}
	if a.gone || !in.AuthTime.After(*a.deletedAt) {
		return false, ErrAccountDeleted
	}
	switch {
	case a.eraseAfter == nil && in.CancelDeletion:
		return false, ErrNotPendingDeletion
	case a.eraseAfter != nil && !in.CancelDeletion:
		return false, &PendingDeletionError{EraseAfter: *a.eraseAfter}
	}
	return true, nil
}

// ClosedAccountAnswer explains why registration found a closed account: the
// closure by app staff, the erasure date for a sign-in made after a deletion
// request, and
// ErrAccountDeleted otherwise.
func (r *SessionRepository) ClosedAccountAnswer(ctx context.Context, firebaseUID string, authTime time.Time) error {
	var account closedAccount
	err := r.pool.QueryRow(ctx, readAccountForSignInQuery, firebaseUID).Scan(&account.userID, &account.deletedAt, &account.eraseAfter, &account.gone, &account.closedByStaffAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrAccountDeleted
	}
	if err != nil {
		return fmt.Errorf("read closed account: %w", err)
	}
	if account.deletedAt == nil {
		return fmt.Errorf("read closed account: the account is open")
	}
	if account.keptClosed() {
		return staffClosureAnswer(ctx, r.pool, account)
	}
	if _, err := account.mayStart(SignIn{AuthTime: authTime}); err != nil {
		return err
	}
	return ErrAccountDeleted
}

// lockAccountForSignIn takes the identity lock, then the user row, in the
// order registration and closing use.
func lockAccountForSignIn(ctx context.Context, tx pgx.Tx, firebaseUID string) (closedAccount, error) {
	if _, err := tx.Exec(ctx, lockFirebaseUIDQuery, firebaseUID); err != nil {
		return closedAccount{}, fmt.Errorf("lock sign-in identity: %w", err)
	}
	var account closedAccount
	err := tx.QueryRow(ctx, lockAccountForSignInQuery, firebaseUID).Scan(&account.userID, &account.deletedAt, &account.eraseAfter, &account.gone, &account.closedByStaffAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return closedAccount{}, ErrAccountNotRegistered
	}
	if err != nil {
		return closedAccount{}, fmt.Errorf("lock account for sign-in: %w", err)
	}
	return account, nil
}
