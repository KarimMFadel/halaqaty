package realtime

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

const hubCircleID = "11111111-1111-1111-1111-111111111111"

type syncBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *syncBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

// waitFor returns the log once it holds want.
func (b *syncBuffer) waitFor(t *testing.T, want string) string {
	t.Helper()
	for deadline := time.Now().Add(5 * time.Second); time.Now().Before(deadline); time.Sleep(5 * time.Millisecond) {
		if logs := b.String(); strings.Contains(logs, want) {
			return logs
		}
	}
	t.Fatalf("log = %s, want %s", b.String(), want)
	return ""
}

func captureHubLogs(t *testing.T) *syncBuffer {
	t.Helper()
	logs := &syncBuffer{}
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(logs, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })
	return logs
}

func serveHub(t *testing.T, sessions SessionTopicAuthorizer) (*Hub, *httptest.Server, string) {
	t.Helper()
	tickets := NewTicketService(hubTicketReader{circleID: hubCircleID})
	hub := NewHub(tickets, sessions)
	server := httptest.NewServer(hub)
	t.Cleanup(server.Close)
	ticket, err := tickets.Issue(context.Background(), "user-1")
	if err != nil {
		t.Fatal(err)
	}
	return hub, server, ticket.Token
}

func TestHubLog_ClientCloseHidesItsText(t *testing.T) {
	logs := captureHubLogs(t)
	_, server, token := serveHub(t, hubSessionAuthorizer{})
	conn := dialHub(t, server, token)
	defer func() { _ = conn.Close() }()
	if err := conn.WriteMessage(websocket.CloseMessage, websocket.FormatCloseMessage(websocket.CloseNormalClosure, "person@example.com")); err != nil {
		t.Fatal(err)
	}
	got := logs.waitFor(t, `"reason":"closed by client"`)
	if !strings.Contains(got, `"user_id":"user-1"`) || strings.Contains(got, "person@example.com") || strings.Contains(got, token) {
		t.Errorf("log = %s, want the user ID and neither the close text nor the ticket", got)
	}
}

func TestHubLog_FirstServerReasonWins(t *testing.T) {
	logs := captureHubLogs(t)
	hub, server, token := serveHub(t, hubSessionAuthorizer{})
	conn := dialHub(t, server, token)
	defer func() { _ = conn.Close() }()
	writeHub(t, conn, map[string]any{"type": "ping"})
	readHub(t, conn)
	hub.mu.Lock()
	var open *hubClient
	for client := range hub.clients {
		open = client
	}
	hub.mu.Unlock()
	hub.remove(open, closeReasonSilent)
	logs.waitFor(t, `"reason":"no answer to ping"`)
}

func TestHubLog_RefusedConnections(t *testing.T) {
	logs := captureHubLogs(t)
	hub, server, token := serveHub(t, hubSessionAuthorizer{})
	hub.SetLimits(1, 0)
	url := "ws" + strings.TrimPrefix(server.URL, "http") + "?token="
	if _, response, err := websocket.DefaultDialer.Dial(url+"forged-ticket", nil); err == nil || response.StatusCode != http.StatusUnauthorized {
		t.Fatalf("forged ticket: err = %v", err)
	}
	if got := logs.waitFor(t, `"reason":"ticket refused"`); strings.Contains(got, "forged-ticket") {
		t.Errorf("log holds the ticket: %s", got)
	}
	first := dialHub(t, server, token)
	defer func() { _ = first.Close() }()
	answerPings(first)
	if _, _, err := websocket.DefaultDialer.Dial(url+token, nil); err == nil {
		t.Fatal("second connection was accepted")
	}
	logs.waitFor(t, `"reason":"connection limit"`)
}

type refusingAuthorizer struct{}

func (refusingAuthorizer) AuthorizeSessionTopic(context.Context, string, string) error {
	return errors.New("not a member")
}

func TestHubLog_TopicAndSnapshotFailures(t *testing.T) {
	logs := captureHubLogs(t)
	_, server, token := serveHub(t, refusingAuthorizer{})
	conn := dialHub(t, server, token)
	defer func() { _ = conn.Close() }()
	writeHub(t, conn, map[string]any{"action": "subscribe", "topic": "session." + hubSessionID})
	readHub(t, conn)
	logs.waitFor(t, `"topic_id":"`+hubSessionID+`","error":"not a member"`)

	hub, server, token := serveHub(t, hubSessionAuthorizer{})
	hub.SetSessionSnapshotProvider(func(context.Context, string, string) (map[string]any, error) {
		return nil, errors.New("no row for person@example.com")
	})
	conn = dialHub(t, server, token)
	defer func() { _ = conn.Close() }()
	writeHub(t, conn, map[string]any{"action": "subscribe", "topic": "session." + hubSessionID})
	readHub(t, conn)
	if got := logs.waitFor(t, "realtime session snapshot failed"); strings.Contains(got, "person@example.com") {
		t.Errorf("log holds an email: %s", got)
	}
}

func TestReadCloseReason(t *testing.T) {
	tests := map[string]struct {
		err  error
		want string
	}{
		"client close": {&websocket.CloseError{Code: websocket.CloseGoingAway}, closeReasonClient},
		"dropped":      {&websocket.CloseError{Code: websocket.CloseAbnormalClosure}, closeReasonLost},
		"silent":       {os.ErrDeadlineExceeded, closeReasonIdle},
		"reset":        {io.ErrClosedPipe, closeReasonLost},
	}
	for name, tt := range tests {
		if got := readCloseReason(tt.err); got != tt.want {
			t.Errorf("%s: reason = %q, want %q", name, got, tt.want)
		}
	}
}

func TestHubLog_ChatCommandFailureNamesItsCause(t *testing.T) {
	logs := captureHubLogs(t)
	hub, server, token := serveHub(t, nil)
	hub.SetChatCommandHandler(func(context.Context, ChatCommand) error {
		return fmt.Errorf("check circle: %w", context.DeadlineExceeded)
	})
	conn := dialHub(t, server, token)
	defer func() { _ = conn.Close() }()
	writeHub(t, conn, map[string]any{"type": CommandChatTyping, "request_id": hubCircleID, "payload": map[string]any{"circle_id": hubCircleID, "is_typing": true}})
	logs.waitFor(t, `"user_id":"user-1","error":"check circle: context deadline exceeded"`)
}

// TestHubClient_WriteAfterCloseReplyKeepsTheReason asserts that a frame still
// waiting when the library answers the client's close does not log a write
// failure; the read loop names the real reason.
func TestHubClient_WriteAfterCloseReplyKeepsTheReason(t *testing.T) {
	t.Parallel()
	reasons := make(chan string, 1)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		upgrader := websocket.Upgrader{}
		conn, err := upgrader.Upgrade(w, r, nil)
		if err != nil {
			t.Errorf("upgrade: %v", err)
			reasons <- ""
			return
		}
		if err := conn.WriteControl(websocket.CloseMessage, nil, time.Now().Add(time.Second)); err != nil {
			t.Errorf("send close: %v", err)
		}
		client := &hubClient{conn: conn, pong: make(chan string, 1), writeTimeout: time.Second}
		client.queuePong("late")
		client.writePump()
		reasons <- client.closeReason
	}))
	defer server.Close()
	conn, _, err := websocket.DefaultDialer.Dial("ws"+server.URL[len("http"):], nil)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = conn.Close() }()
	if reason := <-reasons; reason != "" {
		t.Fatalf("close reason = %q, want it left to the read loop", reason)
	}
}
