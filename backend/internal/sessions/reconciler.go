package sessions

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"sync"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/backlog"
)

const (
	// RecoveryCandidateLimit is the page size of a sweep. For ended sessions it
	// is also the most one sweep tries while the provider or attendance fails.
	RecoveryCandidateLimit = 25
	// RecoveryProviderTimeout bounds one provider operation in the worker.
	RecoveryProviderTimeout = 3 * time.Second
	// roomReopenWindow is how long after its session ended a room may come back:
	// a credential issued just before the ending still opens it. The margin
	// covers clock differences with the provider.
	roomReopenWindow = MediaCredentialLifetime + 5*time.Minute
	// maxRecoveryPages bounds one keyset walk so a persistently failing page
	// cannot spin the worker forever.
	maxRecoveryPages = 100
)

// RecoveryStore is the small persistence port used by the bounded recovery
// worker. TrySessionLock must hold the transaction-scoped advisory lock until
// fn returns, so a provider operation cannot race a foreground lifecycle
// operation for the same session.
type RecoveryStore interface {
	ListRecoveryCandidates(context.Context, SessionStatus, int) ([]Session, error)
	ListEndedSessions(ctx context.Context, since *time.Time) ([]EndedSession, error)
	GetSession(context.Context, string) (Session, error)
	TrySessionLock(context.Context, string, func(context.Context) error) (bool, error)
}

// EndedSession is an ended session the recovery sweep must look at.
type EndedSession struct {
	ID string
	// EndedLately reports whether it ended in the period asked for.
	EndedLately       bool
	AttendancePending bool
}

// recoveryCandidatePager is an optional RecoveryStore extension. Keyset
// pagination lets a sweep advance past candidates that never reach their
// completion condition instead of re-reading the same first page.
type recoveryCandidatePager interface {
	ListRecoveryCandidatesAfterID(ctx context.Context, status SessionStatus, afterID string, limit int) ([]Session, error)
}

type attendanceRecovery interface {
	Finalize(context.Context, string) error
}

// activeSessionSettler repairs presence and applies the automatic endings of one
// active session.
type activeSessionSettler interface {
	SettleActiveSession(context.Context, Session) error
}

// Reconciler repairs the provider side of the session lifecycle without
// adding another source of durable state. Repeated sweeps are safe because
// provider operations are idempotent and PostgreSQL remains authoritative.
type Reconciler struct {
	store      RecoveryStore
	gateway    SessionMediaGateway
	roomKey    []byte
	clock      func() time.Time
	attendance attendanceRecovery
	settler    activeSessionSettler
	phases     map[SessionStatus]*recoveryPhase
	// endedSince limits the next listing of ended sessions; without it, as after
	// each start, all of them are listed.
	endedSince *time.Time
	// openRooms and openAttendance hold the ended sessions still to finish.
	openRooms      backlog.Set
	openAttendance backlog.Set
}

// recoveryPhase is the progress of one lifecycle state's sweep. Each state has
// its own, so slow cleanup never holds back active sessions.
type recoveryPhase struct {
	mu     sync.Mutex
	cursor string
}

// SetAttendanceFinalizer enables recovery of ended sessions whose attendance was not finalized.
func (r *Reconciler) SetAttendanceFinalizer(finalizer attendanceRecovery) {
	r.attendance = finalizer
}

// SetActiveSessionSettler enables presence repair and automatic endings.
func (r *Reconciler) SetActiveSessionSettler(settler activeSessionSettler) {
	r.settler = settler
}

// NewReconciler constructs a bounded session reconciler. The key is backend
// configuration and must never be exposed to clients or logs.
func NewReconciler(store RecoveryStore, gateway SessionMediaGateway, roomKey []byte) (*Reconciler, error) {
	if store == nil || gateway == nil {
		return nil, errors.New("reconciler requires a store and media gateway")
	}
	if len(roomKey) == 0 {
		return nil, errors.New("reconciler room key is required")
	}
	return &Reconciler{store: store, gateway: gateway, roomKey: append([]byte(nil), roomKey...), clock: time.Now, phases: map[SessionStatus]*recoveryPhase{
		SessionStatusScheduled: {}, SessionStatusActive: {}, SessionStatusEnded: {},
	}}, nil
}

