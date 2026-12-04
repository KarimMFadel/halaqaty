//go:build integration

package notifications_test

import (
	"context"
	"errors"
	"os"
	"sync"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

type creationEventSender struct {
	userID     string
	deliveries chan realtime.AuthorizedDelivery
}

func (s *creationEventSender) SendToUsers(ctx context.Context, userIDs []string, d realtime.AuthorizedDelivery) error {
	if len(userIDs) != 1 || userIDs[0] != s.userID {
		return nil
	}
	select {
	case <-ctx.Done():
		return ctx.Err()
	case s.deliveries <- d:
		return nil
	default:
		return errors.New("creation test delivery channel full")
	}
}

func TestCreationEventSenderIgnoresOtherUsersAndDoesNotBlock(t *testing.T) {
	sender := &creationEventSender{userID: uuid.NewString(), deliveries: make(chan realtime.AuthorizedDelivery, 1)}
	if err := sender.SendToUsers(context.Background(), []string{uuid.NewString()}, realtime.AuthorizedDelivery{}); err != nil {
		t.Fatal(err)
	}
	if len(sender.deliveries) != 0 {
		t.Fatal("received another user's event")
	}
	if err := sender.SendToUsers(context.Background(), []string{sender.userID}, realtime.AuthorizedDelivery{}); err != nil {
		t.Fatal(err)
	}
	if err := sender.SendToUsers(context.Background(), []string{sender.userID}, realtime.AuthorizedDelivery{}); err == nil {
		t.Fatal("full channel unexpectedly accepted event")
	}
}

func TestCommittedCreationReachesBothInstances(t *testing.T) {
	url := os.Getenv("DATABASE_URL")
	if url == "" {
		t.Skip("DATABASE_URL is not set")
	}
	ctx, cancel := context.WithCancel(context.Background())
	config, err := pgxpool.ParseConfig(url)
	if err != nil {
		cancel()
		t.Fatal(err)
	}
	applicationName := "creation-signal-test-" + uuid.NewString()
	config.ConnConfig.RuntimeParams["application_name"] = applicationName
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		cancel()
		t.Fatal(err)
	}
	var listeners sync.WaitGroup
	var user uuid.UUID
	t.Cleanup(func() {
		cancel()
		listeners.Wait()
		if user != uuid.Nil {
			if _, err := pool.Exec(context.Background(), "DELETE FROM users WHERE id=$1", user); err != nil {
				t.Errorf("delete test user: %v", err)
			}
		}
		pool.Close()
	})
	user = createNotificationTestUser(t, ctx, pool)
	if _, err := pool.Exec(ctx, "INSERT INTO notification_preferences (user_id, notification_type, enabled) VALUES ($1, 'group_message', false)", user); err != nil {
		t.Fatal(err)
	}
	repo := notifications.NewRepository(pool)
	senders := []*creationEventSender{{userID: user.String(), deliveries: make(chan realtime.AuthorizedDelivery, 4)}, {userID: user.String(), deliveries: make(chan realtime.AuthorizedDelivery, 4)}}
	bridges := make([]*notifications.CreationSignals, 2)
	for i, sender := range senders {
		bridges[i] = notifications.NewCreationSignals(pool, notifications.NewNotifier(sender, func(context.Context, string, string) (bool, error) { return true, nil }))
		listeners.Add(1)
		go func(bridge *notifications.CreationSignals) { defer listeners.Done(); bridge.Run(ctx) }(bridges[i])
	}
	repo.SetCreationSignals(bridges[0])
	deadline := time.Now().Add(5 * time.Second)
	for {
		var n int
		if err := pool.QueryRow(ctx, "SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND application_name=$1 AND query='LISTEN notification_created'", applicationName).Scan(&n); err != nil {
			t.Fatal(err)
		}
		if n >= 2 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("listeners did not start")
		}
		time.Sleep(20 * time.Millisecond)
	}
	input := notifications.CreateInput{RecipientID: user, Type: notifications.EventGroupMessage, SourceEventID: uuid.NewString(), SourceRef: notifications.SourceRef{Type: notifications.SourceMessage, ID: uuid.New()}, Title: "title", Body: "body", PushExpiresAt: time.Now().Add(time.Hour)}
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	tx = repo.WrapCreationTx(tx)
	id, inserted, err := notifications.CreateInTx(ctx, tx, input)
	if err != nil || !inserted {
		t.Fatalf("create inserted=%t err=%v", inserted, err)
	}
	for _, s := range senders {
		select {
		case <-s.deliveries:
			t.Fatal("signal before commit")
		default:
		}
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	for _, s := range senders {
		select {
		case d := <-s.deliveries:
			p := d.Payload.(map[string]any)["payload"].(map[string]any)
			if p["notification_id"] != id.String() || p["unread_count"] != int64(1) {
				t.Fatalf("payload=%v", p)
			}
			ok, err := d.Authorize(ctx, realtime.ConnectionIdentity{UserID: user.String(), SessionID: "active"})
			if err != nil || !ok {
				t.Fatalf("authorize=%t err=%v", ok, err)
			}
			ok, err = d.Authorize(ctx, realtime.ConnectionIdentity{UserID: user.String()})
			if err != nil || ok {
				t.Fatalf("missing session authorized=%t err=%v", ok, err)
			}
		case <-time.After(5 * time.Second):
			t.Fatal("missing creation delivery")
		}
	}
	if _, inserted, err := repo.Create(ctx, input); err != nil || inserted {
		t.Fatalf("replay inserted=%t err=%v", inserted, err)
	}
	input.SourceEventID = uuid.NewString()
	tx, err = pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	tx = repo.WrapCreationTx(tx)
	if _, _, err := notifications.CreateInTx(ctx, tx, input); err != nil {
		t.Fatal(err)
	}
	if err := tx.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	for _, s := range senders {
		select {
		case <-s.deliveries:
			t.Fatal("replay or rollback delivered")
		case <-time.After(250 * time.Millisecond):
		}
	}
	var disconnectedAt time.Time
	if err := pool.QueryRow(ctx, "SELECT clock_timestamp()").Scan(&disconnectedAt); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname=current_database() AND application_name=$1 AND query='LISTEN notification_created'", applicationName); err != nil {
		t.Fatal(err)
	}
	deadline = time.Now().Add(5 * time.Second)
	for {
		var count int
		if err := pool.QueryRow(ctx, "SELECT count(*) FROM pg_stat_activity WHERE datname=current_database() AND application_name=$1 AND query='LISTEN notification_created' AND backend_start > $2", applicationName, disconnectedAt).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count >= 2 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("listeners did not reconnect")
		}
		time.Sleep(20 * time.Millisecond)
	}
	input.SourceEventID = uuid.NewString()
	if _, inserted, err := repo.Create(ctx, input); err != nil || !inserted {
		t.Fatalf("create after reconnect inserted=%t err=%v", inserted, err)
	}
	for _, sender := range senders {
		select {
		case <-sender.deliveries:
		case <-time.After(5 * time.Second):
			t.Fatal("missing delivery after reconnect")
		}
	}
}
