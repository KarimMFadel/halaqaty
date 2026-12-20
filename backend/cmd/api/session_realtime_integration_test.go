//go:build integration

package main

import (
	"context"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// The production wiring must recheck recipients of a raised hand: a student
// removed from the circle keeps an open socket but gets nothing.
func TestSessionRealtime_ProductionWiringRechecksHandRecipients(t *testing.T) {
	ctx := context.Background()
	env := newQueueAuditEnv(t)
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := env.pool.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	users := []string{auditManagerID, auditStudentID, auditWaitingStudentID}
	exec(`INSERT INTO session_participant_presence (session_id, user_id, first_joined_at, last_joined_at, is_currently_present)
		SELECT $1, unnest($2::uuid[]), NOW(), NOW(), TRUE`, auditSessionID, users)
	exec(`UPDATE sessions SET participant_count = 3 WHERE id = $1`, auditSessionID)

	service, err := sessions.NewServiceWithRoomKey(sessions.NewSessionRepository(env.pool), nil, rbac.NewRepository(env.pool), []byte("wiring-room-key-01234567890123456789"))
	if err != nil {
		t.Fatal(err)
	}
	tickets := realtime.NewTicketService(notificationTicketReader{})
	hub := realtime.NewHub(tickets, service)
	wireSessionRealtime(hub, service, queue.NewRealtimeOutboxProjector(queue.NewQueueRepository(env.pool), hub))
	server := httptest.NewServer(hub)
	defer server.Close()

	conns := map[string]*websocket.Conn{}
	for _, userID := range users {
		deviceID := uuid.NewString()
		exec(`INSERT INTO user_sessions (session_id, user_id, last_activity_at, expires_at) VALUES ($1, $2, NOW(), NOW() + INTERVAL '1 hour')`, deviceID, userID)
		ticket, err := tickets.IssueForSession(ctx, userID, deviceID)
		if err != nil {
			t.Fatal(err)
		}
		conn, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(server.URL, "http")+"?token="+ticket.Token, nil)
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = conn.Close() }()
		if err := conn.WriteJSON(map[string]any{"action": "subscribe", "topic": "session." + auditSessionID}); err != nil {
			t.Fatal(err)
		}
		// Subscribing confirms the topic and then sends the session snapshot.
		for _, want := range []string{"subscribed", "session.snapshot"} {
			if got := readEventType(t, conn); got != want {
				t.Fatalf("after subscribe got %q, want %q", got, want)
			}
		}
		conns[userID] = conn
	}

	exec(`DELETE FROM circle_members WHERE circle_id = $1 AND user_id = $2`, auditCircleID, auditStudentID)
	if err := conns[auditWaitingStudentID].WriteJSON(map[string]any{"type": "cmd.raise_hand", "payload": map[string]any{"session_id": auditSessionID}}); err != nil {
		t.Fatal(err)
	}
	for _, userID := range []string{auditWaitingStudentID, auditManagerID} {
		if got := readEventType(t, conns[userID]); got != "session.hand_raised" {
			t.Fatalf("current member got %q, want session.hand_raised", got)
		}
	}
	// The event is already out, so a pong first proves that it was withheld.
	if err := conns[auditStudentID].WriteJSON(map[string]any{"type": "ping"}); err != nil {
		t.Fatal(err)
	}
	if got := readEventType(t, conns[auditStudentID]); got != "pong" {
		t.Fatalf("removed student got %q, want only the pong", got)
	}
}

func readEventType(t *testing.T, conn *websocket.Conn) string {
	t.Helper()
	if err := conn.SetReadDeadline(time.Now().Add(5 * time.Second)); err != nil {
		t.Fatal(err)
	}
	var event map[string]any
	if err := conn.ReadJSON(&event); err != nil {
		t.Fatalf("read event: %v", err)
	}
	eventType, _ := event["type"].(string)
	return eventType
}
