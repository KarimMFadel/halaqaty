package auth

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

var (
	// ErrStaffAccount refuses to act on an app staff account. The mark is
	// removed on the server first.
	ErrStaffAccount = errors.New("the account belongs to app staff")
	// ErrAlreadyClosedByStaff refuses to close an account twice.
	ErrAlreadyClosedByStaff = errors.New("the account is already closed by staff")
	// ErrNotClosedByStaff refuses what only an account closed by staff may ask.
	ErrNotClosedByStaff = errors.New("the account is not closed by staff")
)

// ClosedByStaffError answers a verified sign-in to an account that app staff
// closed. Only the erasure date may change after it (F-022, OQ-080).
type ClosedByStaffError struct {
	// Reason and Explanation are empty for an email known only by fingerprint.
	Reason, Explanation string
	// Language is the profile language, for the page that shows the closure.
	Language   string
	ClosedAt   time.Time
	EraseAfter *time.Time
}

func (e *ClosedByStaffError) Error() string { return "account is closed by staff" }

// SetClosedEmailKey sets the key of the fingerprints kept after erasure.
// Without it none is kept or checked.
func (r *SessionRepository) SetClosedEmailKey(key string) { r.closedEmailKey = []byte(key) }

// CloseByStaffInTx closes an account so that signing in cannot reopen it. It
// signs every device out, cancels waiting requests, archives the circles the
// person owns and offers them for takeover. It returns those circles. Their
// live sessions are ended by the caller after the commit. It needs both circle
// notices, and follows the lock order of closeAccountOnce.
func (r *SessionRepository) CloseByStaffInTx(ctx context.Context, tx pgx.Tx, userID string) ([]uuid.UUID, error) {
	if r.archiveNotice == nil || r.takeoverNotice == nil {
		return nil, errors.New("close account by staff: circle notices are not configured")
	}
	firebaseUID, err := openAccountIdentity(ctx, tx, accountToCloseQuery, userID)
	if err != nil {
		return nil, err
	}
	expected, err := circleIDs(ctx, tx, ownedActiveCircleIDsQuery, userID)
	if err != nil {
		return nil, err
	}
	for _, circleID := range expected {
		if _, err := tx.Exec(ctx, lockCircleArchiveQuery, circleID); err != nil {
			return nil, fmt.Errorf("lock circle archive: %w", err)
		}
	}
	if err := lockAccountToClose(ctx, tx, userID, firebaseUID); err != nil {
		return nil, err
	}
	circles, err := circleIDs(ctx, tx, lockOwnedActiveCirclesQuery, userID)
	if err != nil {
		return nil, err
	}
	if !slices.Equal(circles, expected) {
		return nil, ErrOwnedCirclesChanged
	}
	owner, err := uuid.Parse(userID)
	if err != nil {
		return nil, fmt.Errorf("account ID: %w", err)
	}
	archived := make([]ArchivedCircle, len(circles))
	for i, circleID := range circles {
		archived[i] = ArchivedCircle{CircleID: circleID, OwnerID: owner}
	}
	if err := r.archiveListedCircles(ctx, tx, archived); err != nil {
		return nil, err
	}
	for _, query := range []string{lockAccountStronglyQuery, cancelOwnershipTransfersQuery, cancelJoinRequestsQuery, closeAccountByStaffQuery, deleteUserSessionsQuery} {
		if _, err := tx.Exec(ctx, query, userID); err != nil {
			return nil, fmt.Errorf("close account by staff: %w", err)
		}
	}
	return circles, nil
}

// lockAccountToClose takes the identity lock before the user row, the order
// sign-in uses.
func lockAccountToClose(ctx context.Context, tx pgx.Tx, userID, firebaseUID string) error {
	if _, err := tx.Exec(ctx, lockFirebaseUIDQuery, firebaseUID); err != nil {
		return fmt.Errorf("lock sign-in identity: %w", err)
	}
	var lockedUID string
	var staff, closed bool
	err := tx.QueryRow(ctx, lockAccountToCloseQuery, userID).Scan(&lockedUID, &staff, &closed)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return ErrAccountDeleted
	case err != nil:
		return fmt.Errorf("lock account to close: %w", err)
	case lockedUID != firebaseUID:
		return errors.New("sign-in identity changed while locking")
	case staff:
		return ErrStaffAccount
	case closed:
		return ErrAlreadyClosedByStaff
	}
	return nil
}

