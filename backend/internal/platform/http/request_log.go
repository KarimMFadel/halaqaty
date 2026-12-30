package http

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"sync"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

const (
	logKeyRequestID = "request_id"
	logKeyUserID    = "user_id"
	logKeyError     = "error"
)

// requestLog collects what the http_request line needs from inner layers. A
// handler can still be running after its deadline, so access is locked.
type requestLog struct {
	mu     sync.Mutex
	userID string
	err    error
	// late logs an error recorded after the http_request line was written.
	late func(userID string, err error)
	done bool
}

type requestLogContextKey struct{}

func requestLogFromContext(ctx context.Context) *requestLog {
	entry, _ := ctx.Value(requestLogContextKey{}).(*requestLog)
	return entry
}

// SetRequestUser names the signed-in user on the request's log line.
func SetRequestUser(ctx context.Context, userID string) {
	entry := requestLogFromContext(ctx)
	if entry == nil {
		return
	}
	entry.mu.Lock()
	defer entry.mu.Unlock()
	entry.userID = userID
}

// RecordError keeps the cause of a failed request for its log line. Call it
// before writing an answer that hides the cause. The first cause is kept, and
// it is logged through logging.SafeError. Outside LoggerMiddleware it is logged
// at once, so it is never lost.
func RecordError(w http.ResponseWriter, err error) {
	if recorder, ok := w.(interface{ requestLog() *requestLog }); ok && recorder.requestLog() != nil {
		recorder.requestLog().recordError(err)
		return
	}
	slog.Error("request failed", logKeyError, logging.SafeError(err))
}

func (l *requestLog) recordError(err error) {
	if l == nil || err == nil {
		return
	}
	l.mu.Lock()
	if !l.done {
		if l.err == nil {
			l.err = err
		}
		l.mu.Unlock()
		return
	}
	userID := l.userID
	l.mu.Unlock()
	// A handler stopped because its client left is not a fault.
	if !errors.Is(err, context.Canceled) {
		l.late(userID, err)
	}
}

// finish returns what was collected; later errors go to late.
func (l *requestLog) finish() (string, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.done = true
	return l.userID, l.err
}

// requestLevel makes failures filterable by level. A failure caused by the
// client leaving is not a fault.
func requestLevel(ctx context.Context, status int, err error) slog.Level {
	switch {
	case status >= http.StatusInternalServerError:
		if errors.Is(err, context.Canceled) && errors.Is(ctx.Err(), context.Canceled) {
			return slog.LevelInfo
		}
		return slog.LevelError
	case status == http.StatusTooManyRequests:
		return slog.LevelWarn
	default:
		return slog.LevelInfo
	}
}

// errorAttrs returns the user and error attributes that have a value.
func errorAttrs(userID string, err error) []slog.Attr {
	var attrs []slog.Attr
	if userID != "" {
		attrs = append(attrs, slog.String(logKeyUserID, userID))
	}
	if err != nil {
		attrs = append(attrs, slog.String(logKeyError, logging.SafeError(err)))
	}
	return attrs
}

// contextHandler adds the request ID in the context to every log line, so audit
// and error lines can be matched to their http_request line.
type contextHandler struct{ slog.Handler }

// NewContextHandler wraps next so lines logged with a request context carry its
// request_id.
func NewContextHandler(next slog.Handler) slog.Handler { return contextHandler{next} }

// Handle implements slog.Handler.
func (h contextHandler) Handle(ctx context.Context, record slog.Record) error {
	requestID := RequestIDFromContext(ctx)
	record.Attrs(func(attr slog.Attr) bool {
		if attr.Key == logKeyRequestID {
			requestID = ""
		}
		return requestID != ""
	})
	if requestID != "" {
		record = record.Clone()
		record.AddAttrs(slog.String(logKeyRequestID, requestID))
	}
	return h.Handler.Handle(ctx, record)
}

// WithAttrs implements slog.Handler.
func (h contextHandler) WithAttrs(attrs []slog.Attr) slog.Handler {
	return contextHandler{h.Handler.WithAttrs(attrs)}
}

// WithGroup implements slog.Handler.
func (h contextHandler) WithGroup(name string) slog.Handler {
	return contextHandler{h.Handler.WithGroup(name)}
}
