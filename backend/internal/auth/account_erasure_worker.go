package auth

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"

	firebaseauth "firebase.google.com/go/v4/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
)

const (
	defaultDeletionBatchSize = 50
	firebaseDeletionTimeout  = 3 * time.Second
	// erasedFilesPerRun lets one person with thousands of files finish within a
	// day of hourly runs (SC-008).
	erasedFilesPerRun = 1000
	// A step stops at its limit and the next run goes on after the last item, so
	// a hanging service cannot hold up the other steps.
	erasureStepTimeout = 5 * time.Minute
	erasureItemTimeout = time.Minute
)

// ErasedUploads finds and deletes the stored files of erased accounts. The chat
// package owns them.
type ErasedUploads interface {
	ListErasedUploads(ctx context.Context, afterID *string, limit int) ([]string, error)
	PurgeUpload(ctx context.Context, uploadID string) error
	AccountsWithErasedUploads(ctx context.Context) ([]string, error)
}

// ErrFirebaseProjectUnconfirmed stops an erasure run until the known account is
// found in the configured Firebase project (SP-005).
var ErrFirebaseProjectUnconfirmed = errors.New("the Firebase project is not confirmed: erasure stopped")

// FirebaseAccountLookup reads one Firebase Authentication account.
type FirebaseAccountLookup interface {
	GetUser(ctx context.Context, uid string) (*firebaseauth.UserRecord, error)
}

// SetFirebaseProjectCheck names an account that must exist in the configured
// Firebase project. A wrong project answers "not found" for every identity, and
// the worker would then clear the UIDs of people whose identities stay. Until
// the account is found, every run stops before its steps.
func (s *AccountDeletionService) SetFirebaseProjectCheck(lookup FirebaseAccountLookup, knownUID string) {
	s.projectLookup, s.knownAccountUID = lookup, knownUID
}

// SetErasedUploads configures the files step. Without it every run fails.
func (s *AccountDeletionService) SetErasedUploads(uploads ErasedUploads) { s.uploads = uploads }

// SetErasureMetrics exposes overdue accounts and failures by step.
func (s *AccountDeletionService) SetErasureMetrics(m *metrics.ErasureMetrics) { s.metrics = m }

// ReconcilePending runs the three erasure steps for accounts past their erasure
// date: the database, then the files, then the Firebase identity. Last, even
// when the steps were stopped, it writes the erased and pending list off the
// server if it changed (SP-002, SP-003). It measures
// the overdue accounts before and after the steps, so a run that never ends
// shows as an old measurement (FR-050). Each step
// takes its own bounded page and goes on after a failure, so neither an account
// nor a service that keeps failing delays the rest. Whatever is left is retried
// by the next run. It returns the number of items that failed; limit bounds the
// accounts in a page.
func (s *AccountDeletionService) ReconcilePending(ctx context.Context, limit int) (int, error) {
	if s == nil || s.store == nil || s.admin == nil {
		return 0, errors.New("account deletion service is not configured")
	}
	if limit <= 0 {
		limit = defaultDeletionBatchSize
	}
	s.reconcileMu.Lock()
	defer s.reconcileMu.Unlock()
	measuredErr := s.measureOverdue(ctx)
	if err := s.confirmFirebaseProject(ctx); err != nil {
		return 0, errors.Join(measuredErr, err, s.exportErasedList(ctx))
	}

	accounts, databaseErr := runErasurePage(ctx, &s.accountCursor, limit, s.store.ListDueErasures, itself, s.eraseAccount)
	if databaseErr != nil {
		s.metrics.RecordFailure(metrics.ErasureStepDatabase)
		databaseErr = fmt.Errorf("list due erasures: %w", databaseErr)
	}
	files, filesErr := s.purgeFiles(ctx)
	if filesErr != nil {
		s.metrics.RecordFailure(metrics.ErasureStepFiles)
		filesErr = fmt.Errorf("list erased uploads: %w", filesErr)
	}
	identities, identityErr := runErasurePage(ctx, &s.identityCursor, limit, s.store.ListPendingFirebaseDeletions,
		func(d PendingFirebaseDeletion) string { return d.UserID }, s.removeFirebaseIdentity)
	if identityErr != nil {
		s.metrics.RecordFailure(metrics.ErasureStepIdentity)
		identityErr = fmt.Errorf("list pending Firebase deletions: %w", identityErr)
	}
	return accounts + files + identities, errors.Join(measuredErr, databaseErr, filesErr, identityErr, s.measureOverdue(ctx), s.exportErasedList(ctx))
}

func itself(id string) string { return id }

// runErasurePage processes the items after the cursor and moves the cursor past
// each one, failed or not. After the last item it starts again from the first.
//
// ponytail: the cursors are in memory and reset on restart; persist them if
// restarts repeatedly outpace the hourly runs.
func runErasurePage[T any](
	ctx context.Context, cursor **string, limit int,
	list func(context.Context, *string, int) ([]T, error), id func(T) string, process func(context.Context, T) error,
) (failed int, err error) {
	ctx, cancel := context.WithTimeout(ctx, erasureStepTimeout)
	defer cancel()
	items, err := list(ctx, *cursor, limit)
	if err == nil && len(items) == 0 && *cursor != nil {
		*cursor = nil
		items, err = list(ctx, nil, limit)
	}
	if err != nil {
		return 0, err
	}
	for _, item := range items {
		if ctx.Err() != nil {
			return failed, nil
		}
		itemCtx, cancelItem := context.WithTimeout(ctx, erasureItemTimeout)
		if process(itemCtx, item) != nil {
			failed++
		}
		cancelItem()
		last := id(item)
		*cursor = &last
	}
	if len(items) < limit {
		*cursor = nil
	}
	return failed, nil
}

