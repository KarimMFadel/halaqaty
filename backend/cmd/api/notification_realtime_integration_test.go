//go:build integration

package main

import (
	"context"
	"errors"
	"net"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/google/uuid"
	"github.com/gorilla/websocket"
	"github.com/jackc/pgx/v5/pgxpool"
)

type notificationTicketReader struct{}

func (notificationTicketReader) ListCircleIDs(context.Context, string) ([]string, error) {
	return nil, nil
}

func TestNotificationDeliveryDeletedSessionDoesNotBlockActiveSession(t *testing.T) {
	ctx := context.Background()
	databaseURL := os.Getenv("DATABASE_URL")
	if databaseURL == "" {
		t.Skip("DATABASE_URL is not set")
	}
	pool, err := pgxpool.New(ctx, databaseURL)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	repo := auth.NewSessionRepository(pool)
	id := uuid.NewString()
	user, _, err := repo.UpsertUserByFirebaseUID(ctx, "notice-test-"+id, id+"@example.test")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _, _ = pool.Exec(ctx, "DELETE FROM users WHERE id = $1", user.ID) }()
	activeID, deletedID := uuid.NewString(), uuid.NewString()
	for _, sessionID := range []string{activeID, deletedID} {
		err := repo.CreateSession(ctx, auth.Session{ID: sessionID, UserID: user.ID, LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)})
		if err != nil {
			t.Fatal(err)
		}
	}
	tickets := realtime.NewTicketService(notificationTicketReader{})
	hub := realtime.NewHub(tickets, nil)
	server := httptest.NewServer(hub)
	defer server.Close()
	connect := func(sessionID string) *websocket.Conn {
		ticket, err := tickets.IssueForSession(ctx, user.ID, sessionID)
		if err != nil {
			t.Fatal(err)
		}
		conn, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(server.URL, "http")+"?token="+ticket.Token, nil)
		if err != nil {
			t.Fatal(err)
		}
		return conn
	}
	active := connect(activeID)
	defer func() { _ = active.Close() }()
	deleted := connect(deletedID)
	defer func() { _ = deleted.Close() }()
	if _, err := pool.Exec(ctx, "DELETE FROM user_sessions WHERE session_id = $1", deletedID); err != nil {
		t.Fatal(err)
	}
	notifier := notifications.NewNotifier(hub, notificationSessionValidator(repo))
	if err := notifier.NotifyReadState(ctx, user.ID, nil, 4); err != nil {
		t.Fatalf("deleted session blocked delivery: %v", err)
	}
	_ = active.SetReadDeadline(time.Now().Add(2 * time.Second))
	var event map[string]any
	if err := active.ReadJSON(&event); err != nil {
		t.Fatalf("active socket did not receive hint: %v", err)
	}
	if event["type"] != realtime.EventNotificationUpdated {
		t.Fatalf("unexpected event: %v", event)
	}
	_ = deleted.SetReadDeadline(time.Now().Add(200 * time.Millisecond))
	err = deleted.ReadJSON(&event)
	var netErr net.Error
	if !errors.As(err, &netErr) || !netErr.Timeout() {
		t.Fatalf("deleted socket read = %v, event = %v; want timeout", err, event)
	}
}
