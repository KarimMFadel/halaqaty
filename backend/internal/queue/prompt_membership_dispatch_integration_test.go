//go:build integration

package queue

import (
	"context"
	"fmt"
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

type membershipChangingSender struct {
	sent   []string
	remove func(context.Context) error
}

func disableQueuePromptQuietHours(t *testing.T, ctx context.Context, repo *notifications.Repository, recipient string) {
	t.Helper()
	if err := repo.UpdatePreferences(ctx, recipient, nil,
		&notifications.QuietHoursUpdate{Enabled: false, StartLocal: "22:00", EndLocal: "07:00"}); err != nil {
		t.Fatal(err)
	}
}

func (s *membershipChangingSender) Send(ctx context.Context, message notifications.PushMessage) error {
	s.sent = append(s.sent, message.Token)
	return s.remove(ctx)
}

func TestQueuePromptEligibilityChangesDuringSendStopNextDevice(t *testing.T) {
	for _, kind := range []string{"queue.next_soon", "queue.your_turn"} {
		t.Run(kind, func(t *testing.T) {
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
			advanced, err := turns.Advance(ctx, f.round.ID, f.round.Version)
			if err != nil {
				t.Fatal(err)
			}
			var occurrence, recipient string
			if kind == "queue.your_turn" {
				if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1); err != nil {
					t.Fatal(err)
				}
				if err := f.repo.pool.QueryRow(ctx, `SELECT projected_event_id::text, recipient_id::text FROM queue_prompt_occurrence_index WHERE prompt_type=$1`, kind).Scan(&occurrence, &recipient); err != nil {
					t.Fatal(err)
				}
			} else {
				occurrence, recipient = activePrompt(t, f.repo, f.round.ID)
			}
			var circle string
			if err := f.repo.pool.QueryRow(ctx, `SELECT circle_id::text FROM sessions WHERE id=$1::uuid`, f.session).Scan(&circle); err != nil {
				t.Fatal(err)
			}
			for _, token := range []string{"first-" + uuid.NewString(), "second-" + uuid.NewString()} {
				if _, err := f.repo.pool.Exec(ctx, `INSERT INTO device_tokens(user_id,token,platform) VALUES ($1::uuid,$2,'android')`, recipient, token); err != nil {
					t.Fatal(err)
				}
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
			sender := &membershipChangingSender{remove: func(ctx context.Context) error {
				if kind == "queue.your_turn" {
					grade := GradeExcellent
					_, err := turns.Complete(ctx, *advanced.SelectedEntryID, 2, f.teacher, &grade, nil, nil)
					return err
				}
				result, err := f.repo.pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1::uuid AND user_id=$2::uuid`, circle, recipient)
				if err != nil {
					return err
				}
				if result.RowsAffected() != 1 {
					return fmt.Errorf("membership deletion affected %d rows", result.RowsAffected())
				}
				return nil
			}}
			dispatcher := notifications.NewDispatcher(notices, sender, auth.NewSessionRepository(f.repo.pool), nil, nil, nil)
			dispatcher.EligibilityRecheck = func(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
				return f.repo.PromptOccurrenceEligible(ctx, intent.SourceEventID, intent.UserID.String(), intent.SourceRef.ID.String(), kind)
			}
			if err := dispatcher.DispatchDue(ctx, 10); err != nil {
				t.Fatal(err)
			}
			if len(sender.sent) != 1 {
				t.Fatalf("sent=%v, want only the first device", sender.sent)
			}
			var state, refType, refID, source string
			var after time.Time
			if err := f.repo.pool.QueryRow(ctx, `SELECT delivery_state, read_at, source_ref_type, source_ref_id::text, source_event_id FROM notifications WHERE id=$1`, id).Scan(&state, &after, &refType, &refID, &source); err != nil {
				t.Fatal(err)
			}
			var accepted, other int
			if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FILTER (WHERE a.state='accepted_by_provider' AND d.token=$2), count(*) FILTER (WHERE d.token<>$2) FROM notification_device_attempts a JOIN device_tokens d ON d.id=a.device_token_id WHERE a.notification_id=$1`, id, sender.sent[0]).Scan(&accepted, &other); err != nil {
				t.Fatal(err)
			}
			fact, err := f.repo.ResolvePromptOccurrence(ctx, occurrence)
			if err != nil || fact.InvalidatedAt != nil || accepted != 1 || other != 0 || state != "accepted_by_provider" || !after.Equal(readAt) {
				t.Fatalf("sent=%v accepted=%d other attempts=%d state=%s read=%v original=%v fact=%+v err=%v", sender.sent, accepted, other, state, after, readAt, fact, err)
			}
			if fact.EventType != kind || fact.RecipientID != recipient || fact.SessionID != f.session || refType != "session" || refID != f.session || source != occurrence {
				t.Fatalf("source changed: fact=%+v ref=%s/%s source=%s", fact, refType, refID, source)
			}
		})
	}
}
