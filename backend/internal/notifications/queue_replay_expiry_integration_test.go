//go:build integration

package notifications_test

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
)

func TestQueueReplayPreservesOriginalExpiry(t *testing.T) {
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
	userID := createNotificationTestUser(t, ctx, pool)
	defer func() { _, _ = pool.Exec(ctx, "DELETE FROM users WHERE id = $1", userID) }()
	var now time.Time
	if err := pool.QueryRow(ctx, "SELECT NOW()").Scan(&now); err != nil {
		t.Fatal(err)
	}
	repo := notifications.NewRepository(pool)
	for _, tc := range []struct {
		name      string
		sourceAt  time.Time
		wantState string
	}{
		{"before ceiling", now.Add(-23 * time.Hour), "pending_no_device"},
		{"after ceiling", now.Add(-25 * time.Hour), "expired"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			input := notifications.CreateInput{RecipientID: userID, Type: notifications.EventQueueNextSoon, SourceEventID: uuid.NewString(), SourceRef: notifications.SourceRef{Type: notifications.SourceSession, ID: uuid.New()}, Title: "title", Body: "body", CreatedAt: &tc.sourceAt, PushExpiresAt: tc.sourceAt.Add(24 * time.Hour)}
			id, inserted, err := repo.Create(ctx, input)
			if err != nil || !inserted {
				t.Fatalf("create: inserted=%v err=%v", inserted, err)
			}
			// A later replay must not replace the original source time or expiry.
			input.CreatedAt = &now
			input.PushExpiresAt = now.Add(24 * time.Hour)
			replayID, inserted, err := repo.Create(ctx, input)
			if err != nil || inserted || replayID != id {
				t.Fatalf("replay: id=%v inserted=%v err=%v", replayID, inserted, err)
			}
			var created, expires time.Time
			var state string
			if err := pool.QueryRow(ctx, "SELECT created_at, push_expires_at, delivery_state FROM notifications WHERE id=$1", id).Scan(&created, &expires, &state); err != nil {
				t.Fatal(err)
			}
			if !created.Equal(tc.sourceAt) || !expires.Equal(tc.sourceAt.Add(24*time.Hour)) || state != tc.wantState {
				t.Fatalf("created=%v expires=%v state=%s; want source=%v expiry=%v state=%s", created, expires, state, tc.sourceAt, tc.sourceAt.Add(24*time.Hour), tc.wantState)
			}
		})
	}
}
