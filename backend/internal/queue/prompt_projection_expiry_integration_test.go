//go:build integration

package queue

import (
	"context"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

type deadlinePushSender struct{ sends int }

func (s *deadlinePushSender) Send(_ context.Context, _ notifications.PushMessage) error {
	s.sends++
	return nil
}

func TestQueuePromptProjectionReplayKeepsSourceDeadline(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	repo := newQueueRepository(t)
	_, file, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("locate migration")
	}
	migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", "000021_notification_system.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, string(migration)); err != nil {
		t.Fatal(err)
	}
	teacher := qSeedUser(t, repo, "expiry-teacher")
	first := qSeedUser(t, repo, "expiry-first")
	second := qSeedUser(t, repo, "expiry-second")
	circle := qSeedCircle(t, repo, teacher)
	qSeedMember(t, repo, circle, teacher, "teacher", time.Now().UTC())
	for _, student := range []string{first, second} {
		qSeedMember(t, repo, circle, student, "student", time.Now().UTC())
	}
	session := qInsertSession(t, repo, circle, teacher, "managers_and_student")
	if _, err := repo.pool.Exec(ctx, `UPDATE sessions SET status='active' WHERE id=$1::uuid`, session); err != nil {
		t.Fatal(err)
	}
	round := qCreateRound(t, repo, session, teacher, "active", []string{first, second})
	if _, err := NewTurnService(repo).Advance(ctx, round.ID, round.Version); err != nil {
		t.Fatal(err)
	}
	var parent, projected string
	if err := repo.pool.QueryRow(ctx, `SELECT parent_event_id::text, projected_event_id::text FROM queue_prompt_occurrence_index WHERE recipient_id=$1::uuid AND prompt_type='queue.next_soon'`, second).Scan(&parent, &projected); err != nil {
		t.Fatal(err)
	}
	var sourceAt time.Time
	if err := repo.pool.QueryRow(ctx, `UPDATE queue_event_outbox SET source_event_at=clock_timestamp()-INTERVAL '24 hours'+INTERVAL '20 seconds' WHERE event_id=$1::uuid RETURNING source_event_at`, parent).Scan(&sourceAt); err != nil {
		t.Fatal(err)
	}
	events, err := repo.ClaimDueOutboxEvents(ctx, 10)
	if err != nil {
		t.Fatal(err)
	}
	topic, err := realtime.NewSessionTopic(session)
	if err != nil {
		t.Fatal(err)
	}
	notices := notifications.NewRepository(repo.pool)
	projector := NewRealtimeOutboxProjector(repo, realtime.NewHub(nil, nil), notices)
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
	if err := projector.deliverCapturedPrompts(ctx, topic, event); err != nil {
		t.Fatal(err)
	}
	var id string
	var created, expires time.Time
	var state string
	if err := repo.pool.QueryRow(ctx, `SELECT id::text, created_at, push_expires_at, delivery_state FROM notifications WHERE source_event_id=$1`, projected).Scan(&id, &created, &expires, &state); err != nil {
		t.Fatal(err)
	}
	if !created.Equal(sourceAt) || !expires.Equal(sourceAt.Add(24*time.Hour)) || state != "pending_no_device" {
		t.Fatalf("initial projection: created=%v expires=%v state=%s source=%v", created, expires, state, sourceAt)
	}
	var beforeDeadline bool
	if err := repo.pool.QueryRow(ctx, `SELECT clock_timestamp() < $1::timestamptz`, expires).Scan(&beforeDeadline); err != nil || !beforeDeadline {
		t.Fatalf("initial projection missed deadline: before=%v err=%v", beforeDeadline, err)
	}
	waitCtx, cancelWait := context.WithTimeout(ctx, 30*time.Second)
	defer cancelWait()
	for {
		var crossed bool
		if err := repo.pool.QueryRow(waitCtx, `SELECT clock_timestamp() >= $1::timestamptz`, expires).Scan(&crossed); err != nil {
			t.Fatal(err)
		}
		if crossed {
			break
		}
		select {
		case <-waitCtx.Done():
			t.Fatal("database clock did not cross deadline")
		case <-time.After(50 * time.Millisecond):
		}
	}
	if err := projector.deliverCapturedPrompts(ctx, topic, event); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `INSERT INTO device_tokens(user_id,token,platform) VALUES ($1::uuid,'deadline-test-token','android')`, second); err != nil {
		t.Fatal(err)
	}
	sender := &deadlinePushSender{}
	dispatcher := notifications.NewDispatcher(notices, sender, auth.NewSessionRepository(repo.pool), nil, nil, nil)
	dispatcher.EligibilityRecheck = func(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
		return repo.PromptOccurrenceEligible(ctx, intent.SourceEventID, intent.UserID.String(), intent.SourceRef.ID.String(), "queue.next_soon")
	}
	dispatcher.QueueWake = func(ctx context.Context) error {
		return notices.WakeQueueIntents(ctx, second, dispatcher.EligibilityRecheck)
	}
	if err := dispatcher.DispatchDue(ctx, 10); err != nil {
		t.Fatal(err)
	}
	if sender.sends != 0 {
		t.Fatalf("sent %d pushes after deadline", sender.sends)
	}
	var replayID string
	var replayCreated, replayExpires time.Time
	var replayState string
	var count int
	if err := repo.pool.QueryRow(ctx, `SELECT min(id::text), min(created_at), min(push_expires_at), min(delivery_state), count(*) FROM notifications WHERE source_event_id=$1`, projected).Scan(&replayID, &replayCreated, &replayExpires, &replayState, &count); err != nil {
		t.Fatal(err)
	}
	if count != 1 || replayID != id || !replayCreated.Equal(created) || !replayExpires.Equal(expires) || replayState != "expired" {
		t.Fatalf("replay: count=%d id=%s created=%v expires=%v state=%s", count, replayID, replayCreated, replayExpires, replayState)
	}
}
