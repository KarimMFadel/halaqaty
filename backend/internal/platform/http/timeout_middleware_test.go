package http

import (
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

func TestTimeoutMiddleware_ReturnsJSONErrorEnvelope(t *testing.T) {
	release := make(chan struct{})
	defer close(release)
	handler := TimeoutMiddleware(time.Millisecond, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		<-release
	}))
	rec := httptest.NewRecorder()

	handler.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/", nil))

	if rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("status: got %d, want %d", rec.Code, http.StatusServiceUnavailable)
	}
	if got := rec.Header().Get(httpconst.HeaderContentType); got != httpconst.ContentTypeApplicationJSON {
		t.Fatalf("content type: got %q, want %q", got, httpconst.ContentTypeApplicationJSON)
	}
	var envelope ErrorEnvelope
	if err := json.NewDecoder(rec.Body).Decode(&envelope); err != nil {
		t.Fatalf("decode error envelope: %v", err)
	}
	if envelope.Error.Code != httpconst.ErrorCodeRequestTimeout {
		t.Fatalf("error code: got %q, want %q", envelope.Error.Code, httpconst.ErrorCodeRequestTimeout)
	}
}

// deadlineRecorder keeps the deadlines set on the connection.
type deadlineRecorder struct {
	*httptest.ResponseRecorder
	read, write time.Time
}

func (d *deadlineRecorder) SetReadDeadline(at time.Time) error {
	d.read = at
	return nil
}

func (d *deadlineRecorder) SetWriteDeadline(at time.Time) error {
	d.write = at
	return nil
}

// A client that sends its body or takes its answer slowly must still be cut off.
func TestTimeoutMiddleware_BoundsTheConnection(t *testing.T) {
	const timeout = time.Minute
	conn := &deadlineRecorder{ResponseRecorder: httptest.NewRecorder()}
	logger := slog.New(slog.DiscardHandler)
	handler := LoggerMiddleware(logger, TimeoutMiddleware(timeout, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {})))
	start := time.Now()

	handler.ServeHTTP(conn, httptest.NewRequest(http.MethodGet, "/", nil))

	for name, at := range map[string]time.Time{"read": conn.read, "write": conn.write} {
		if left := at.Sub(start); left <= timeout || left > timeout+2*answerGrace {
			t.Errorf("%s deadline after %s, want a little more than %s", name, left, timeout)
		}
	}
}

func TestWebSocketUpgradeThroughResponseRecorder(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(testWriter{t}, nil))
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, err := (&websocket.Upgrader{}).Upgrade(w, r, nil)
		if err != nil {
			t.Errorf("upgrade websocket: %v", err)
			return
		}
		defer func() { _ = conn.Close() }()
	})
	wrapped := RecoveryMiddleware(logger,
		RequestIDMiddleware(LoggerMiddleware(logger, handler)),
	)
	server := httptest.NewServer(wrapped)
	defer server.Close()

	conn, _, err := websocket.DefaultDialer.Dial("ws"+server.URL[len("http"):], nil)
	if err != nil {
		t.Fatalf("dial websocket through shared middleware: %v", err)
	}
	defer func() { _ = conn.Close() }()
}

type testWriter struct{ t *testing.T }

func (w testWriter) Write(p []byte) (int, error) {
	w.t.Log(string(p))
	return len(p), nil
}
