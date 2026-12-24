package auth

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/pgtx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ErrNameAnswerRequired rejects a deletion that leaves the name question open.
var ErrNameAnswerRequired = errors.New("the question about keeping the name needs an answer")

// ErrCirclesUnsettled rejects an archive list that differs from the owned active circles.
var ErrCirclesUnsettled = errors.New("circles to archive differ from the owned active circles")

// ErrOwnedCircleActiveSession rejects closing while an owned circle has an active
// session, whoever leads it.
var ErrOwnedCircleActiveSession = errors.New("an owned circle has an active session")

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

// OwnershipTransfer is a request from a circle's owner to one teacher or
// supervisor. The rbac package owns its rules.
type OwnershipTransfer struct {
	ID              string `json:"id"`
	CircleID        string `json:"circle_id"`
	CircleName      string `json:"circle_name"`
	FromUserID      string `json:"from_user_id"`
	FromDisplayName string `json:"from_display_name"`
	ToUserID        string `json:"to_user_id"`
	ToDisplayName   string `json:"to_display_name"`
	// State is pending, accepted, refused, cancelled, expired, or unavailable:
	// an unexpired request that can no longer be accepted.
	State     string    `json:"state"`
	CreatedAt time.Time `json:"created_at"`
	ExpiresAt time.Time `json:"expires_at"`
}

// OwnedCircle is an active circle its owner must settle before closing.
type OwnedCircle struct {
	ID               uuid.UUID `json:"circle_id"`
	Name             string    `json:"name"`
	HasActiveSession bool      `json:"has_active_session"`
	// Transfer is the owner's last request for this circle, if any.
	Transfer *OwnershipTransfer `json:"transfer,omitempty" db:"-"`
}

// AccountClosureStatus tells a person what stands between them and closing.
type AccountClosureStatus struct {
	Available     bool          `json:"available"`
	InLiveSession bool          `json:"in_live_session"`
	AskKeepName   bool          `json:"ask_keep_name"`
	OwnedCircles  []OwnedCircle `json:"owned_circles"`
}

// ArchiveNoticeProjector writes one mandatory archive notice for a member, inside
// the closing transaction.
type ArchiveNoticeProjector func(ctx context.Context, tx pgx.Tx, memberID, circleID uuid.UUID, now time.Time) error

// EnableStaffClosure lets circle owners, teachers, and supervisors close their
// accounts. Until it is called they are refused with ErrAccountIneligible. The
// server must not call it before T140: a recorded security review and Karim's
// approval (FR-044).
func (r *SessionRepository) EnableStaffClosure(notice ArchiveNoticeProjector) {
	r.archiveNotice = notice
}

// SetNotificationTransactionWrapper enables post-commit notification signals.
func (r *SessionRepository) SetNotificationTransactionWrapper(wrap func(pgx.Tx) pgx.Tx) {
	r.wrapNotificationTx = wrap
}

const closureAttempts = 3

// ErrOwnedCirclesChanged means the person's circles changed before they were
// locked. The closure starts its transaction again.
var ErrOwnedCirclesChanged = errors.New("owned circles changed while closing the account")

// CloseAccount archives the listed circles, tells their members, and ends access,
// all in one transaction. It returns the erasure date, which is nil for a
// deactivation. It retries once after a deadlock.
func (r *SessionRepository) CloseAccount(ctx context.Context, userID string, closure AccountClosure) (*time.Time, error) {
	for range closureAttempts {
		eraseAfter, err := pgtx.RetryDeadlock(func() (*time.Time, error) { return r.closeAccountOnce(ctx, userID, closure) })
		if !errors.Is(err, ErrOwnedCirclesChanged) {
			return eraseAfter, err
		}
	}
	return nil, ErrCirclesUnsettled
}

