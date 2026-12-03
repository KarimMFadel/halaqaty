//go:build integration

package queue

import (
	"context"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/google/uuid"
)

func TestCorruptRecipientReplayDoesNotCreateReplacementHistory(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	_, file, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("locate integration test")
	}
	migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", "000021_notification_system.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := f.repo.pool.Exec(ctx, string(migration)); err != nil {
		t.Fatal(err)
	}
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	var parent, recipient string
	if err := f.repo.pool.QueryRow(ctx, `SELECT parent_event_id::text,recipient_id::text FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon' AND invalidated_at IS NULL`).Scan(&parent, &recipient); err != nil {
		t.Fatal(err)
	}
	events, err := f.repo.ClaimDueOutboxEvents(ctx, 10)
	if err != nil {
		t.Fatal(err)
	}
	var event OutboxEvent
	for _, candidate := range events {
		if candidate.EventID == parent {
			event = candidate
			break
		}
	}
	if event.EventID == "" {
		t.Fatal("prompt parent was not claimed")
	}
	notices := notifications.NewRepository(f.repo.pool)
	projector := NewRealtimeOutboxProjector(f.repo, realtime.NewHub(nil, nil), notices)
	if err := projector.ProjectAndDeliver(ctx, event); err != nil {
		t.Fatal(err)
	}
	var id uuid.UUID
	if err := f.repo.pool.QueryRow(ctx, `SELECT id FROM notifications WHERE user_id=$1::uuid AND type='queue_next_soon'`, recipient).Scan(&id); err != nil {
		t.Fatal(err)
	}
	if _, err := notices.MarkRead(ctx, recipient, id); err != nil {
		t.Fatal(err)
	}
	var before time.Time
	if err := f.repo.pool.QueryRow(ctx, `SELECT read_at FROM notifications WHERE id=$1`, id).Scan(&before); err != nil {
		t.Fatal(err)
	}
	if err := f.repo.pool.QueryRow(ctx, `UPDATE queue_event_outbox SET event_metadata=jsonb_set(event_metadata,'{prompt_occurrences,0,recipient_id}',to_jsonb($2::text)) WHERE event_id=$1::uuid RETURNING event_metadata`, parent, f.teacher).Scan(&event.EventMetadata); err != nil {
		t.Fatal(err)
	}
	if err := projector.ProjectAndDeliver(ctx, event); err != nil {
		t.Fatal(err)
	}
	var count int
	var after time.Time
	if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FROM notifications`).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if err := f.repo.pool.QueryRow(ctx, `SELECT read_at FROM notifications WHERE id=$1`, id).Scan(&after); err != nil {
		t.Fatal(err)
	}
	if count != 1 || !after.Equal(before) {
		t.Fatalf("replay history count=%d read_at=%v want=%v", count, after, before)
	}
}