// StableMediaRoomRef derives the stable opaque provider room reference for a
// session. It intentionally does not contain the session identifier.
func StableMediaRoomRef(sessionID string, roomKey []byte) (MediaRoomRef, error) {
	if sessionID == "" {
		return "", errors.New("session ID is required")
	}
	if len(roomKey) == 0 {
		return "", errors.New("room key is required")
	}
	mac := hmac.New(sha256.New, roomKey)
	_, _ = mac.Write([]byte("halaqaty/f005/media-room/" + sessionID))
	return MediaRoomRef("hlq-" + base64.RawURLEncoding.EncodeToString(mac.Sum(nil))), nil
}

// Sweep performs one startup/periodic reconciliation pass. Phase and candidate
// failures are aggregated and returned while every remaining phase and
// candidate is still processed.
func (r *Reconciler) Sweep(ctx context.Context) error {
	return r.sweep(ctx, SessionStatusScheduled, SessionStatusActive, SessionStatusEnded)
}

func (r *Reconciler) sweep(ctx context.Context, statuses ...SessionStatus) error {
	var errs []error
	for _, status := range statuses {
		if err := r.sweepStatus(ctx, status); err != nil {
			errs = append(errs, err)
		}
	}
	return errors.Join(errs...)
}

// sweepStatus reconciles one lifecycle state. When the store supports keyset
// pagination it resumes after the last completed page across bounded sweeps,
// then wraps after exhaustion so all candidates are revisited.
func (r *Reconciler) sweepStatus(ctx context.Context, status SessionStatus) error {
	phase := r.phases[status]
	phase.mu.Lock()
	defer phase.mu.Unlock()
	if status == SessionStatusEnded {
		return r.sweepEnded(ctx)
	}
	pager, paginated := r.store.(recoveryCandidatePager)
	var errs []error
	afterID := phase.cursor
	for page := 0; page < maxRecoveryPages; page++ {
		if err := ctx.Err(); err != nil {
			return errors.Join(append(errs, err)...)
		}
		var candidates []Session
		var err error
		if paginated {
			candidates, err = pager.ListRecoveryCandidatesAfterID(ctx, status, afterID, RecoveryCandidateLimit)
		} else {
			candidates, err = r.store.ListRecoveryCandidates(ctx, status, RecoveryCandidateLimit)
		}
		if err != nil {
			errs = append(errs, fmt.Errorf("list %s recovery candidates: %w", status, err))
			break
		}
		for _, sess := range candidates {
			if err := ctx.Err(); err != nil {
				return errors.Join(append(errs, err)...)
			}
			if err := r.reconcileCandidate(ctx, sess); err != nil {
				errs = append(errs, fmt.Errorf("reconcile session %s: %w", sess.ID, err))
			}
		}
		if !paginated || len(candidates) < RecoveryCandidateLimit {
			phase.cursor = ""
			break
		}
		afterID = candidates[len(candidates)-1].ID
		phase.cursor = afterID
	}
	return errors.Join(errs...)
}

// sweepEnded looks at every ended session once after a start, and then only at
// those that ended since the last listing, whose attendance is not final, or
// that it has not finished yet.
func (r *Reconciler) sweepEnded(ctx context.Context) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	// The next listing overlaps this one, for endings still being committed and
	// for clock differences with the database. After a failed listing the same
	// period is listed again.
	since := r.clock().Add(-roomReopenWindow)
	ended, listErr := r.store.ListEndedSessions(ctx, r.endedSince)
	if listErr == nil {
		r.endedSince = &since
	} else {
		listErr = fmt.Errorf("list ended sessions: %w", listErr)
	}
	for _, sess := range ended {
		if sess.EndedLately {
			r.openRooms.Add(sess.ID)
		}
		if sess.AttendancePending && r.attendance != nil {
			r.openAttendance.Add(sess.ID)
		}
	}
	// Two lists, so failing attendance never leaves a room open.
	return errors.Join(listErr,
		r.openRooms.Work(ctx, RecoveryCandidateLimit, r.settleEndedRoom),
		r.openAttendance.Work(ctx, RecoveryCandidateLimit, r.finalizeAttendance))
}

// settleEndedRoom closes the room of one ended session. A busy session is left
// for the next sweep.
func (r *Reconciler) settleEndedRoom(ctx context.Context, sessionID string) (bool, error) {
	settled := false
	_, err := r.store.TrySessionLock(ctx, sessionID, func(lockCtx context.Context) error {
		ended, err := r.store.GetSession(lockCtx, sessionID)
		if err != nil {
			return fmt.Errorf("read ended session: %w", err)
		}
		attemptCtx, cancel := context.WithTimeout(lockCtx, RecoveryProviderTimeout)
		defer cancel()
		settled, err = r.closeEndedRoom(attemptCtx, ended)
		return err
	})
	if err != nil {
		return false, fmt.Errorf("close room of ended session %s: %w", sessionID, err)
	}
	return settled, nil
}

