package chat

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"sync"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/backlog"
	"github.com/google/uuid"
)

const (
	// MediaReconciliationInterval is how often recent and unfinished messages
	// are checked.
	MediaReconciliationInterval = 30 * time.Second
	// MediaFullPassInterval is the time between the starts of two passes over
	// all media messages. The first starts with the worker.
	MediaFullPassInterval = 24 * time.Hour
	// MediaReconciliationBatch is the page size, and the most one run tries
	// while the object store fails.
	MediaReconciliationBatch = 25

	// recentMediaWindow is how long after it was sent or deleted a message is
	// checked in every run. It outlasts any request that can leave the file and
	// the message in different states.
	recentMediaWindow = time.Hour
)

// mediaReconciliationSource is what the worker reads from the chat repository.
type mediaReconciliationSource interface {
	ListRecentMediaMessageIDs(ctx context.Context, since time.Time) ([]string, error)
	FindMediaReconciliationMessageIDs(ctx context.Context, after *uuid.UUID, limit int) ([]uuid.UUID, error)
	FindMediaReconciliationTarget(ctx context.Context, messageID uuid.UUID) (MediaReconciliationTarget, error)
}

// MediaReconciliationTarget is the stored file of one message and whether the
// message is deleted.
type MediaReconciliationTarget struct {
	ObjectKey string
	Deleted   bool
}

// MediaReconciler repairs the object-store/database boundary after a crash.
type MediaReconciler struct {
	repo  mediaReconciliationSource
	store *MediaStore

	recentMu    sync.Mutex
	recentSince time.Time
	passMu      sync.Mutex
	after       *uuid.UUID
	// unfinished holds the messages whose last check failed.
	unfinished backlog.Set
}

// NewMediaReconciler constructs a media reconciliation worker.
func NewMediaReconciler(repo *Repository, store *MediaStore) *MediaReconciler {
	return &MediaReconciler{repo: repo, store: store}
}

// Reconcile applies the required state direction for one attached upload:
// deleted messages get a marker; active messages remove only the newest
// internal marker, leaving all retained object bytes untouched. A purged file
// is left alone: it has no version left to hide, and a new marker would undo
// the purge.
func (r *MediaReconciler) Reconcile(ctx context.Context, messageID uuid.UUID) error {
	target, err := r.repo.FindMediaReconciliationTarget(ctx, messageID)
	if errors.Is(err, ErrMessageNotVisible) {
		return nil
	}
	if err != nil {
		return err
	}
	if target.Deleted {
		return r.store.ApplyDeleteMarker(ctx, target.ObjectKey)
	}
	return r.store.RemoveLatestDeleteMarker(ctx, target.ObjectKey)
}

// SweepRecent checks the messages sent or deleted lately and those whose last
// check failed.
func (r *MediaReconciler) SweepRecent(ctx context.Context) error {
	r.recentMu.Lock()
	defer r.recentMu.Unlock()
	next := time.Now().Add(-recentMediaWindow)
	if r.recentSince.IsZero() {
		r.recentSince = next
	}
	ids, listErr := r.repo.ListRecentMediaMessageIDs(ctx, r.recentSince)
	if listErr == nil {
		// After a failed listing the same period is listed again.
		r.recentSince = next
	}
	r.unfinished.Add(ids...)
	return errors.Join(listErr, r.unfinished.Work(ctx, MediaReconciliationBatch, r.reconcileUnfinished))
}

func (r *MediaReconciler) reconcileUnfinished(ctx context.Context, id string) (bool, error) {
	messageID, err := uuid.Parse(id)
	if err == nil {
		err = r.Reconcile(ctx, messageID)
	}
	if err != nil {
		return false, fmt.Errorf("reconcile chat media message %s: %w", id, err)
	}
	return true, nil
}

// SweepAll continues the pass over all media messages in keyset pages of limit
// and reports whether it reached the end; the call after that starts a new
// pass. It stops after a page with a failure. SweepRecent tries the failed
// messages again, so the pass goes on after them.
func (r *MediaReconciler) SweepAll(ctx context.Context, limit int) (finished bool, err error) {
	if limit <= 0 {
		return false, errors.New("reconcile chat media: page size must be positive")
	}
	r.passMu.Lock()
	defer r.passMu.Unlock()
	for {
		ids, err := r.repo.FindMediaReconciliationMessageIDs(ctx, r.after, limit)
		if err != nil {
			return false, err
		}
		var failures []error
		for _, id := range ids {
			// A canceled page is not passed: r.after still points before it.
			if err := ctx.Err(); err != nil {
				return false, err
			}
			if err := r.Reconcile(ctx, id); err != nil {
				r.unfinished.Add(id.String())
				failures = append(failures, fmt.Errorf("reconcile chat media message %s: %w", id, err))
			}
		}
		if len(ids) < limit {
			r.after = nil
			return true, errors.Join(failures...)
		}
		r.after = &ids[len(ids)-1]
		if len(failures) > 0 {
			return false, errors.Join(failures...)
		}
	}
}

// Run checks recent messages at once and every MediaReconciliationInterval, and
// all messages at once and every MediaFullPassInterval, until ctx ends. The
// full pass has its own loop, so it never delays the recent messages. A failure
// is given to onError, which both loops may call at the same time.
func (r *MediaReconciler) Run(ctx context.Context, onError func(error)) {
	report := func(err error) {
		if err != nil && ctx.Err() == nil {
			onError(err)
		}
	}
	var fullPass sync.WaitGroup
	fullPass.Go(func() {
		for ctx.Err() == nil {
			nextPass := time.Now().Add(MediaFullPassInterval)
			for {
				finished, err := r.SweepAll(ctx, MediaReconciliationBatch)
				report(err)
				if finished {
					slog.InfoContext(ctx, "chat media full pass finished")
					break
				}
				if !waitFor(ctx, MediaReconciliationInterval) {
					return
				}
			}
			waitFor(ctx, time.Until(nextPass))
		}
	})
	defer fullPass.Wait()
	for {
		report(r.SweepRecent(ctx))
		if !waitFor(ctx, MediaReconciliationInterval) {
			return
		}
	}
}

// waitFor reports false when ctx ends first.
func waitFor(ctx context.Context, d time.Duration) bool {
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-timer.C:
		return true
	}
}
