//go:build integration

package queue

import (
	"context"
	"os"
	"path/filepath"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

func closeQueueAccount(t *testing.T, repo *Repository, userID string) {
	t.Helper()
	if _, err := repo.pool.Exec(context.Background(), `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, userID); err != nil {
		t.Fatal(err)
	}
}

func TestClosedAccount_WaitingTurnIsPassedOver(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 4)
	manager := Viewer{IsManager: true}
	before, err := f.repo.LoadQueueState(ctx, f.round.ID, manager)
	if err != nil {
		t.Fatal(err)
	}
	closed, next, second := before.Entries[0], before.Entries[1], before.Entries[2]
	closeQueueAccount(t, f.repo, closed.StudentID)

	after, err := f.repo.LoadQueueState(ctx, f.round.ID, manager)
	if err != nil {
		t.Fatal(err)
	}
	if len(after.Entries) != len(before.Entries)-1 || after.Entries[0].ID != next.ID {
		t.Fatalf("queue after closing = %+v, want the closed student left out", after.Entries)
	}
	advanced, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatal(err)
	}
	if advanced.SelectedEntryID == nil || *advanced.SelectedEntryID != next.ID {
		t.Fatalf("selected entry = %v, want %s", advanced.SelectedEntryID, next.ID)
	}
	var occurrence, recipient string
	if err := f.repo.pool.QueryRow(ctx, `SELECT projected_event_id::text, recipient_id::text FROM queue_prompt_occurrence_index
		WHERE prompt_type = 'queue.next_soon' AND invalidated_at IS NULL`).Scan(&occurrence, &recipient); err != nil {
		t.Fatal(err)
	}
	if recipient != second.StudentID {
		t.Fatalf("next-soon prompt went to %s, want %s", recipient, second.StudentID)
	}
	eligible, err := f.repo.PromptOccurrenceEligible(ctx, occurrence, recipient, f.session, "queue.next_soon")
	if err != nil || !eligible {
		t.Fatalf("next-soon prompt: eligible=%t err=%v", eligible, err)
	}
}

func TestClosedAccount_GetsNoQueueOrGradeNotice(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 2)
	migration, err := os.ReadFile(filepath.Join("..", "..", "migrations", "000021_notification_system.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := f.repo.pool.Exec(ctx, string(migration)); err != nil {
		t.Fatal(err)
	}
	turns := NewTurnService(f.repo)
	advanced, err := turns.Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1); err != nil {
		t.Fatal(err)
	}
	grade := GradeExcellent
	if _, err := turns.Complete(ctx, *advanced.SelectedEntryID, 2, f.teacher, &grade, nil, nil); err != nil {
		t.Fatal(err)
	}
	state, err := f.repo.LoadQueueState(ctx, f.round.ID, Viewer{IsManager: true})
	if err != nil {
		t.Fatal(err)
	}
	closed, open := state.Entries[0].StudentID, state.Entries[1].StudentID
	closeQueueAccount(t, f.repo, closed)

	events, err := f.repo.ClaimDueOutboxEvents(ctx, 20)
	if err != nil {
		t.Fatal(err)
	}
	topic, err := realtime.NewSessionTopic(f.session)
	if err != nil {
		t.Fatal(err)
	}
	projector := NewRealtimeOutboxProjector(f.repo, realtime.NewHub(nil, nil), notifications.NewRepository(f.repo.pool))
	for _, event := range events {
		metadata, err := queueEventMetadata(event.EventMetadata)
		if err != nil {
			t.Fatal(err)
		}
		if err := projector.projectGradeNotification(ctx, event, metadata); err != nil {
			t.Fatal(err)
		}
		if err := projector.deliverCapturedPrompts(ctx, topic, event); err != nil {
			t.Fatal(err)
		}
	}
	for userID, want := range map[string]bool{closed: false, open: true} {
		var notices int
		if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FROM notifications WHERE user_id = $1::uuid`, userID).Scan(&notices); err != nil {
			t.Fatal(err)
		}
		if (notices > 0) != want {
			t.Errorf("user %s has %d notices, want any = %t", userID, notices, want)
		}
	}
}
