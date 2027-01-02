package realtime

import (
	"context"
	"errors"
	"net/http/httptest"
	"sync/atomic"
	"testing"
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
		{"failed check", typing, errors.New("db down")},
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
			got := readHub(t, conn)
			payload, _ := got["payload"].(map[string]any)
			if got["type"] != realtimeTypeError || payload["code"] != realtimeErrorUnauthorized || handled.Load() != 0 {
				t.Fatalf("signed-out device got %v after %d commands, want UNAUTHORIZED", got, handled.Load())
			}
		})
	}
}
