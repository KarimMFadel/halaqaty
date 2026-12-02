//go:build integration

package sessions

import (
	"context"
	"os"
	"path/filepath"
	"runtime"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

func TestSessionOwnerSignalsCommittedLifecycleNotice(t *testing.T) {
	ctx := context.Background()
	repo := newSessionRepository(t)
	_, file, _, _ := runtime.Caller(0)
	migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", "000021_notification_system.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err = repo.pool.Exec(ctx, string(migration)); err != nil {
		t.Fatal(err)
	}
	notices := notifications.NewRepository(repo.pool)
	probe := testsupport.StartCreationSignalProbe(t, repo.pool, notices)
	repo.SetNotificationRepository(notices)
	teacher := seedRepoUser(t, repo, "signal-teacher")
	circle := seedRepoCircle(t, repo, teacher)
	if _, err := repo.pool.Exec(ctx, "INSERT INTO circle_members (circle_id,user_id,role) VALUES ($1,$2,'teacher')", circle, teacher); err != nil {
		t.Fatal(err)
	}
	session, err := repo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = repo.StartSession(ctx, session.ID, MediaRoomRef("signal-room")); err != nil {
		t.Fatal(err)
	}
	var id string
	if err := repo.pool.QueryRow(ctx, "SELECT id FROM notifications WHERE user_id=$1 AND source_ref_id=$2", teacher, session.ID).Scan(&id); err != nil {
		t.Fatal(err)
	}
	probe.Expect(t, teacher, id)
	if _, err := repo.StartSession(ctx, session.ID, MediaRoomRef("signal-room")); err == nil {
		t.Fatal("duplicate start unexpectedly succeeded")
	}
	probe.ExpectNone(t)
}
