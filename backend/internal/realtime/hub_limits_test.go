package realtime

import (
	"context"
	"net/http/httptest"
	"testing"

	"github.com/gorilla/websocket"
)

func TestHub_DefaultLimitsAreThreeAndThirty(t *testing.T) {
	t.Parallel()
	hub := NewHub(nil, nil)
	if hub.maxConnections != 3 || hub.maxMessages != 30 {
		t.Fatalf("defaults = %d connections, %d messages; want 3 and 30", hub.maxConnections, hub.maxMessages)
	}
}

func TestHub_SetLimitsKeepsDefaultsForNonPositiveValues(t *testing.T) {
	t.Parallel()
	hub := NewHub(nil, nil)
	hub.SetLimits(0, -1)
	if hub.maxConnections != 3 || hub.maxMessages != 30 {
		t.Fatalf("limits = %d, %d; want defaults 3 and 30", hub.maxConnections, hub.maxMessages)
	}
}

func TestHub_SetLimitsAppliesConnectionLimit(t *testing.T) {
	t.Parallel()
	tickets := NewTicketService(hubTicketReader{circleID: "11111111-1111-1111-1111-111111111111"})
	hub := NewHub(tickets, hubSessionAuthorizer{})
	hub.SetLimits(1, 30)
	server := httptest.NewServer(hub)
	defer server.Close()
	ticket, _ := tickets.Issue(context.Background(), "user-1")
	conn := dialHub(t, server, ticket.Token)
	defer func() { _ = conn.Close() }()
	answerPings(conn)

	url := "ws" + server.URL[len("http"):]
	_, response, err := websocket.DefaultDialer.Dial(url+"?token="+ticket.Token, nil)
	if err == nil || response == nil || response.StatusCode != 429 {
		t.Fatalf("second connection = err %v status %v, want 429", err, responseStatus(response))
	}
}

func TestHub_SetLimitsAppliesMessageLimit(t *testing.T) {
	t.Parallel()
	tickets := NewTicketService(hubTicketReader{circleID: "11111111-1111-1111-1111-111111111111"})
	hub := NewHub(tickets, hubSessionAuthorizer{})
	hub.SetLimits(3, 2)
	server := httptest.NewServer(hub)
	defer server.Close()
	ticket, _ := tickets.Issue(context.Background(), "user-1")
	conn := dialHub(t, server, ticket.Token)
	defer func() { _ = conn.Close() }()

	for i := 0; i < 2; i++ {
		writeHub(t, conn, map[string]any{"type": "ping"})
		if got := readHub(t, conn); got["type"] != "pong" {
			t.Fatalf("message %d response = %v", i+1, got)
		}
	}
	writeHub(t, conn, map[string]any{"type": "ping"})
	got := readHub(t, conn)
	payload, _ := got["payload"].(map[string]any)
	if got["type"] != "error" || payload["code"] != "RATE_LIMITED" {
		t.Fatalf("third message = %v, want rate-limit error", got)
	}
}