func (s *AccountDeletionService) eraseAccount(ctx context.Context, userID string) error {
	erased, err := s.store.EraseAccount(ctx, userID)
	if err != nil {
		s.recordFailure(ctx, metrics.ErasureStepDatabase, userID, "database_erasure", "store")
		return err
	}
	if erased {
		s.audit.Log(ctx, logging.AccountEraseEvent(userID))
	}
	return nil
}

func (s *AccountDeletionService) purgeFiles(ctx context.Context) (int, error) {
	if s.uploads == nil {
		return 0, errors.New("the files step is not configured")
	}
	return runErasurePage(ctx, &s.uploadCursor, erasedFilesPerRun, s.uploads.ListErasedUploads, itself, func(ctx context.Context, uploadID string) error {
		err := s.uploads.PurgeUpload(ctx, uploadID)
		if err != nil {
			s.recordFailure(ctx, metrics.ErasureStepFiles, uploadID, "file_purge", "storage")
		}
		return err
	})
}

// removeFirebaseIdentity deletes the identity and records when. It clears the
// stored UID only when Firebase reports the identity as gone and the recorded
// removal is 10 minutes old, so a registration that had checked its token
// earlier has finished, even when two servers run close together.
func (s *AccountDeletionService) removeFirebaseIdentity(ctx context.Context, deletion PendingFirebaseDeletion) error {
	adminCtx, cancel := context.WithTimeout(ctx, firebaseDeletionTimeout)
	defer cancel()
	err := s.admin.DeleteUser(adminCtx, deletion.FirebaseUID)
	if err == nil {
		if err := s.store.MarkFirebaseIdentityRemoved(ctx, deletion.UserID, deletion.FirebaseUID); err != nil {
			s.recordFailure(ctx, metrics.ErasureStepIdentity, deletion.UserID, "firebase_identity_removal", "store")
			return fmt.Errorf("record Firebase identity removal: %w", err)
		}
		return nil
	}
	if !firebaseauth.IsUserNotFound(err) {
		s.recordFailure(ctx, metrics.ErasureStepIdentity, deletion.UserID, "firebase_identity_removal", "provider")
		return err
	}
	if err := s.store.ClearDeletedAccountFirebaseUID(ctx, deletion.UserID, deletion.FirebaseUID); err != nil {
		s.recordFailure(ctx, metrics.ErasureStepIdentity, deletion.UserID, "firebase_uid_clear", "store")
		return fmt.Errorf("clear deleted Firebase identity: %w", err)
	}
	return nil
}

// confirmFirebaseProject looks up the known account until it is found once. The
// log names only the cause, never the UID.
func (s *AccountDeletionService) confirmFirebaseProject(ctx context.Context) error {
	if s.projectConfirmed {
		return nil
	}
	failureClass := "not_configured"
	if s.projectLookup != nil && s.knownAccountUID != "" {
		lookupCtx, cancel := context.WithTimeout(ctx, firebaseDeletionTimeout)
		_, err := s.projectLookup.GetUser(lookupCtx, s.knownAccountUID)
		cancel()
		if err == nil {
			s.projectConfirmed = true
			return nil
		}
		failureClass = "provider"
		if firebaseauth.IsUserNotFound(err) {
			failureClass = "known_account_missing"
		}
	}
	s.metrics.RecordFailure(metrics.ErasureStepProjectCheck)
	s.log().ErrorContext(ctx, "account_erasure_firebase_project_unconfirmed", "failure_class", failureClass)
	return fmt.Errorf("%w (%s)", ErrFirebaseProjectUnconfirmed, failureClass)
}

// measureOverdue counts the accounts past their date that any step has left.
func (s *AccountDeletionService) measureOverdue(ctx context.Context) error {
	if s.uploads == nil {
		return nil
	}
	withFiles, err := s.uploads.AccountsWithErasedUploads(ctx)
	if err != nil {
		return fmt.Errorf("measure overdue erasures: %w", err)
	}
	count, oldest, err := s.store.OverdueErasures(ctx, withFiles)
	if err != nil {
		return fmt.Errorf("measure overdue erasures: %w", err)
	}
	s.metrics.SetOverdue(count, oldest)
	return nil
}

// recordFailure counts and logs one failed item. The log names the step and a
// random ID only: an error from a provider can hold an email or a UID.
func (s *AccountDeletionService) recordFailure(ctx context.Context, step metrics.ErasureStep, id, stage, failureClass string) {
	s.metrics.RecordFailure(step)
	s.log().WarnContext(ctx, "account_deletion_cleanup_failed", "operation_id", id, "stage", stage, "failure_class", failureClass)
}

func (s *AccountDeletionService) log() *slog.Logger {
	if s.logger == nil {
		return slog.Default()
	}
	return s.logger
}
