package main

import (
	"context"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

const notifiedSessionID = "99999999-9999-9999-9999-999999999999"

type hubAccess struct{}

func (hubAccess) ListCircleIDs(context.Context, string) ([]string, error) {
	return []string{"11111111-1111-1111-1111-111111111111"}, nil
}

func (hubAccess) AuthorizeSessionTopic(context.Context, string, string) error { return nil }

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
			delivered := deliversToSubscriber(t, tt.user, func(hub *realtime.Hub) error {
				return speakRequestNotifier(hub, recipientsOfNotifiedSession(tt.mayStill))(
					context.Background(), notifiedSessionID, "asked", map[string]any{"type": "notice"})
			})
			if delivered != tt.delivered {
				t.Fatalf("delivered = %v, want %v", delivered, tt.delivered)
			}
		})
	}
}

func TestSessionEndedReachesOnlyCurrentRecipients(t *testing.T) {
	for _, mayStill := range []bool{true, false} {
		delivered := deliversToSubscriber(t, "member", func(hub *realtime.Hub) error {
			return sessionEventNotifier(hub, recipientsOfNotifiedSession(mayStill))(
				context.Background(), notifiedSessionID, "ended", map[string]any{"type": "notice"})
		})
		if delivered != mayStill {
			t.Fatalf("delivered = %v for a recipient with access %v", delivered, mayStill)
		}
	}
}

func recipientsOfNotifiedSession(mayStill bool) realtime.SessionEventAuthorizer {
	return func(sessionID string) realtime.DeliveryAuthorizer {
		return func(context.Context, realtime.ConnectionIdentity) (bool, error) {
			return sessionID == notifiedSessionID && mayStill, nil
		}
	}
}

// deliversToSubscriber reports whether send reaches a subscribed user. The hub
// delivers in order, so a marker sent last shows that a notice was withheld.
func deliversToSubscriber(t *testing.T, userID string, send func(*realtime.Hub) error) bool {
	t.Helper()
	tickets := realtime.NewTicketService(hubAccess{})
	hub := realtime.NewHub(tickets, hubAccess{})
	server := httptest.NewServer(hub)
	defer server.Close()
	conn := subscribeToSession(t, tickets, server, userID)
	if err := send(hub); err != nil {
		t.Fatal(err)
	}
	topic, err := realtime.NewSessionTopic(notifiedSessionID)
	if err != nil {
		t.Fatal(err)
	}
	if err := hub.BroadcastAuthorized(context.Background(), topic, realtime.AuthorizedDelivery{
		Payload:   map[string]any{"type": "marker"},
		Authorize: func(context.Context, realtime.ConnectionIdentity) (bool, error) { return true, nil },
	}); err != nil {
		t.Fatal(err)
	}
	return readEventType(t, conn) == "notice"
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
	if err := conn.WriteJSON(map[string]any{"action": "subscribe", "topic": "session." + notifiedSessionID}); err != nil {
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