// closeAccountOnce follows the lock order of the F-001 plan: archive locks in
// circle order, the sign-in identity, the person, the circles, and only then the
// strong lock on the person.
func (r *SessionRepository) closeAccountOnce(ctx context.Context, userID string, closure AccountClosure) (*time.Time, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return nil, fmt.Errorf("begin account closure: %w", err)
	}
	if r.wrapNotificationTx != nil {
		tx = r.wrapNotificationTx(tx)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	firebaseUID, err := openAccountIdentity(ctx, tx, getFirebaseUIDForActiveAccountQuery, userID)
	if err != nil {
		return nil, err
	}
	if err := r.refuseStaffUntilEnabled(ctx, tx, userID); err != nil {
		return nil, err
	}
	circles, err := lockCirclesToArchive(ctx, tx, userID, closure.ArchiveCircleIDs)
	if err != nil {
		return nil, err
	}
	if err := lockAccountForClosure(ctx, tx, userID, firebaseUID); err != nil {
		return nil, err
	}
	// A student may have become staff before the lock.
	if err := r.refuseStaffUntilEnabled(ctx, tx, userID); err != nil {
		return nil, err
	}
	if err := r.archiveOwnedCircles(ctx, tx, userID, circles); err != nil {
		return nil, err
	}
	// This waits for an admission to somebody else's session, and the presence
	// check after it sees that admission.
	if _, err := openAccountIdentity(ctx, tx, lockActiveAccountQuery, userID); err != nil {
		return nil, err
	}
	keepName, err := checkAccountMayClose(ctx, tx, userID, closure)
	if err != nil {
		return nil, err
	}
	// Requests to this person belong to circles that are not locked here, so this
	// waits until the closure needs no other lock. Every answer needs this person.
	if _, err := tx.Exec(ctx, cancelOwnershipTransfersQuery, userID); err != nil {
		return nil, fmt.Errorf("cancel ownership requests: %w", err)
	}
	if _, err := tx.Exec(ctx, cancelJoinRequestsQuery, userID); err != nil {
		return nil, fmt.Errorf("cancel join requests: %w", err)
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

// openAccountIdentity runs one of the queries that read the sign-in identity of
// an open account.
func openAccountIdentity(ctx context.Context, tx pgx.Tx, query, userID string) (string, error) {
	var firebaseUID string
	err := tx.QueryRow(ctx, query, userID).Scan(&firebaseUID)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrAccountDeleted
	}
	if err != nil {
		return "", fmt.Errorf("read account to close: %w", err)
	}
	return firebaseUID, nil
}

func (r *SessionRepository) refuseStaffUntilEnabled(ctx context.Context, tx pgx.Tx, userID string) error {
	if r.archiveNotice != nil {
		return nil
	}
	staff, err := accountFlag(ctx, tx, hasActiveManagerCircleQuery, userID)
	if err != nil {
		return err
	}
	if staff {
		return ErrAccountIneligible
	}
	return nil
}

// lockCirclesToArchive takes the archive locks before any row lock, as queue and
// grade changes do. The requested list must name exactly the owned circles.
func lockCirclesToArchive(ctx context.Context, tx pgx.Tx, userID string, requested []uuid.UUID) ([]uuid.UUID, error) {
	owned, err := circleIDs(ctx, tx, ownedActiveCircleIDsQuery, userID)
	if err != nil {
		return nil, err
	}
	requested = slices.SortedFunc(slices.Values(requested), func(a, b uuid.UUID) int { return bytes.Compare(a[:], b[:]) })
	if !slices.Equal(requested, owned) {
		return nil, ErrCirclesUnsettled
	}
	for _, circleID := range owned {
		if _, err := tx.Exec(ctx, lockCircleArchiveQuery, circleID); err != nil {
			return nil, fmt.Errorf("lock circle archive: %w", err)
		}
	}
	return owned, nil
}

func circleIDs(ctx context.Context, tx pgx.Tx, query, userID string) ([]uuid.UUID, error) {
	rows, err := tx.Query(ctx, query, userID)
	if err != nil {
		return nil, fmt.Errorf("list owned circles: %w", err)
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, fmt.Errorf("read owned circles: %w", err)
	}
	return ids, nil
}

// lockAccountForClosure takes the identity lock before the user row, the order
// registration uses.
func lockAccountForClosure(ctx context.Context, tx pgx.Tx, userID, firebaseUID string) error {
	if _, err := tx.Exec(ctx, lockFirebaseUIDQuery, firebaseUID); err != nil {
		return fmt.Errorf("lock sign-in identity: %w", err)
	}
	lockedUID, err := openAccountIdentity(ctx, tx, lockAccountForClosureQuery, userID)
	if err != nil {
		return err
	}
	if lockedUID != firebaseUID {
		return errors.New("sign-in identity changed while locking")
	}
	return nil
}

// archiveOwnedCircles settles every circle the person still owns. The archive
// locks for them are already held.
func (r *SessionRepository) archiveOwnedCircles(ctx context.Context, tx pgx.Tx, userID string, expected []uuid.UUID) error {
	circles, err := circleIDs(ctx, tx, lockOwnedActiveCirclesQuery, userID)
	if err != nil {
		return err
	}
	if !slices.Equal(circles, expected) {
		return ErrOwnedCirclesChanged
	}
	if len(circles) == 0 {
		return nil
	}
	var active bool
	if err := tx.QueryRow(ctx, hasActiveSessionInCirclesQuery, circles).Scan(&active); err != nil {
		return fmt.Errorf("check sessions of owned circles: %w", err)
	}
	if active {
		return ErrOwnedCircleActiveSession
	}
	if err := r.notifyCircleMembers(ctx, tx, userID, circles); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, archiveCirclesQuery, circles); err != nil {
		return fmt.Errorf("archive owned circles: %w", err)
	}
	if _, err := tx.Exec(ctx, cancelArchivedCirclesJoinRequestsQuery, circles); err != nil {
		return fmt.Errorf("cancel join requests of archived circles: %w", err)
	}
	return nil
}

func (r *SessionRepository) notifyCircleMembers(ctx context.Context, tx pgx.Tx, ownerID string, circles []uuid.UUID) error {
	rows, err := tx.Query(ctx, circleArchiveNoticeRecipientsQuery, circles, ownerID)
	if err != nil {
		return fmt.Errorf("list members to notify: %w", err)
	}
	type membership struct{ CircleID, UserID uuid.UUID }
	members, err := pgx.CollectRows(rows, pgx.RowToStructByPos[membership])
	if err != nil {
		return fmt.Errorf("read members to notify: %w", err)
	}
	now := time.Now().UTC()
	for _, member := range members {
		if err := r.archiveNotice(ctx, tx, member.UserID, member.CircleID, now); err != nil {
			return fmt.Errorf("create archive notice: %w", err)
		}
	}
	return nil
}

// checkAccountMayClose returns the answer to store for the name question.
func checkAccountMayClose(ctx context.Context, tx pgx.Tx, userID string, closure AccountClosure) (bool, error) {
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
	return AccountClosureStatus{Available: !staff || r.archiveNotice != nil, InLiveSession: present, AskKeepName: ask, OwnedCircles: circles}, nil
}
