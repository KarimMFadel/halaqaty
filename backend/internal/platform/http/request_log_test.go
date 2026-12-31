package http

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// logLines is a goroutine-safe log target that returns the parsed lines.
type logLines struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (l *logLines) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.buf.Write(p)
}

func (l *logLines) named(t *testing.T, message string) []map[string]any {
	t.Helper()
	l.mu.Lock()
	defer l.mu.Unlock()
	var found []map[string]any
	for line := range strings.Lines(l.buf.String()) {
		var entry map[string]any
		if err := json.Unmarshal([]byte(line), &entry); err != nil {
			t.Fatalf("log line %q: %v", line, err)
		}
		if entry["msg"] == message {
			found = append(found, entry)
		}
	}
	return found
}

// serveLogged runs one request through the router's log, timeout and recovery order.
func serveLogged(timeout time.Duration, r *http.Request, handler http.HandlerFunc) (*httptest.ResponseRecorder, *logLines) {
	logs := &logLines{}
	logger := slog.New(slog.NewJSONHandler(logs, nil))
	rec := httptest.NewRecorder()
	RequestIDMiddleware(LoggerMiddleware(logger, TimeoutMiddleware(timeout, RecoveryMiddleware(logger, handler)))).ServeHTTP(rec, r)
	return rec, logs
}

func onlyLine(t *testing.T, logs *logLines, message string) map[string]any {
	t.Helper()
	lines := logs.named(t, message)
	if len(lines) != 1 {
		t.Fatalf("%d %q lines, want 1", len(lines), message)
	}
	return lines[0]
}

func TestRequestLog_ServerErrorNamesUserAndCause(t *testing.T) {
	rec, logs := serveLogged(time.Minute, httptest.NewRequest(http.MethodGet, "/circles", nil), func(w http.ResponseWriter, r *http.Request) {
		SetRequestUser(r.Context(), "user-1")
		RecordError(w, fmt.Errorf("list circles: %w", errors.New("no row for person@example.com")))
		WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
	})
	line := onlyLine(t, logs, "http_request")
	for key, want := range map[string]any{
		"level": "ERROR", "status": float64(500), "user_id": "user-1", "path": "/circles",
		"request_id": rec.Header().Get(httpconst.HeaderRequestID), "error": "list circles [*errors.errorString]",
	} {
		if line[key] != want {
			t.Errorf("%s = %v, want %v", key, line[key], want)
		}
	}
	if strings.Contains(rec.Body.String(), "list circles") {
		t.Errorf("answer %q shows the cause", rec.Body)
	}
}

func TestRequestLog_LevelFollowsStatus(t *testing.T) {
	for status, want := range map[int]string{200: "INFO", 404: "INFO", 429: "WARN", 500: "ERROR", 503: "ERROR"} {
		_, logs := serveLogged(time.Minute, httptest.NewRequest(http.MethodGet, "/", nil), func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(status)
		})
		if got := onlyLine(t, logs, "http_request")["level"]; got != want {
			t.Errorf("status %d logged at %v, want %s", status, got, want)
		}
	}
}

func TestRequestLog_TimeoutLogsTheAnswerTheClientGot(t *testing.T) {
	recorded := make(chan struct{})
	rec, logs := serveLogged(5*time.Millisecond, httptest.NewRequest(http.MethodGet, "/slow", nil), func(w http.ResponseWriter, r *http.Request) {
		SetRequestUser(r.Context(), "user-1")
		defer close(recorded)
		<-r.Context().Done()
		time.Sleep(50 * time.Millisecond) // let the timeout answer first
		RecordError(w, fmt.Errorf("read history: %w", r.Context().Err()))
	})
	<-recorded
	line := onlyLine(t, logs, "http_request")
	if rec.Code != http.StatusServiceUnavailable || line["status"] != float64(rec.Code) || line["user_id"] != "user-1" {
		t.Errorf("answer %d, logged %v", rec.Code, line)
	}
	if id := rec.Header().Get(httpconst.HeaderRequestID); id == "" || line["request_id"] != id {
		t.Errorf("request ID: answered %q, logged %v", id, line["request_id"])
	}
	late := onlyLine(t, logs, "request failed after its answer")
	if late["request_id"] != line["request_id"] || late["error"] != "read history: context deadline exceeded" {
		t.Errorf("late line = %v", late)
	}
}

