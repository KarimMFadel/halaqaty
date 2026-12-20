package auth

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"sync"
	"time"

	firebaseauth "firebase.google.com/go/v4/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

const (
	recentAuthenticationWindow = 5 * time.Minute
	firebaseDeletionTimeout    = 3 * time.Second
	defaultDeletionBatchSize   = 50
)

// ErrRecentReauthentication rejects missing, future, or stale Firebase auth_time.
var ErrRecentReauthentication = errors.New("recent Firebase reauthentication required")

// PendingFirebaseDeletion identifies a committed tombstone awaiting identity removal.
type PendingFirebaseDeletion struct {
	UserID      string
	FirebaseUID string
}

// AccountDeletionStore persists closure and pending identity cleanup.
type AccountDeletionStore interface {
	CloseAccount(context.Context, string, AccountClosure) (*time.Time, error)
	AccountClosureStatus(context.Context, string) (AccountClosureStatus, error)
	CloseManagerAccount(context.Context, string, []SupervisorHandoff) (string, error)
	ClearDeletedAccountFirebaseUID(context.Context, string, string) error
	ListPendingFirebaseDeletions(context.Context, *string, int) ([]PendingFirebaseDeletion, error)
}

// DeleteManager closes a manager through the unwired handoff path. The caller
// must supply a handoff array, which may be empty if there are no owned active circles.
func (s *AccountDeletionService) DeleteManager(ctx context.Context, userID string, authTime time.Time, handoffs []SupervisorHandoff) (AccountDeletionResult, error) {
	if s == nil || s.store == nil || s.admin == nil {
		return "", errors.New("account deletion service is not configured")
	}
	if !s.recentlyAuthenticated(authTime) {
		return "", ErrRecentReauthentication
	}
	if handoffs == nil {
		return "", ErrSupervisorHandoffRequired
	}
	firebaseUID, err := s.store.CloseManagerAccount(ctx, userID, handoffs)
	if err != nil {
		return "", fmt.Errorf("close manager account: %w", err)
	}
	if firebaseUID == "" || s.removeFirebaseIdentity(ctx, userID, firebaseUID) != nil {
		return AccountDeletionPending, nil
	}
	return AccountDeletionComplete, nil
}

// FirebaseIdentityAdmin removes a Firebase Authentication identity.
type FirebaseIdentityAdmin interface {
	DeleteUser(context.Context, string) error
}

// AccountDeletionResult describes whether Firebase identity removal finished.
type AccountDeletionResult string

const (
	// AccountDeletionComplete means both local closure and Firebase removal finished.
	AccountDeletionComplete AccountDeletionResult = "complete"
	// AccountDeletionPending means local closure committed and Firebase cleanup will retry.
	AccountDeletionPending AccountDeletionResult = "pending_identity_removal"
)

// AccountDeletionService closes accounts and removes the Firebase identity of erased ones.
type AccountDeletionService struct {
	store       AccountDeletionStore
	admin       FirebaseIdentityAdmin
	nowFn       func() time.Time
	logger      *slog.Logger
	audit       AuditLogger
	reconcileMu sync.Mutex
	// ponytail: in-memory cursor resets on restart; persist scheduling if restarts repeatedly outpace hourly sweeps.
	cursor *string
}

// NewAccountDeletionService creates the account closure and identity cleanup flow.
func NewAccountDeletionService(store AccountDeletionStore, admin FirebaseIdentityAdmin) *AccountDeletionService {
	return &AccountDeletionService{store: store, admin: admin, audit: noopAuditLogger{}, nowFn: time.Now}
}

// SetAuditLogger records each committed closure.
func (s *AccountDeletionService) SetAuditLogger(audit AuditLogger) { s.audit = audit }

// SetLogger records sanitized cleanup stages for request and worker retries.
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
	s.audit.Log(ctx, logging.AccountClosureEvent(userID, closure.Kind == ClosureDeletion))
	return eraseAfter, nil
}

// Status reports what the person must settle or answer before closing.
func (s *AccountDeletionService) Status(ctx context.Context, userID string) (AccountClosureStatus, error) {
	if s == nil || s.store == nil {
		return AccountClosureStatus{}, errors.New("account deletion service is not configured")
	}
	return s.store.AccountClosureStatus(ctx, userID)
}

func (s *AccountDeletionService) recentlyAuthenticated(authTime time.Time) bool {
	now := s.nowFn().UTC()
	return !authTime.IsZero() && !authTime.After(now) && now.Sub(authTime) <= recentAuthenticationWindow
}

// ReconcilePending retries a bounded batch of committed Firebase removals.
func (s *AccountDeletionService) ReconcilePending(ctx context.Context, limit int) (int, error) {
	if s == nil || s.store == nil || s.admin == nil {
		return 0, errors.New("account deletion service is not configured")
	}
	if limit <= 0 {
		limit = defaultDeletionBatchSize
	}
	s.reconcileMu.Lock()
	defer s.reconcileMu.Unlock()
	pending, err := s.store.ListPendingFirebaseDeletions(ctx, s.cursor, limit)
	if err != nil {
		return 0, fmt.Errorf("list pending Firebase deletions: %w", err)
	}
	if len(pending) == 0 && s.cursor != nil {
		s.cursor = nil
		pending, err = s.store.ListPendingFirebaseDeletions(ctx, nil, limit)
		if err != nil {
			return 0, fmt.Errorf("list pending Firebase deletions: %w", err)
		}
	}
	var stillPending int
	for _, deletion := range pending {
		if deletion.FirebaseUID == "" || s.removeFirebaseIdentity(ctx, deletion.UserID, deletion.FirebaseUID) != nil {
			stillPending++
		}
	}
	if len(pending) > 0 {
		lastID := pending[len(pending)-1].UserID
		s.cursor = &lastID
	}
	return stillPending, nil
}

// removeFirebaseIdentity deletes the identity, and clears the stored UID only
// when Firebase already reports it as gone. That is normally the next hourly
// run, after any registration that had checked its token earlier has finished.
func (s *AccountDeletionService) removeFirebaseIdentity(ctx context.Context, userID, firebaseUID string) error {
	adminCtx, cancel := context.WithTimeout(ctx, firebaseDeletionTimeout)
	defer cancel()
	err := s.admin.DeleteUser(adminCtx, firebaseUID)
	if err == nil {
		return nil
	}
	if !firebaseauth.IsUserNotFound(err) {
		s.logCleanupFailure(ctx, userID, "firebase_identity_removal", "provider")
		return err
	}
	if err := s.store.ClearDeletedAccountFirebaseUID(ctx, userID, firebaseUID); err != nil {
		s.logCleanupFailure(ctx, userID, "firebase_uid_clear", "store")
		return fmt.Errorf("clear deleted Firebase identity: %w", err)
	}
	return nil
}

func (s *AccountDeletionService) logCleanupFailure(ctx context.Context, userID, stage, failureClass string) {
	logger := s.logger
	if logger == nil {
		logger = slog.Default()
	}
	logger.WarnContext(ctx, "account_deletion_cleanup_failed", "operation_id", userID, "stage", stage, "failure_class", failureClass)
}