func (r *Reconciler) finalizeAttendance(ctx context.Context, sessionID string) (bool, error) {
	locked, err := r.store.TrySessionLock(ctx, sessionID, func(lockCtx context.Context) error {
		attemptCtx, cancel := context.WithTimeout(lockCtx, RecoveryProviderTimeout)
		defer cancel()
		return r.attendance.Finalize(attemptCtx, sessionID)
	})
	if err != nil {
		return false, fmt.Errorf("finalize attendance of session %s: %w", sessionID, err)
	}
	return locked, nil
}

// Run performs the startup sweep and then repeats it every 30 seconds until
// ctx is cancelled. The caller owns the goroutine and shutdown lifecycle. A
// failing sweep is logged and retried rather than disabling the worker, so
// persistent cleanup failures stay visible without stopping recovery. Active
// sessions have their own loop: automatic endings must not wait for cleanup.
func (r *Reconciler) Run(ctx context.Context) error {
	var cleanup sync.WaitGroup
	cleanup.Add(1)
	go func() {
		defer cleanup.Done()
		_ = r.repeat(ctx, SessionStatusScheduled, SessionStatusEnded)
	}()
	err := r.repeat(ctx, SessionStatusActive)
	cleanup.Wait()
	return err
}

func (r *Reconciler) repeat(ctx context.Context, statuses ...SessionStatus) error {
	if err := r.sweep(ctx, statuses...); err != nil {
		slog.ErrorContext(ctx, "session reconciliation sweep failed", "error", err)
	}
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-ticker.C:
			if err := r.sweep(ctx, statuses...); err != nil {
				slog.ErrorContext(ctx, "session reconciliation sweep failed", "error", err)
			}
		}
	}
}

func (r *Reconciler) reconcileCandidate(ctx context.Context, sess Session) error {
	var settleErr error
	if r.settler != nil && sess.Status == SessionStatusActive {
		// Takes the session lock itself. The re-read below then sees an ending
		// it applied and closes the room instead of ensuring it again.
		settleErr = r.settler.SettleActiveSession(ctx, sess)
	}
	_, err := r.store.TrySessionLock(ctx, sess.ID, func(lockCtx context.Context) error {
		// Candidate pages are snapshots. Re-read after acquiring the advisory
		// lock so a foreground lifecycle operation that committed after the
		// page was built cannot be acted on using stale state.
		current, err := r.store.GetSession(lockCtx, sess.ID)
		if err != nil {
			return fmt.Errorf("reread recovery candidate: %w", err)
		}
		attemptCtx, cancel := context.WithTimeout(lockCtx, RecoveryProviderTimeout)
		defer cancel()
		roomRef, err := StableMediaRoomRef(current.ID, r.roomKey)
		if err != nil {
			return err
		}
		switch current.Status {
		case SessionStatusScheduled:
			// A scheduled row has no authoritative provider room. Closing the
			// deterministic candidate removes a room left by a create crash.
			return r.gateway.CloseRoom(attemptCtx, roomRef)
		case SessionStatusActive:
			if current.MediaRoomRef == "" {
				return errors.New("active session has no persisted media room reference")
			}
			return r.gateway.EnsureRoom(attemptCtx, current.MediaRoomRef, current.MediaMode)
		case SessionStatusEnded:
			_, err := r.closeEndedRoom(attemptCtx, current)
			return err
		default:
			return nil
		}
	})
	return errors.Join(settleErr, err)
}

// closeEndedRoom closes the room of an ended session. It reports the session
// settled when nobody could reopen the room any more before this closing.
func (r *Reconciler) closeEndedRoom(ctx context.Context, ended Session) (settled bool, err error) {
	if ended.MediaRoomRef == "" {
		return true, nil
	}
	reopenable := ended.ActualEnd != nil && r.clock().Sub(*ended.ActualEnd) <= roomReopenWindow
	if err := r.gateway.CloseRoom(ctx, ended.MediaRoomRef); err != nil {
		return false, err
	}
	return !reopenable, nil
}