// ReopenByStaffInTx undoes CloseByStaffInTx and opens again those of the given
// circles that the person still owns, returning them. A person who had paused
// the account or asked for deletion is back in that state, and the circles stay
// archived for a teacher or supervisor to take over after erasure.
func (r *SessionRepository) ReopenByStaffInTx(ctx context.Context, tx pgx.Tx, userID string, circles []uuid.UUID) ([]uuid.UUID, error) {
	circles = slices.SortedFunc(slices.Values(circles), func(a, b uuid.UUID) int { return strings.Compare(a.String(), b.String()) })
	for _, circleID := range circles {
		if _, err := tx.Exec(ctx, lockCircleArchiveQuery, circleID); err != nil {
			return nil, fmt.Errorf("lock circle archive: %w", err)
		}
	}
	firebaseUID, err := openAccountIdentity(ctx, tx, accountToCloseQuery, userID)
	if err != nil {
		return nil, err
	}
	if _, err := tx.Exec(ctx, lockFirebaseUIDQuery, firebaseUID); err != nil {
		return nil, fmt.Errorf("lock sign-in identity: %w", err)
	}
	tag, err := tx.Exec(ctx, reopenAccountByStaffQuery, userID)
	if err != nil {
		return nil, fmt.Errorf("reopen account by staff: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return nil, ErrNotClosedByStaff
	}
	rows, err := tx.Query(ctx, reopenOwnedCirclesQuery, circles, userID)
	if err != nil {
		return nil, fmt.Errorf("reopen owned circles: %w", err)
	}
	reopened, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, fmt.Errorf("read reopened circles: %w", err)
	}
	return reopened, nil
}

// RequestErasureWhileClosed starts the 30 days before erasure for a person whose
// account staff closed. The account stays closed. A repeat keeps the date.
func (r *SessionRepository) RequestErasureWhileClosed(ctx context.Context, firebaseUID string) (userID string, eraseAfter time.Time, err error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return "", time.Time{}, fmt.Errorf("begin erasure request: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	account, err := lockAccountForSignIn(ctx, tx, firebaseUID)
	if err != nil {
		return "", time.Time{}, err
	}
	if account.gone {
		return "", time.Time{}, ErrAccountDeleted
	}
	if account.closedByStaffAt == nil {
		return "", time.Time{}, ErrNotClosedByStaff
	}
	if account.eraseAfter != nil {
		return account.userID, *account.eraseAfter, nil
	}
	if err := tx.QueryRow(ctx, requestErasureWhileClosedQuery, account.userID).Scan(&eraseAfter); err != nil {
		return "", time.Time{}, fmt.Errorf("request erasure: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return "", time.Time{}, fmt.Errorf("commit erasure request: %w", err)
	}
	return account.userID, eraseAfter, nil
}

// staffClosureAnswer adds what staff wrote to the refusal of a sign-in.
func staffClosureAnswer(ctx context.Context, db rowQuerier, account closedAccount) error {
	closed := &ClosedByStaffError{ClosedAt: *account.closedByStaffAt, EraseAfter: account.eraseAfter}
	err := db.QueryRow(ctx, openStaffClosureQuery, account.userID).Scan(&closed.Language, &closed.Reason, &closed.Explanation)
	if err != nil {
		return fmt.Errorf("read staff closure: %w", err)
	}
	return closed
}

func (r *SessionRepository) emailFingerprint(email string) []byte {
	mac := hmac.New(sha256.New, r.closedEmailKey)
	_, _ = mac.Write([]byte(strings.ToLower(strings.TrimSpace(email))))
	return mac.Sum(nil)
}

// refuseClosedEmail refuses to register an email whose account staff closed
// before it was erased.
func (r *SessionRepository) refuseClosedEmail(ctx context.Context, db rowQuerier, email string) error {
	if len(r.closedEmailKey) == 0 || strings.TrimSpace(email) == "" {
		return nil
	}
	var closed bool
	if err := db.QueryRow(ctx, emailClosedByStaffQuery, r.emailFingerprint(email)).Scan(&closed); err != nil {
		return fmt.Errorf("check closed email: %w", err)
	}
	if closed {
		return &ClosedByStaffError{}
	}
	return nil
}

// keepClosedEmail stores the fingerprint before erasure removes the email of
// an account closed by staff.
func (r *SessionRepository) keepClosedEmail(ctx context.Context, tx pgx.Tx, userID string) error {
	if len(r.closedEmailKey) == 0 {
		return nil
	}
	var email string
	err := tx.QueryRow(ctx, staffClosedEmailQuery, userID).Scan(&email)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("read closed email: %w", err)
	}
	if _, err := tx.Exec(ctx, keepClosedEmailQuery, r.emailFingerprint(email)); err != nil {
		return fmt.Errorf("keep closed email fingerprint: %w", err)
	}
	return nil
}

// DeleteExpiredClosedEmails removes fingerprints older than a year.
func (r *SessionRepository) DeleteExpiredClosedEmails(ctx context.Context) error {
	if _, err := r.pool.Exec(ctx, deleteExpiredClosedEmailsQuery); err != nil {
		return fmt.Errorf("delete expired closed emails: %w", err)
	}
	return nil
}
