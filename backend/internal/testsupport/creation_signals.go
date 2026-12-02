//go:build integration

package testsupport

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type CreationSignalProbe struct {
	conn *pgx.Conn
	pool *pgxpool.Pool
}

func StartCreationSignalProbe(t *testing.T, pool *pgxpool.Pool, repo *notifications.Repository) *CreationSignalProbe {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	conn, err := pgx.ConnectConfig(ctx, pool.Config().ConnConfig.Copy())
	if err != nil {
		cancel()
		t.Fatal(err)
	}
	if _, err := conn.Exec(ctx, "LISTEN notification_created"); err != nil {
		_ = conn.Close(ctx)
		cancel()
		t.Fatal(err)
	}
	bridge := notifications.NewCreationSignals(pool, notifications.NewNotifier(nil, nil))
	repo.SetCreationSignals(bridge)
	done := make(chan struct{})
	go func() { defer close(done); bridge.Run(ctx) }()
	t.Cleanup(func() {
		cancel()
		<-done
		if err := conn.Close(context.Background()); err != nil {
			t.Errorf("close listener: %v", err)
		}
	})
	return &CreationSignalProbe{conn: conn, pool: pool}
}
func (p *CreationSignalProbe) Expect(t *testing.T, userID, notificationID string) {
	t.Helper()
	user, id := p.Next(t)
	if user != userID || id != notificationID {
		t.Fatalf("signal=%s:%s, want recipient %s and notification %s", user, id, userID, notificationID)
	}
}
func (p *CreationSignalProbe) Next(t *testing.T) (string, string) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	user, id, err := p.next(ctx)
	if err != nil {
		t.Fatalf("wait for creation signal: %v", err)
	}
	return user, id
}
func (p *CreationSignalProbe) ExpectNone(t *testing.T) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 200*time.Millisecond)
	defer cancel()
	user, id, err := p.next(ctx)
	if !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("unexpected signal=%s:%s error=%v", user, id, err)
	}
}

func (p *CreationSignalProbe) next(ctx context.Context) (string, string, error) {
	for {
		event, err := p.conn.WaitForNotification(ctx)
		if err != nil {
			return "", "", err
		}
		parts := strings.Split(event.Payload, ":")
		if len(parts) != 2 {
			continue
		}
		if _, err := uuid.Parse(parts[0]); err != nil {
			continue
		}
		var owned bool
		if err := p.pool.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM users WHERE id=$1)", parts[0]).Scan(&owned); err != nil {
			return "", "", err
		}
		if owned {
			return parts[0], parts[1], nil
		}
	}
}
