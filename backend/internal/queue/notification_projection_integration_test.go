//go:build integration

package queue

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/google/uuid"
)

func TestGradeNotificationProjectionIsRecipientScopedAndIdempotent(t *testing.T) {
	ctx := context.Background()
	repo := newQueueRepository(t)
	_, file, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("locate integration test")
	}
	migrationsDir := filepath.Join(filepath.Dir(file), "..", "..", "migrations")
	for _, name := range []string{"000021_notification_system.up.sql"} {
		migration, err := os.ReadFile(filepath.Join(migrationsDir, name))
		if err != nil {
			t.Fatal(err)
		}
		if _, err := repo.pool.Exec(ctx, string(migration)); err != nil {
			t.Fatalf("apply migration %s: %v", name, err)
		}
	}

	teacherID := qSeedUser(t, repo, "notification-teacher")
	studentID := qSeedUser(t, repo, "notification-student")
	circleID := qSeedCircle(t, repo, teacherID)
	qSeedMember(t, repo, circleID, teacherID, "teacher", time.Now().UTC())
	qSeedMember(t, repo, circleID, studentID, "student", time.Now().UTC())
	sessionID := qInsertSession(t, repo, circleID, teacherID, "managers_and_student")
	round := qCreateRound(t, repo, sessionID, teacherID, "active", []string{studentID})
	noticeRepo := notifications.NewRepository(repo.pool)
	projector := NewRealtimeOutboxProjector(repo, realtime.NewHub(nil, nil), noticeRepo)

	turns := NewTurnService(repo)
	advanced, err := turns.Advance(ctx, round.ID, round.Version)
	if err != nil {
		t.Fatalf("advance queue: %v", err)
	}
	if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1); err != nil {
		t.Fatalf("start queue entry: %v", err)
	}
	grade := GradeExcellent
	if _, err := turns.Complete(ctx, *advanced.SelectedEntryID, 2, teacherID, &grade, nil); err != nil {
		t.Fatalf("complete graded entry: %v", err)
	}
	events, err := repo.ClaimDueOutboxEvents(ctx, 10)
	if err != nil {
		t.Fatal(err)
	}
	topic, err := realtime.NewSessionTopic(sessionID)
	if err != nil {
		t.Fatal(err)
	}
	for _, event := range events {
		if err := projector.deliverCapturedPrompts(ctx, topic, event); err != nil {
			t.Fatal(err)
		}
		if err := projector.deliverCapturedPrompts(ctx, topic, event); err != nil {
			t.Fatal(err)
		}
	}
	var source, ref, state string
	var created, expires time.Time
	if err := repo.pool.QueryRow(ctx, `SELECT source_event_id, source_ref_id::text, delivery_state, created_at, push_expires_at FROM notifications WHERE user_id=$1::uuid AND type='queue_your_turn'`, studentID).Scan(&source, &ref, &state, &created, &expires); err != nil {
		t.Fatal(err)
	}
	fact, err := repo.ResolvePromptOccurrence(ctx, source)
	if err != nil || ref != sessionID || state != "expired" || !created.Equal(fact.SourceEventAt) || !expires.Equal(fact.SourceEventAt.Add(24*time.Hour)) {
		t.Fatalf("stale prompt history: %s %s %s %v %v %+v %v", source, ref, state, created, expires, fact, err)
	}
	var progressID uuid.UUID
	if err := repo.pool.QueryRow(ctx, `SELECT id FROM memorization_progress WHERE queue_entry_id = $1::uuid`, *advanced.SelectedEntryID).Scan(&progressID); err != nil {
		t.Fatalf("load recitation log id: %v", err)
	}
	metadata, _ := json.Marshal(map[string]string{"graded": "true", "student_id": studentID})
	gradeEvent := OutboxEvent{EventID: uuid.NewString(), EventType: "queue.grade_submitted", ResourceID: advanced.SelectedEntryID, EventMetadata: metadata}
	if err := projector.projectGradeNotification(ctx, gradeEvent, map[string]any{"graded": "true", "student_id": studentID}); err != nil {
		t.Fatalf("project grade notification: %v", err)
	}
	if err := projector.projectGradeNotification(ctx, gradeEvent, map[string]any{"graded": "true", "student_id": studentID}); err != nil {
		t.Fatalf("replay grade notification: %v", err)
	}

	page, err := noticeRepo.List(ctx, studentID, nil, 10)
	if err != nil {
		t.Fatalf("list projected notices: %v", err)
	}
	if len(page.Items) != 2 || page.UnreadCount != 2 {
		t.Fatalf("student notices = %d, unread = %d; want two idempotent notices", len(page.Items), page.UnreadCount)
	}
	got := map[notifications.EventType]notifications.Item{}
	for _, item := range page.Items {
		got[item.Type] = item
	}
	if item := got[notifications.EventGradePosted]; item.SourceRef.Type != notifications.SourceRecitation || item.SourceRef.ID != progressID {
		t.Fatalf("grade notice source = %+v, want recitation %s", item.SourceRef, progressID)
	}
	teacherPage, err := noticeRepo.List(ctx, teacherID, nil, 10)
	if err != nil || len(teacherPage.Items) != 0 {
		t.Fatalf("teacher notices = %d, error = %v; want none", len(teacherPage.Items), err)
	}
}
