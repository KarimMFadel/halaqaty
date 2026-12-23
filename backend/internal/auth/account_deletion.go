package auth

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"sync"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
	"github.com/google/uuid"
)

const recentAuthenticationWindow = 5 * time.Minute

// ErrRecentReauthentication rejects missing, future, or stale Firebase auth_time.
var ErrRecentReauthentication = errors.New("recent Firebase reauthentication required")

// PendingFirebaseDeletion identifies a committed tombstone awaiting identity removal.
type PendingFirebaseDeletion struct {
	UserID      string
	FirebaseUID string
}

// AccountDeletionStore persists closure and erasure.
type AccountDeletionStore interface {
	CloseAccount(context.Context, string, AccountClosure) (*time.Time, error)
	AccountClosureStatus(context.Context, string) (AccountClosureStatus, error)
	ListDueErasures(ctx context.Context, afterID *string, limit int) ([]string, error)
	EraseAccount(ctx context.Context, userID string) (bool, error)
	MarkFirebaseIdentityRemoved(context.Context, string, string) error
	ClearDeletedAccountFirebaseUID(context.Context, string, string) error
	ListPendingFirebaseDeletions(context.Context, *string, int) ([]PendingFirebaseDeletion, error)
	OverdueErasures(ctx context.Context, withFiles []string) (count int, oldest time.Duration, err error)
}

// FirebaseIdentityAdmin removes a Firebase Authentication identity.
type FirebaseIdentityAdmin interface {
	DeleteUser(context.Context, string) error
}

// OwnedCircleTransfers reads the last ownership request an owner sent for each
// circle they still own, by circle ID.
type OwnedCircleTransfers interface {
	OwnedCircleTransfers(ctx context.Context, ownerID string) (map[uuid.UUID]OwnershipTransfer, error)
}

// AccountDeletionService closes accounts and erases them after their date.
type AccountDeletionService struct {
	store     AccountDeletionStore
	admin     FirebaseIdentityAdmin
	uploads   ErasedUploads
	nowFn     func() time.Time
	logger    *slog.Logger
	audit     AuditLogger
	metrics   *metrics.ErasureMetrics
	transfers OwnedCircleTransfers

	projectLookup   FirebaseAccountLookup
	knownAccountUID string

	exportSource      ErasedListSource
	exportDestination ErasedListDestination

	// reconcileMu guards the cursors, one for each erasure step, the project
	// confirmation and the checksum of the last list written.
	reconcileMu                                 sync.Mutex
	accountCursor, uploadCursor, identityCursor *string
	projectConfirmed                            bool
	exported                                    bool
	exportedSum                                 [32]byte
}

// NewAccountDeletionService creates the account closure and erasure flow.
func NewAccountDeletionService(store AccountDeletionStore, admin FirebaseIdentityAdmin) *AccountDeletionService {
	return &AccountDeletionService{store: store, admin: admin, audit: noopAuditLogger{}, nowFn: time.Now}
}

// SetAuditLogger records each committed closure and erasure.
func (s *AccountDeletionService) SetAuditLogger(audit AuditLogger) { s.audit = audit }

// SetOwnedCircleTransfers adds ownership requests to the closure status.
func (s *AccountDeletionService) SetOwnedCircleTransfers(transfers OwnedCircleTransfers) {
	s.transfers = transfers
}

// SetLogger records sanitized erasure failures.
func (s *AccountDeletionService) SetLogger(logger *slog.Logger) { s.logger = logger }

// Close ends access to an account and returns the erasure date, which is nil for
// a deactivation. It erases nothing and leaves the Firebase identity in place,
// because the person may return.
func (s *AccountDeletionService) Close(ctx context.Context, userID string, authTime time.Time, closure AccountClosure) (*time.Time, error) {
	if s == nil || s.store == nil {
		return nil, errors.New("account deletion service is not configured")
	}
	if !s.recentlyAuthenticated(authTime) {
		return nil, ErrRecentReauthentication
	}
	eraseAfter, err := s.store.CloseAccount(ctx, userID, closure)
	if err != nil {
		return nil, fmt.Errorf("close account: %w", err)
	}
	for _, circleID := range closure.ArchiveCircleIDs {
		s.audit.Log(ctx, logging.CircleArchiveEvent(userID, circleID.String()))
	}
	s.audit.Log(ctx, logging.AccountClosureEvent(userID, closure.Kind == ClosureDeletion))
	return eraseAfter, nil
}

// Status reports what the person must settle or answer before closing.
func (s *AccountDeletionService) Status(ctx context.Context, userID string) (AccountClosureStatus, error) {
	if s == nil || s.store == nil {
		return AccountClosureStatus{}, errors.New("account deletion service is not configured")
	}
	status, err := s.store.AccountClosureStatus(ctx, userID)
	if err != nil || s.transfers == nil || len(status.OwnedCircles) == 0 {
		return status, err
	}
	transfers, err := s.transfers.OwnedCircleTransfers(ctx, userID)
	if err != nil {
		return AccountClosureStatus{}, fmt.Errorf("read ownership requests: %w", err)
	}
	for i := range status.OwnedCircles {
		if transfer, ok := transfers[status.OwnedCircles[i].ID]; ok {
			status.OwnedCircles[i].Transfer = &transfer
		}
	}
	return status, nil
}

func (s *AccountDeletionService) recentlyAuthenticated(authTime time.Time) bool {
	now := s.nowFn().UTC()
	return !authTime.IsZero() && !authTime.After(now) && now.Sub(authTime) <= recentAuthenticationWindow
}
