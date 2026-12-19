//go:build integration

package sessions

import (
	"context"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
)

func TestLifecycleNotificationEligibilityRecheck(t *testing.T) {
	ctx := context.Background()
	repo := newSessionRepository(t)
	teacher := seedRepoUser(t, repo, "elig-teacher")
	student := seedRepoUser(t, repo, "elig-student")
	circle := seedRepoCircle(t, repo, teacher)
	for _, user := range []string{teacher, student} {
		if _, err := repo.pool.Exec(ctx, `INSERT INTO circle_members(circle_id,user_id,role) VALUES($1,$2,'student')`, circle, user); err != nil {
			t.Fatal(err)
		}
	}
	session, err := repo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	session, err = repo.StartSession(ctx, session.ID, MediaRoomRef("elig-room"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := repo.JoinSession(ctx, session.ID, student); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.EndSession(ctx, session.ID, EndReasonManual); err != nil {
		t.Fatal(err)
	}
	intent := notifications.DispatchIntent{UserID: uuid.MustParse(student), SourceRef: notifications.SourceRef{Type: notifications.SourceSession, ID: uuid.MustParse(session.ID)}}
	check := func(kind notifications.EventType, want bool) {
		t.Helper()
		intent.Type = kind
		got, err := repo.LifecycleNotificationEligibilityRecheck(ctx, intent)
		if err != nil || got != want {
			t.Fatalf("%s eligible=%v err=%v want=%v", kind, got, err, want)
		}
	}
	check(notifications.EventSessionStarted, true)
	check(notifications.EventSessionEnded, true)
	setArchived := func(archived bool) {
		t.Helper()
		if _, err := repo.pool.Exec(ctx, `UPDATE circles SET is_archived=$2 WHERE id=$1`, circle, archived); err != nil {
			t.Fatal(err)
		}
	}
	setArchived(true)
	check(notifications.EventSessionStarted, false)
	check(notifications.EventSessionEnded, false)
	setArchived(false)
	if _, err := repo.pool.Exec(ctx, `UPDATE session_participant_presence SET removed_at=NOW() WHERE session_id=$1 AND user_id=$2`, session.ID, student); err != nil {
		t.Fatal(err)
	}
	check(notifications.EventSessionEnded, false)
	if _, err := repo.pool.Exec(ctx, `UPDATE session_participant_presence SET removed_at=NULL WHERE session_id=$1 AND user_id=$2`, session.ID, student); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1 AND user_id=$2`, circle, student); err != nil {
		t.Fatal(err)
	}
	check(notifications.EventSessionStarted, false)
	check(notifications.EventSessionEnded, false)
	canceled, cancel := context.WithCancel(ctx)
	cancel()
	if ok, err := repo.LifecycleNotificationEligibilityRecheck(canceled, intent); err == nil || ok {
		t.Fatalf("canceled query eligible=%v err=%v", ok, err)
	}
}
