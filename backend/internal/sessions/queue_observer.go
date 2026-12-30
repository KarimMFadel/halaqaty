package sessions

import (
	"context"
	"errors"
	"log/slog"
	"runtime/debug"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// defaultQueueObserverTimeout bounds one queue-observer callback dispatch.
// F-005 lifecycle transactions must never wait on F-003 side effects (plan
// D1); five seconds is generous for a fact notification and short enough that
// a stuck queue cannot stall session lifecycle callers.
const defaultQueueObserverTimeout = 5 * time.Second

// queueStartAttempts is how often opening the queue at a session start is
// tried within one bound: F-003 FR-001 needs the first prepared round to open
// when the session goes live, and nothing else opens it later.
const queueStartAttempts = 3

// queueStartRetryDelay is the pause before the second attempt; it grows with
// each attempt.
const queueStartRetryDelay = 200 * time.Millisecond

// QueueObserver is the narrow, optional hook through which the sessions
// domain reports committed lifecycle and presence facts to the F-003
// recitation queue (plan D1). Implementations receive only committed facts
// after the corresponding F-005 transaction has succeeded; they must never be
// on the critical path of that transaction (see BoundedQueueObserver).
//
// Parameter types are deliberately primitive strings: no queue-domain type
// leaks into the sessions package, and no session-media material ever flows
// through this boundary.
type QueueObserver interface {
	// OnSessionStarted reports that sessionID transitioned to active.
	OnSessionStarted(ctx context.Context, sessionID string) error
	// OnParticipantJoined reports that userID joined sessionID.
	OnParticipantJoined(ctx context.Context, sessionID, userID string) error
	// OnSessionEnded reports that sessionID transitioned to ended.
	OnSessionEnded(ctx context.Context, sessionID string) error
}

// BoundedQueueObserver wraps a QueueObserver so a slow, failing, or panicking
// queue callback can never block or roll back an F-005 lifecycle transaction:
// every dispatch runs under a per-call timeout, panics are recovered, and
// callback errors are logged with the session, never returned. The wrapped
// observer receives the facts; the caller gets no error surface to
// accidentally propagate. Opening the queue at a start is retried within the
// same bound (G-24).
//
// A callback that ignores its context is abandoned at the timeout, not
// killed; its goroutine ends whenever the callback returns. Committed F-005
// truth stays authoritative (plan D10/D11).
type BoundedQueueObserver struct {
	next    QueueObserver
	timeout time.Duration
}

// NewBoundedQueueObserver wraps next with the per-callback bound
// perCallTimeout; a non-positive value selects defaultQueueObserverTimeout.
// A nil next yields a no-op observer, so optional wiring stays safe.
func NewBoundedQueueObserver(next QueueObserver, perCallTimeout time.Duration) *BoundedQueueObserver {
	if perCallTimeout <= 0 {
		perCallTimeout = defaultQueueObserverTimeout
	}
	return &BoundedQueueObserver{next: next, timeout: perCallTimeout}
}

// OnSessionStarted reports the committed session-start fact; see the
// BoundedQueueObserver contract.
func (b *BoundedQueueObserver) OnSessionStarted(ctx context.Context, sessionID string) error {
	b.dispatch(ctx, "session started", sessionID, queueStartAttempts, func(callCtx context.Context) error {
		return b.next.OnSessionStarted(callCtx, sessionID)
	})
	return nil
}

// OnParticipantJoined reports the committed participant-join fact; see the
// BoundedQueueObserver contract.
func (b *BoundedQueueObserver) OnParticipantJoined(ctx context.Context, sessionID, userID string) error {
	b.dispatch(ctx, "participant joined", sessionID, 1, func(callCtx context.Context) error {
		return b.next.OnParticipantJoined(callCtx, sessionID, userID)
	})
	return nil
}

// OnSessionEnded reports the committed session-end fact; see the
// BoundedQueueObserver contract.
func (b *BoundedQueueObserver) OnSessionEnded(ctx context.Context, sessionID string) error {
	b.dispatch(ctx, "session ended", sessionID, 1, func(callCtx context.Context) error {
		return b.next.OnSessionEnded(callCtx, sessionID)
	})
	return nil
}

var errQueueCallbackPanicked = errors.New("queue callback panicked")

// dispatch runs one callback, up to attempts times, under the per-call bound.
// The caller returns at the latest when the bound expires; neither errors nor
// panics cross back, and a failure is logged with the session.
func (b *BoundedQueueObserver) dispatch(ctx context.Context, fact, sessionID string, attempts int, call func(context.Context) error) {
	if b.next == nil {
		return
	}
	// The fact is committed: a caller that hangs up must not stop the queue
	// from following it.
	callCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), b.timeout)
	defer cancel()
	done := make(chan error, 1)
	go func() {
		defer func() {
			if recovered := recover(); recovered != nil {
				slog.ErrorContext(ctx, "queue callback panicked", "fact", fact, "session_id", sessionID,
					"recover", logging.SafePanic(recovered), "stack", string(debug.Stack()))
				done <- errQueueCallbackPanicked
			}
		}()
		done <- retryQueueCall(callCtx, attempts, call)
	}()
	var err error
	select {
	case err = <-done:
	case <-callCtx.Done():
		// Bound exceeded; the callback goroutine is abandoned to finish (or
		// hang) on its own.
		err = callCtx.Err()
	}
	if err != nil {
		slog.ErrorContext(ctx, "queue not updated", "fact", fact, "session_id", sessionID, "error", logging.SafeError(err))
	}
}

// retryQueueCall calls call until it succeeds, attempts run out or ctx ends.
func retryQueueCall(ctx context.Context, attempts int, call func(context.Context) error) error {
	for attempt := 1; ; attempt++ {
		err := call(ctx)
		if err == nil || attempt >= attempts {
			return err
		}
		select {
		case <-ctx.Done():
			return err
		case <-time.After(queueStartRetryDelay * time.Duration(attempt)):
		}
	}
}