func TestRequestLog_ClientThatLeftIsNotAFault(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	release := make(chan struct{})
	defer close(release)
	_, logs := serveLogged(time.Minute, httptest.NewRequestWithContext(ctx, http.MethodGet, "/", nil), func(http.ResponseWriter, *http.Request) {
		cancel()
		<-release
	})
	line := onlyLine(t, logs, "http_request")
	if line["level"] != "INFO" || line["error"] != "context canceled" {
		t.Errorf("line = %v, want an info line naming the cancellation", line)
	}
}

func TestRequestLog_FailureFromALeavingClientIsInfo(t *testing.T) {
	fail := func(w http.ResponseWriter, err error) {
		RecordError(w, fmt.Errorf("list circles: %w", err))
		WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
	}
	for name, tt := range map[string]struct {
		clientLeft bool
		cause      error
		want       string
	}{
		"client left":                   {true, context.Canceled, "INFO"},
		"other failure, client left":    {true, errors.New("no connection"), "ERROR"},
		"cancelled inside, client here": {false, context.Canceled, "ERROR"},
	} {
		t.Run(name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			logs := &logLines{}
			handler := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
				if tt.clientLeft {
					cancel()
				}
				fail(w, tt.cause)
			})
			LoggerMiddleware(slog.New(slog.NewJSONHandler(logs, nil)), handler).
				ServeHTTP(httptest.NewRecorder(), httptest.NewRequestWithContext(ctx, http.MethodGet, "/", nil))
			if got := onlyLine(t, logs, "http_request")["level"]; got != tt.want {
				t.Errorf("level = %v, want %s", got, tt.want)
			}
		})
	}
}

func TestRequestLog_LateCancellationIsNotLogged(t *testing.T) {
	logs := &logLines{}
	var writer http.ResponseWriter
	LoggerMiddleware(slog.New(slog.NewJSONHandler(logs, nil)), http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		writer = w
	})).ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/", nil))
	RecordError(writer, fmt.Errorf("read history: %w", context.Canceled))
	if late := logs.named(t, "request failed after its answer"); len(late) != 0 {
		t.Errorf("late lines = %v, want none", late)
	}
	RecordError(writer, errors.New("no connection"))
	onlyLine(t, logs, "request failed after its answer")
}

func TestRequestLog_PanicHasRequestIDAndPlace(t *testing.T) {
	rec, logs := serveLogged(time.Minute, httptest.NewRequest(http.MethodGet, "/", nil), func(http.ResponseWriter, *http.Request) {
		panic("bad email person@example.com")
	})
	if rec.Code != http.StatusInternalServerError {
		t.Errorf("status = %d, want 500", rec.Code)
	}
	line := onlyLine(t, logs, "panic recovered")
	if line["request_id"] != rec.Header().Get(httpconst.HeaderRequestID) || line["request_id"] == "" {
		t.Errorf("request_id = %v", line["request_id"])
	}
	stack, _ := line["stack"].(string)
	if !strings.Contains(stack, "request_log_test.go") {
		t.Errorf("stack does not name the panicking file: %q", stack)
	}
	if strings.Contains(logs.buf.String(), "person@example.com") {
		t.Errorf("log holds the panic value: %s", logs.buf.String())
	}
}

func TestRequestID_AcceptsOnlyIDs(t *testing.T) {
	for sent, kept := range map[string]bool{
		"client-id.1": true, "person@example.com": false, "a b": false, "": false, strings.Repeat("a", 65): false,
	} {
		req := httptest.NewRequest(http.MethodGet, "/", nil)
		req.Header.Set(httpconst.HeaderRequestID, sent)
		rec, _ := serveLogged(time.Minute, req, func(http.ResponseWriter, *http.Request) {})
		if got := rec.Header().Get(httpconst.HeaderRequestID); (got == sent) != kept || got == "" {
			t.Errorf("sent %q, answered %q, want kept = %v", sent, got, kept)
		}
	}
}

func TestContextHandler_AddsRequestIDOnce(t *testing.T) {
	var logs bytes.Buffer
	logger := slog.New(NewContextHandler(slog.NewJSONHandler(&logs, nil))).With("component", "test")
	ctx := context.WithValue(context.Background(), RequestIDContextKey{}, "req-1")
	logger.InfoContext(ctx, "added")
	logger.InfoContext(ctx, "kept", "request_id", "req-1")
	logger.Info("no request")
	lines := strings.Split(strings.TrimSpace(logs.String()), "\n")
	for i, want := range []int{1, 1, 0} {
		if got := strings.Count(lines[i], `"request_id":"req-1"`); got != want {
			t.Errorf("line %q has %d request IDs, want %d", lines[i], got, want)
		}
	}
}
