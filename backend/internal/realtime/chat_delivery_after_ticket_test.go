package realtime_test

import (
	"context"
	"errors"
	"maps"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

// liveAccess is what the delivery checks read. Everyone starts with full
// access; each test takes one part of it away while the connection stays open.
type liveAccess struct {
	circleID                                                        string
	revoked, removed, rejoined, archived, blocked, relationshipGone atomic.Bool
}

func (a *liveAccess) ListCircleIDs(context.Context, string) ([]string, error) {
	return []string{a.circleID}, nil
}
func (a *liveAccess) IsMember(context.Context, string, string) (bool, error) {
	return !a.removed.Load(), nil
}
func (a *liveAccess) FindCircleByID(context.Context, string) (rbac.Circle, error) {
	return rbac.Circle{ID: a.circleID, IsArchived: a.archived.Load()}, nil
}
func (a *liveAccess) MembershipStartedAt(context.Context, string, string) (time.Time, error) {
	if a.rejoined.Load() {
		return time.Now().Add(time.Hour), nil
	}
	return time.Time{}, nil
}

// A realtime ticket opens a connection and lives 60 seconds; the connection
// lives much longer. Chat must keep reaching it for as long as the backend
// session is valid, and must stop once any part of the access is gone (F-004 FR-010).
func TestChatDelivery_ContinuesAfterTheHandshakeTicketExpires(t *testing.T) {
	sender, recipient, circleID := uuid.New(), uuid.New(), uuid.New()
	circleMessage := chat.Message{ID: uuid.New(), SenderID: sender, CircleID: &circleID, Type: chat.MessageTypeText, Content: "text", SentAt: time.Now()}
	directMessage := circleMessage
	directMessage.CircleID, directMessage.DMRecipientID = nil, &recipient

	revoke := func(a *liveAccess) { a.revoked.Store(true) }
	remove := func(a *liveAccess) { a.removed.Store(true) }
	rejoin := func(a *liveAccess) { a.rejoined.Store(true) }
	archive := func(a *liveAccess) { a.archived.Store(true) }
	block := func(a *liveAccess) { a.blocked.Store(true) }
	endRelationship := func(a *liveAccess) { a.relationshipGone.Store(true) }
	circleStops := map[string]func(*liveAccess){"session revoked": revoke, "member removed": remove, "circle archived": archive, "sender blocked": block}
	messageStops := maps.Clone(circleStops)
	messageStops["joined after the message"] = rejoin
	directStops := map[string]func(*liveAccess){"session revoked": revoke, "relationship gone": endRelationship}

	deletedAt := time.Now()
	deletedDirect := directMessage
	deletedDirect.DeletedAt = &deletedAt
	ownDirect := directMessage
	ownDirect.SenderID, ownDirect.DMRecipientID = recipient, &sender

	tests := map[string]struct {
		want    string
		stops   map[string]func(*liveAccess)
		deliver func(*chat.RealtimeProjector, realtime.ConnectionIdentity) error
	}{
		"circle message": {want: realtime.EventChatMessage, stops: messageStops, deliver: func(p *chat.RealtimeProjector, _ realtime.ConnectionIdentity) error {
			return p.ProjectMessage(context.Background(), chat.OutboxEvent{EventID: uuid.New(), EventType: realtime.EventChatMessage}, circleMessage)
		}},
		"direct message": {want: realtime.EventChatMessage, stops: directStops, deliver: func(p *chat.RealtimeProjector, _ realtime.ConnectionIdentity) error {
			return p.ProjectMessage(context.Background(), chat.OutboxEvent{EventID: uuid.New(), EventType: realtime.EventChatMessage}, directMessage)
		}},
		"direct message deleted": {want: realtime.EventChatMessageDeleted, stops: directStops, deliver: func(p *chat.RealtimeProjector, _ realtime.ConnectionIdentity) error {
			return p.ProjectMessage(context.Background(), chat.OutboxEvent{EventID: uuid.New(), EventType: realtime.EventChatMessageDeleted}, deletedDirect)
		}},
		"direct message read": {want: realtime.EventChatMessageRead, stops: directStops, deliver: func(p *chat.RealtimeProjector, _ realtime.ConnectionIdentity) error {
			return p.ProjectMessage(context.Background(), chat.OutboxEvent{EventID: uuid.New(), EventType: realtime.EventChatMessageRead, RecipientID: &sender}, ownDirect)
		}},
		"circle typing": {want: realtime.EventChatTyping, stops: circleStops, deliver: func(p *chat.RealtimeProjector, from realtime.ConnectionIdentity) error {
			return chat.NewTypingCommandHandler(p)(context.Background(), realtime.ChatCommand{Connection: from, RequestID: uuid.NewString(),
				Payload: map[string]any{"circle_id": circleID.String(), "is_typing": true}})
		}},
	}
	for name, tt := range tests {
		for stopName, stop := range tt.stops {
			t.Run(name+"/"+stopName, func(t *testing.T) {
				access := &liveAccess{circleID: circleID.String()}
				projector, conn, expireTicket := connectRecipient(t, access, recipient)
				from := realtime.ConnectionIdentity{UserID: sender.String(), SessionID: "sender-session"}

				expireTicket()
				if err := tt.deliver(projector, from); err != nil {
					t.Fatalf("deliver after the ticket expired: %v", err)
				}
				readType(t, conn, tt.want)

				stop(access)
				// A typing sender who lost access too is refused outright.
				if err := tt.deliver(projector, from); err != nil && !errors.Is(err, chat.ErrCircleNotVisible) {
					t.Fatalf("deliver after the access ended: %v", err)
				}
				_ = conn.SetReadDeadline(time.Now().Add(150 * time.Millisecond))
				if _, _, err := conn.ReadMessage(); err == nil {
					t.Fatal("a connection without access received a chat event")
				}
			})
		}
	}
}

// connectRecipient opens the recipient's connection, subscribed to the circle,
// and returns a function that moves the clock past its ticket.
func connectRecipient(t *testing.T, access *liveAccess, recipient uuid.UUID) (*chat.RealtimeProjector, *websocket.Conn, func()) {
	t.Helper()
	var offset atomic.Int64
	tickets := realtime.NewTicketService(access)
	realtime.SetTicketClock(tickets, func() time.Time { return time.Now().Add(time.Duration(offset.Load())) })
	hub := realtime.NewHub(tickets, nil)
	server := httptest.NewServer(hub)
	t.Cleanup(server.Close)
	projector := chat.NewRealtimeProjector(access, hub, func(_ context.Context, sessionID, _ string) (bool, error) {
		return sessionID == "sender-session" || (sessionID == "recipient-session" && !access.revoked.Load()), nil
	})
	projector.SetDMEligibilityChecker(func(context.Context, uuid.UUID, uuid.UUID) (bool, error) {
		return !access.relationshipGone.Load(), nil
	})
	projector.SetReadBatchLoader(func(_ context.Context, message, reader uuid.UUID) ([]chat.MessageRead, error) {
		return []chat.MessageRead{{MessageID: message, UserID: &reader, ReadAt: time.Now()}}, nil
	})
	projector.SetBlockChecker(func(context.Context, uuid.UUID, uuid.UUID) (bool, error) { return access.blocked.Load(), nil })

	ticket, err := tickets.IssueForSession(context.Background(), recipient.String(), "recipient-session")
	if err != nil {
		t.Fatalf("issue ticket: %v", err)
	}
	conn, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(server.URL, "http")+"?token="+ticket.Token, nil)
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	t.Cleanup(func() { _ = conn.Close() })
	if err := conn.WriteJSON(map[string]any{"action": "subscribe", "topic": "circle." + access.circleID}); err != nil {
		t.Fatalf("subscribe: %v", err)
	}
	readType(t, conn, "subscribed")
	return projector, conn, func() { offset.Store(int64(realtime.TicketTTL + time.Second)) }
}

func readType(t *testing.T, conn *websocket.Conn, want string) {
	t.Helper()
	_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
	var got map[string]any
	if err := conn.ReadJSON(&got); err != nil {
		t.Fatalf("read %s: %v", want, err)
	}
	if got["type"] != want {
		t.Fatalf("event = %v, want %s", got, want)
	}
}
