package realtime

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"

	"github.com/gorilla/websocket"
)

// FR-034: a connection that stays open after its device signed out can do
// nothing more with it.
func TestHub_RefusesASignedOutDevice(t *testing.T) {
	typing := map[string]any{"type": CommandChatTyping, "request_id": "00000000-0000-0000-0000-000000000001", "payload": map[string]any{"circle_id": chatCircleID1, "is_typing": true}}
	subscribe := map[string]any{"action": realtimeActionSubscribe, "topic": "circle." + chatCircleID1}
	for _, tc := range []struct {
		name    string
		message map[string]any
		err     error
	}{
		{"chat command", typing, nil},
		{"session command", map[string]any{"type": "cmd.hand.raise", "payload": map[string]any{}}, nil},
		{"subscription", subscribe, nil},
		{"failed check keeps the connection", typing, errors.New("db down")},
	} {
		t.Run(tc.name, func(t *testing.T) {
			tickets := NewTicketService(hubTicketReader{circleID: chatCircleID1})
			hub := NewHub(tickets, nil)
			var handled atomic.Int32
			hub.SetChatCommandHandler(func(context.Context, ChatCommand) error { handled.Add(1); return nil })
			var signedOut atomic.Bool
			hub.SetSessionCheck(func(_ context.Context, sessionID, userID string) (bool, error) {
				if sessionID != "device-1" || userID != "user-1" {
					t.Errorf("checked session %q of %q", sessionID, userID)
				}
				if signedOut.Load() {
					return false, tc.err
				}
				return true, nil
			})
			server := httptest.NewServer(hub)
			defer server.Close()
			ticket, err := tickets.IssueForSession(context.Background(), "user-1", "device-1")
			if err != nil {
				t.Fatal(err)
			}
			conn := dialHub(t, server, ticket.Token)
			defer func() { _ = conn.Close() }()
			subscribeChatTopic(t, conn, chatCircleID1)

			signedOut.Store(true)
			writeHub(t, conn, tc.message)
			if tc.err != nil {
				if got := readHub(t, conn); got["type"] != realtimeTypeError {
					t.Fatalf("answer = %v, want an error", got)
				}
			} else if _, frame, err := conn.ReadMessage(); err == nil {
				t.Fatalf("signed-out device got %s, want a closed connection", frame)
			}
			if handled.Load() != 0 {
				t.Fatalf("handled %d commands of a signed-out device", handled.Load())
			}
		})
	}
}

// A ticket lives a minute, so an old phone may still hold one.
func TestHub_RefusesATicketFromBeforeTheSignOut(t *testing.T) {
	for _, tc := range []struct {
		name   string
		err    error
		status int
	}{
		{"signed out", nil, http.StatusUnauthorized},
		{"failed check", errors.New("db down"), http.StatusServiceUnavailable},
	} {
		t.Run(tc.name, func(t *testing.T) {
			tickets := NewTicketService(hubTicketReader{})
			hub := NewHub(tickets, nil)
			hub.SetSessionCheck(func(context.Context, string, string) (bool, error) { return false, tc.err })
			server := httptest.NewServer(hub)
			defer server.Close()
			ticket, err := tickets.IssueForSession(context.Background(), "user-1", "device-1")
			if err != nil {
				t.Fatal(err)
			}
			_, response, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(server.URL, "http")+"?token="+ticket.Token, nil)
			if err == nil || response == nil || response.StatusCode != tc.status {
				t.Fatalf("handshake = %v, %v; want status %d", response, err, tc.status)
			}
		})
	}
}

// An old phone that keeps answering pings must not take the slots of the phone
// the person signed in on since.
func TestHub_SignedOutDevicesDoNotUseUpTheLimit(t *testing.T) {
	tickets := NewTicketService(hubTicketReader{})
	hub := NewHub(tickets, nil)
	hub.SetLimits(2, 30)
	var signedOut sync.Map
	hub.SetSessionCheck(func(_ context.Context, sessionID, _ string) (bool, error) {
		_, out := signedOut.Load(sessionID)
		return !out, nil
	})
	server := httptest.NewServer(hub)
	defer server.Close()
	connect := func(device string) *websocket.Conn {
		ticket, err := tickets.IssueForSession(context.Background(), "user-1", device)
		if err != nil {
			t.Fatal(err)
		}
		return dialHub(t, server, ticket.Token)
	}
	for range 2 {
		old := connect("old-phone")
		defer func() { _ = old.Close() }()
		answerPings(old)
	}
	signedOut.Store("old-phone", true)
	_ = connect("new-phone").Close()
}
