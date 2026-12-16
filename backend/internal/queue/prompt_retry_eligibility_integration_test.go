//go:build integration

package queue

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

type transientQueueRetrySender struct{ sends int }

func (s *transientQueueRetrySender) Send(context.Context, notifications.PushMessage) error {
	s.sends++
	return errors.New("temporary provider failure")
}

func TestQueueRetrySuppressesOccurrenceInvalidatedDuringBackoff(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	_, file, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("locate integration test")
	}
	for _, name := range []string{"000020_schedule_calendar_attendance.up.sql", "000021_notification_system.up.sql"} {
		migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", name))
		if err != nil {
			t.Fatal(err)
		}
		if _, err := f.repo.pool.Exec(ctx, string(migration)); err != nil {
			t.Fatal(err)
		}
	}
	turns := NewTurnService(f.repo)
	if _, err := turns.Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	occurrence, recipient := activePrompt(t, f.repo, f.round.ID)
	fact, err := f.repo.ResolvePromptOccurrence(ctx, occurrence)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := f.repo.pool.Exec(ctx, `INSERT INTO device_tokens(user_id,token,platform) VALUES ($1::uuid,$2,'android')`, recipient, uuid.NewString()); err != nil {
		t.Fatal(err)
	}
	notices := notifications.NewRepository(f.repo.pool)
	disableQueuePromptQuietHours(t, ctx, notices, recipient)
	events, err := f.repo.ClaimDueOutboxEvents(ctx, 10)
	if err != nil {
		t.Fatal(err)
	}
	topic, err := realtime.NewSessionTopic(f.session)
	if err != nil {
		t.Fatal(err)
	}
	projector := NewRealtimeOutboxProjector(f.repo, realtime.NewHub(nil, nil), notices)
	for _, event := range events {
		if err := projector.deliverCapturedPrompts(ctx, topic, event); err != nil {
			t.Fatal(err)
		}
	}
	var id uuid.UUID
	if err := f.repo.pool.QueryRow(ctx, `SELECT id FROM notifications WHERE user_id=$1::uuid AND source_event_id=$2`, recipient, occurrence).Scan(&id); err != nil {
		t.Fatal(err)
	}
	if _, err := notices.MarkRead(ctx, recipient, id); err != nil {
		t.Fatal(err)
	}
	var readAt time.Time
	if err := f.repo.pool.QueryRow(ctx, `SELECT read_at FROM notifications WHERE id=$1`, id).Scan(&readAt); err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC().Add(time.Second)
	sender := &transientQueueRetrySender{}
	dispatcher := notifications.NewDispatcher(notices, sender, auth.NewSessionRepository(f.repo.pool), nil, func() time.Time { return now }, func(d time.Duration) time.Duration { return d })
	dispatcher.EligibilityRecheck = func(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
		return f.repo.PromptOccurrenceEligible(ctx, intent.SourceEventID, intent.UserID.String(), intent.SourceRef.ID.String(), "queue.next_soon")
	}
	if err := dispatcher.DispatchDue(ctx, 10); err != nil {
		t.Fatal(err)
	}
	var deviceState string
	var attempts int
	if err := f.repo.pool.QueryRow(ctx, `SELECT state, attempt_count FROM notification_device_attempts WHERE notification_id=$1`, id).Scan(&deviceState, &attempts); err != nil {
		t.Fatal(err)
	}
	if sender.sends != 1 || deviceState != "pending" || attempts != 1 {
		t.Fatalf("first attempt: sends=%d state=%s attempts=%d", sender.sends, deviceState, attempts)
	}
	var version int64
	if err := f.repo.pool.QueryRow(ctx, `SELECT version FROM recitation_queue_entries WHERE id=$1::uuid`, fact.QueueEntryID).Scan(&version); err != nil {
		t.Fatal(err)
	}
	if _, err := turns.Skip(ctx, fact.QueueEntryID, version, f.teacher); err != nil {
		t.Fatal(err)
	}
	invalidated, err := f.repo.ResolvePromptOccurrence(ctx, occurrence)
	if err != nil || invalidated.InvalidatedAt == nil {
		t.Fatalf("source not invalidated: %+v err=%v", invalidated, err)
	}
	now = now.Add(5 * time.Second)
	if err := dispatcher.DispatchDue(ctx, 10); err != nil {
		t.Fatal(err)
	}
	var state, source, refType, refID string
	var after time.Time
	if err := f.repo.pool.QueryRow(ctx, `SELECT delivery_state, read_at, source_event_id, source_ref_type, source_ref_id::text FROM notifications WHERE id=$1`, id).Scan(&state, &after, &source, &refType, &refID); err != nil {
		t.Fatal(err)
	}
	if sender.sends != 1 || state != "expired" || !after.Equal(readAt) || source != occurrence || refType != "session" || refID != f.session {
		t.Fatalf("retry: sends=%d state=%s read=%v want=%v source=%s ref=%s/%s", sender.sends, state, after, readAt, source, refType, refID)
	}
}
