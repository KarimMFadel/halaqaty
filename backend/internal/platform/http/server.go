package http

import (
	"bufio"
	"bytes"
	"context"
	"log/slog"
	"net"
	"net/http"
	"regexp"
	"runtime/debug"
	"slices"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// answerGrace is how much longer than the request a connection stays open, so
// the answer can still be sent.
const answerGrace = 5 * time.Second

// TimeoutMiddleware returns the standard JSON timeout envelope when a request
// exceeds its deadline. It belongs inside LoggerMiddleware, so the log holds the
// answer the client got, and outside RecoveryMiddleware, because next runs on
// its own goroutine.
//
// It replaces the server's ReadTimeout and WriteTimeout for this request, so the
// connection outlasts the timeout by answerGrace, whichever timeout a route has.
func TimeoutMiddleware(timeout time.Duration, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// Only a test recorder has no deadlines to set.
		conn := http.NewResponseController(w)
		closeAt := time.Now().Add(timeout + answerGrace)
		_ = conn.SetReadDeadline(closeAt)
		_ = conn.SetWriteDeadline(closeAt)

		ctx, cancel := context.WithTimeout(r.Context(), timeout)
		defer cancel()

		buffered := &timeoutResponseWriter{header: make(http.Header), log: requestLogFromContext(r.Context())}
		done := make(chan struct{})
		go func() {
			defer close(done)
			next.ServeHTTP(buffered, r.WithContext(ctx))
		}()

		select {
		case <-done:
			buffered.writeTo(w)
		case <-ctx.Done():
			buffered.log.recordError(ctx.Err())
			// net/http holds the answer back while next is still reading the body.
			_ = conn.SetReadDeadline(time.Now())
			WriteError(w, httpconst.ErrorCodeRequestTimeout, httpconst.ErrorMessageRequestTimeout, http.StatusServiceUnavailable)
		}
	})
}

type timeoutResponseWriter struct {
	header http.Header
	status int
	body   bytes.Buffer
	log    *requestLog
}

func (w *timeoutResponseWriter) requestLog() *requestLog { return w.log }

func (w *timeoutResponseWriter) Header() http.Header {
	return w.header
}

func (w *timeoutResponseWriter) WriteHeader(status int) {
	if w.status == 0 {
		w.status = status
	}
}

func (w *timeoutResponseWriter) Write(body []byte) (int, error) {
	if w.status == 0 {
		w.status = http.StatusOK
	}
	return w.body.Write(body)
}

func (w *timeoutResponseWriter) writeTo(target http.ResponseWriter) {
	for key, values := range w.header {
		target.Header()[key] = append([]string(nil), values...)
	}
	if w.status == 0 {
		w.status = http.StatusOK
	}
	target.WriteHeader(w.status)
	_, _ = target.Write(w.body.Bytes())
}

// RequestIDContextKey is the context key for the request ID.
type RequestIDContextKey struct{}

// RequestIDFromContext returns the request ID stored in the context, if any.
func RequestIDFromContext(ctx context.Context) string {
	id, _ := ctx.Value(RequestIDContextKey{}).(string)
	return id
}

// acceptedRequestID limits the client's request ID to an ID, because it is
// repeated on every log line of the request.
var acceptedRequestID = regexp.MustCompile(`^[A-Za-z0-9._-]{1,64}$`)

// RequestIDMiddleware reads X-Request-ID from the request or generates a new UUID
// when it is missing or not an ID,
// stores it in the request context, and echoes it in the response header.
func RequestIDMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requestID := r.Header.Get(httpconst.HeaderRequestID)
		if !acceptedRequestID.MatchString(requestID) {
			requestID = uuid.NewString()
		}
		w.Header().Set(httpconst.HeaderRequestID, requestID)
		ctx := context.WithValue(r.Context(), RequestIDContextKey{}, requestID)
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}

// LoggerMiddleware logs each request with request_id, method, path, status,
// user_id, and the cause given to RecordError. Server errors are logged at error
// level and refused rates at warning level.
func LoggerMiddleware(logger *slog.Logger, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		request := []slog.Attr{
			slog.String(logKeyRequestID, RequestIDFromContext(r.Context())),
			slog.String("method", r.Method),
			slog.String("path", r.URL.Path),
		}
		entry := &requestLog{late: func(userID string, err error) {
			logger.LogAttrs(r.Context(), slog.LevelError, "request failed after its answer",
				slices.Concat(request, errorAttrs(userID, err))...)
		}}
		wrapped := &responseRecorder{ResponseWriter: w, statusCode: http.StatusOK, log: entry}
		next.ServeHTTP(wrapped, r.WithContext(context.WithValue(r.Context(), requestLogContextKey{}, entry)))

		userID, err := entry.finish()
		logger.LogAttrs(r.Context(), requestLevel(r.Context(), wrapped.statusCode, err), "http_request",
			slices.Concat(request, []slog.Attr{
				slog.Int("status", wrapped.statusCode),
				slog.Duration("duration", time.Since(start)),
			}, errorAttrs(userID, err))...)
	})
}

// RecoveryMiddleware recovers from panics, logs them with their stack, and
// returns a 500 error. It belongs inside RequestIDMiddleware, so the line has a
// request_id.
func RecoveryMiddleware(logger *slog.Logger, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		defer func() {
			if rec := recover(); rec != nil {
				logger.ErrorContext(
					r.Context(),
					"panic recovered",
					slog.String(logKeyRequestID, RequestIDFromContext(r.Context())),
					slog.String("path", r.URL.Path),
					slog.String("recover", logging.SafePanic(rec)),
					slog.String("stack", string(debug.Stack())),
				)
				WriteError(
					w,
					httpconst.ErrorCodeInternalServerError,
					httpconst.ErrorMessageInternalServerError,
					http.StatusInternalServerError,
				)
			}
		}()
		next.ServeHTTP(w, r)
	})
}

type responseRecorder struct {
	http.ResponseWriter
	statusCode int
	log        *requestLog
}

func (rr *responseRecorder) requestLog() *requestLog { return rr.log }

// Unwrap lets http.ResponseController reach the connection.
func (rr *responseRecorder) Unwrap() http.ResponseWriter { return rr.ResponseWriter }

func (rr *responseRecorder) WriteHeader(code int) {
	rr.statusCode = code
	rr.ResponseWriter.WriteHeader(code)
}

func (rr *responseRecorder) Hijack() (net.Conn, *bufio.ReadWriter, error) {
	hijacker, ok := rr.ResponseWriter.(http.Hijacker)
	if !ok {
		return nil, nil, http.ErrNotSupported
	}
	rr.statusCode = http.StatusSwitchingProtocols
	return hijacker.Hijack()
}

// MaxBytesMiddleware wraps each request body with an http.MaxBytesReader so
// oversized payloads are rejected before reaching handler logic.
// A 1 MiB cap is sufficient for auth/profile JSON; raise if file upload routes
// are added (ponytail: single cap, per-route if limits diverge).
func MaxBytesMiddleware(maxBytes int64, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		r.Body = http.MaxBytesReader(w, r.Body, maxBytes)
		next.ServeHTTP(w, r)
	})
}
