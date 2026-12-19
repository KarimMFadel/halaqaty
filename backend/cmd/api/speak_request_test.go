package main

import (
	"context"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

const speakRequestSessionID = "99999999-9999-9999-9999-999999999999"

type speakRequestHubAccess struct{}

func (speakRequestHubAccess) ListCircleIDs(context.Context, string) ([]string, error) {
	return []string{"11111111-1111-1111-1111-111111111111"}, nil
}

func (speakRequestHubAccess) AuthorizeSessionTopic(context.Context, string, string) error { return nil }

// The hub delivers in order, so a marker sent last shows which frames a
// connection was refused.
func TestSpeakRequestReachesOnlyItsCurrentRecipient(t *testing.T) {
	for name, tt := range map[string]struct {
		user      string
		mayStill  bool
		delivered bool
	}{
		"the asked participant":               {user: "asked", mayStill: true, delivered: true},
		"the asked participant, access ended": {user: "asked", mayStill: false},
		"another participant":                 {user: "other", mayStill: true},
	} {
		t.Run(name, func(t *testing.T) {
			tickets := realtime.NewTicketService(speakRequestHubAccess{})
			hub := realtime.NewHub(tickets, speakRequestHubAccess{})
			server := httptest.NewServer(hub)
			defer server.Close()
			conn := subscribeToSession(t, tickets, server, tt.user)

			notify := speakRequestNotifier(hub, func(sessionID string) realtime.DeliveryAuthorizer {
				return func(context.Context, realtime.ConnectionIdentity) (bool, error) {
					return sessionID == speakRequestSessionID && tt.mayStill, nil
				}
			})
			if err := notify(context.Background(), speakRequestSessionID, "asked", map[string]any{"type": "asked"}); err != nil {
				t.Fatal(err)
			}
			topic, err := realtime.NewSessionTopic(speakRequestSessionID)
			if err != nil {
				t.Fatal(err)
			}
			if err := hub.BroadcastAuthorized(context.Background(), topic, realtime.AuthorizedDelivery{
				Payload:   map[string]any{"type": "marker"},
				Authorize: func(context.Context, realtime.ConnectionIdentity) (bool, error) { return true, nil },
			}); err != nil {
				t.Fatal(err)
			}
			want := "marker"
			if tt.delivered {
				want = "asked"
			}
			if got := readEventType(t, conn); got != want {
				t.Fatalf("first event = %q, want %q", got, want)
			}
		})
	}
}

func subscribeToSession(t *testing.T, tickets *realtime.TicketService, server *httptest.Server, userID string) *websocket.Conn {
	t.Helper()
	ticket, err := tickets.Issue(context.Background(), userID)
	if err != nil {
		t.Fatal(err)
	}
	conn, _, err := websocket.DefaultDialer.Dial("ws"+server.URL[len("http"):]+"?token="+ticket.Token, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = conn.Close() })
	if err := conn.WriteJSON(map[string]any{"action": "subscribe", "topic": "session." + speakRequestSessionID}); err != nil {
		t.Fatal(err)
	}
	if got := readEventType(t, conn); got != "subscribed" {
		t.Fatalf("subscribe response = %q", got)
	}
	return conn
}

func readEventType(t *testing.T, conn *websocket.Conn) string {
	t.Helper()
	if err := conn.SetReadDeadline(time.Now().Add(10 * time.Second)); err != nil {
		t.Fatal(err)
	}
	var event struct {
		Type string `json:"type"`
	}
	if err := conn.ReadJSON(&event); err != nil {
		t.Fatal(err)
	}
	return event.Type
}
