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
	"github.com/google/uuid"
)

type unverifiablePromptSender struct{ sends int }

func (s *unverifiablePromptSender) Send(_ context.Context, _ notifications.PushMessage) error {
	s.sends++
	return nil
}

func TestUnverifiableQueuePromptSuppressesPushAndPreservesReadHistory(t *testing.T) {
	for _, tc := range []struct{ source, path string }{
		{"legacy", "wake"}, {"corrupt", "wake"}, {"legacy", "dispatch"}, {"corrupt", "dispatch"},
	} {
		t.Run(tc.source+"/"+tc.path, func(t *testing.T) {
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
			var occurrence, recipient string
			if err := f.repo.pool.QueryRow(ctx, `SELECT projected_event_id::text, recipient_id::text FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon' AND invalidated_at IS NULL`).Scan(&occurrence, &recipient); err != nil {
				t.Fatal(err)
			}
			if tc.source == "legacy" {
				if err := f.repo.pool.QueryRow(ctx, `INSERT INTO queue_event_outbox(event_id,session_id,round_id,event_type,round_version,event_metadata) VALUES(gen_random_uuid(),$1,$2,'queue.updated',1,'{}') RETURNING event_id::text`, f.session, f.round.ID).Scan(&occurrence); err != nil {
					t.Fatal(err)
				}
			} else if eligible, err := f.repo.PromptOccurrenceEligible(ctx, occurrence, recipient, f.session, "queue.next_soon"); err != nil || !eligible {
				t.Fatalf("intact source eligible=%v: %v", eligible, err)
			}
			addToken := func() {
				t.Helper()
				if _, err := f.repo.pool.Exec(ctx, `INSERT INTO device_tokens(user_id,token,platform) VALUES ($1::uuid,$2,'android')`, recipient, uuid.NewString()); err != nil {
					t.Fatal(err)
				}
			}
			if tc.path == "dispatch" {
				addToken()
			}
			noticeRepo := notifications.NewRepository(f.repo.pool)
			id, inserted, err := noticeRepo.Create(ctx, notifications.CreateInput{RecipientID: uuid.MustParse(recipient), Type: notifications.EventQueueNextSoon, SourceEventID: occurrence, SourceRef: notifications.SourceRef{Type: notifications.SourceSession, ID: uuid.MustParse(f.session)}, Title: "title", Body: "body", PushExpiresAt: time.Now().Add(time.Hour)})
			if err != nil || !inserted {
				t.Fatalf("create history: inserted=%v err=%v", inserted, err)
			}
			if _, err := noticeRepo.MarkRead(ctx, recipient, id); err != nil {
				t.Fatal(err)
			}
			var readAt time.Time
			if err := f.repo.pool.QueryRow(ctx, `SELECT read_at FROM notifications WHERE id=$1`, id).Scan(&readAt); err != nil {
				t.Fatal(err)
			}
			if tc.source == "corrupt" {
				if _, err := f.repo.pool.Exec(ctx, `UPDATE queue_prompt_occurrence_index SET occurrence_ordinal=7 WHERE projected_event_id=$1::uuid`, occurrence); err != nil {
					t.Fatal(err)
				}
			}
			checks := 0
			recheck := func(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
				checks++
				return f.repo.PromptOccurrenceEligible(ctx, intent.SourceEventID, intent.UserID.String(), intent.SourceRef.ID.String(), "queue.next_soon")
			}
			if tc.path == "wake" {
				addToken()
				if err := noticeRepo.WakeQueueIntents(ctx, recipient, recheck); err != nil {
					t.Fatal(err)
				}
			} else {
				var state string
				if err := f.repo.pool.QueryRow(ctx, `SELECT delivery_state FROM notifications WHERE id=$1`, id).Scan(&state); err != nil || state != "pending_attempt" {
					t.Fatalf("before dispatch: state=%s err=%v", state, err)
				}
			}
			sender := &unverifiablePromptSender{}
			dispatcher := notifications.NewDispatcher(noticeRepo, sender, auth.NewSessionRepository(f.repo.pool), nil, nil, nil)
			dispatcher.EligibilityRecheck = recheck
			if err := dispatcher.DispatchDue(ctx, 10); err != nil {
				t.Fatal(err)
			}
			var after time.Time
			var state string
			if err := f.repo.pool.QueryRow(ctx, `SELECT read_at, delivery_state FROM notifications WHERE id=$1`, id).Scan(&after, &state); err != nil {
				t.Fatal(err)
			}
			if !after.Equal(readAt) || state != "expired" || sender.sends != 0 || checks != 1 {
				t.Fatalf("history after dispatch: read_at=%v want=%v state=%s sends=%d checks=%d", after, readAt, state, sender.sends, checks)
			}
		})
	}
}
