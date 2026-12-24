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
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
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
	activeID, deletedID := testsupport.DeviceSession(t, pool, user.ID), testsupport.DeviceSession(t, pool, user.ID)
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
	notifier := notifications.NewNotifier(hub, realtimeSessionValidator(repo, auth.NewSessionService(24*time.Hour)))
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

// FR-063: a socket that was open before a password reset gets nothing once the
// person signs in again, and the new device's socket does.
func TestNotificationDelivery_SignInAfterPasswordResetSilencesTheOldSocket(t *testing.T) {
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
	user, _, err := repo.UpsertUserByFirebaseUID(ctx, "reset-socket-"+id, id+"@example.test")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _, _ = pool.Exec(ctx, "DELETE FROM users WHERE id = $1", user.ID) }()
	oldID, newID := testsupport.DeviceSession(t, pool, user.ID), uuid.NewString()
	if _, err := pool.Exec(ctx, "UPDATE user_sessions SET created_at = NOW() - INTERVAL '1 hour' WHERE session_id = $1", oldID); err != nil {
		t.Fatal(err)
	}

	tickets := realtime.NewTicketService(notificationTicketReader{})
	hub := realtime.NewHub(tickets, nil)
	server := httptest.NewServer(hub)
	defer server.Close()
	connect := func(sessionID string) *websocket.Conn {
		t.Helper()
		ticket, err := tickets.IssueForSession(ctx, user.ID, sessionID)
		if err != nil {
			t.Fatal(err)
		}
		conn, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(server.URL, "http")+"?token="+ticket.Token, nil)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { _ = conn.Close() })
		return conn
	}
	notifier := notifications.NewNotifier(hub, realtimeSessionValidator(repo, auth.NewSessionService(24*time.Hour)))
	expectHint := func(conn *websocket.Conn) {
		t.Helper()
		if err := notifier.NotifyReadState(ctx, user.ID, nil, 1); err != nil {
			t.Fatal(err)
		}
		_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
		if err := conn.ReadJSON(&map[string]any{}); err != nil {
			t.Fatalf("active socket did not receive the hint: %v", err)
		}
	}
	oldSocket := connect(oldID)
	expectHint(oldSocket)

	if _, _, err := repo.StartSession(ctx, auth.SignIn{
		FirebaseUID: user.FirebaseUID, AuthTime: time.Now(), TokensValidAfter: time.Now().Add(-time.Minute),
		Session: auth.Session{ID: newID, LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)},
	}); err != nil {
		t.Fatal(err)
	}
	expectHint(connect(newID))

	_ = oldSocket.SetReadDeadline(time.Now().Add(200 * time.Millisecond))
	var event map[string]any
	var netErr net.Error
	if err := oldSocket.ReadJSON(&event); !errors.As(err, &netErr) || !netErr.Timeout() {
		t.Fatalf("old socket read = %v, event = %v; want nothing", err, event)
	}
}

func TestRealtimeSessionValidator_AppliesTheRESTSessionRules(t *testing.T) {
	databaseURL := os.Getenv("DATABASE_URL")
	if databaseURL == "" {
		t.Skip("DATABASE_URL is not set")
	}
	ctx := context.Background()
	pool, err := pgxpool.New(ctx, databaseURL)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	repo := auth.NewSessionRepository(pool)
	id := uuid.NewString()
	user, _, err := repo.UpsertUserByFirebaseUID(ctx, "validator-test-"+id, id+"@example.test")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _, _ = pool.Exec(ctx, "DELETE FROM users WHERE id = $1", user.ID) }()

	now := time.Now()
	create := func(lastActivity, expires time.Time) string {
		t.Helper()
		sessionID := uuid.NewString()
		if _, _, err := repo.StartSession(ctx, auth.SignIn{
			FirebaseUID: user.FirebaseUID, Session: auth.Session{ID: sessionID, LastActivityAt: lastActivity, ExpiresAt: expires},
		}); err != nil {
			t.Fatal(err)
		}
		return sessionID
	}
	active := create(now, now.Add(time.Hour))
	revoked := create(now, now.Add(time.Hour))
	if err := repo.Revoke(ctx, revoked, now); err != nil {
		t.Fatal(err)
	}

	validate := realtimeSessionValidator(repo, auth.NewSessionService(24*time.Hour))
	tests := []struct {
		name, sessionID, userID string
		want                    bool
	}{
		{"active", active, user.ID, true},
		{"revoked", revoked, user.ID, false},
		{"expired", create(now.Add(-2*time.Hour), now.Add(-time.Hour)), user.ID, false},
		{"idle too long", create(now.Add(-25*time.Hour), now.Add(time.Hour)), user.ID, false},
		{"another user", active, uuid.NewString(), false},
		{"unknown", uuid.NewString(), user.ID, false},
		{"empty", "", user.ID, false},
		{"malformed", active + "\u00a0", user.ID, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := validate(ctx, tt.sessionID, tt.userID)
			if err != nil {
				t.Fatalf("validate = %v; an error would stop delivery to everyone", err)
			}
			if got != tt.want {
				t.Fatalf("valid = %v, want %v", got, tt.want)
			}
		})
	}
}
