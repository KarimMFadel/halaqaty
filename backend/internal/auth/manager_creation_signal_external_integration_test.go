//go:build integration

package auth_test

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestManagerClosureOwnerSignalsOnlyCommittedNotices(t *testing.T) {
	url := os.Getenv("DATABASE_URL")
	if url == "" {
		t.Skip("DATABASE_URL is not set")
	}
	ctx := context.Background()
	admin, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	schema := "manager_signal_" + uuid.New().String()[:8]
	if _, err := admin.Exec(ctx, "CREATE SCHEMA "+pgx.Identifier{schema}.Sanitize()); err != nil {
		admin.Close()
		t.Fatal(err)
	}
	var pool *pgxpool.Pool
	t.Cleanup(func() {
		if pool != nil {
			pool.Close()
		}
		if _, err := admin.Exec(context.Background(), "DROP SCHEMA "+pgx.Identifier{schema}.Sanitize()+" CASCADE"); err != nil {
			t.Errorf("drop test schema: %v", err)
		}
		admin.Close()
	})
	config, err := pgxpool.ParseConfig(url)
	if err != nil {
		t.Fatal(err)
	}
	config.ConnConfig.RuntimeParams["search_path"] = schema
	pool, err = pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		t.Fatal(err)
	}
	_, file, _, _ := runtime.Caller(0)
	files, err := filepath.Glob(filepath.Join(filepath.Dir(file), "..", "..", "migrations", "*.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	for _, file := range files {
		sql, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := pool.Exec(ctx, string(sql)); err != nil {
			t.Fatalf("migration %s: %v", file, err)
		}
	}
	repo := auth.NewSessionRepository(pool)
	notices := notifications.NewRepository(pool)
	probe := testsupport.StartCreationSignalProbe(t, pool, notices)
	repo.SetNotificationTransactionWrapper(notices.WrapCreationTx)
	seed := func() string {
		id := uuid.NewString()
		user, _, err := repo.UpsertUserByFirebaseUID(ctx, "signal-"+id, id+"@example.test")
		if err != nil {
			t.Fatal(err)
		}
		return user.ID
	}
	manager, supervisor, member := seed(), seed(), seed()
	var circle string
	if err := pool.QueryRow(ctx, "INSERT INTO circles (name,teacher_id,invite_code) VALUES ('Closure signal',$1,$2) RETURNING id", manager, "SIG-"+uuid.NewString()[:8]).Scan(&circle); err != nil {
		t.Fatal(err)
	}
	for _, row := range []struct{ user, role string }{{manager, "teacher"}, {supervisor, "supervisor"}, {member, "student"}} {
		if _, err := pool.Exec(ctx, "INSERT INTO circle_members (circle_id,user_id,role) VALUES ($1,$2,$3)", circle, row.user, row.role); err != nil {
			t.Fatal(err)
		}
	}
	handoff := []auth.SupervisorHandoff{{CircleID: uuid.MustParse(circle), SupervisorUserID: uuid.MustParse(supervisor)}}
	rejected := errors.New("abort after projection")
	repo.SetManagerNoticeProjector(func(ctx context.Context, tx pgx.Tx, recipient, circle uuid.UUID, now time.Time) error {
		if err := notifications.ProjectManagerDeletionNotice(ctx, tx, recipient, circle, now); err != nil {
			return err
		}
		return rejected
	})
	if _, err := repo.CloseManagerAccount(ctx, manager, handoff); !errors.Is(err, rejected) {
		t.Fatalf("closure rollback=%v", err)
	}
	probe.ExpectNone(t)
	repo.SetManagerNoticeProjector(notifications.ProjectManagerDeletionNotice)
	if _, err := repo.CloseManagerAccount(ctx, manager, handoff); err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 2; i++ {
		user, id := probe.Next(t)
		var exists bool
		if err := pool.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM notifications WHERE id=$1 AND user_id=$2 AND type='circle_archived')", id, user).Scan(&exists); err != nil || !exists {
			t.Fatalf("signal %s:%s committed=%t err=%v", user, id, exists, err)
		}
	}
	if _, err := repo.CloseManagerAccount(ctx, manager, handoff); err == nil {
		t.Fatal("repeated closure unexpectedly succeeded")
	}
	probe.ExpectNone(t)
}
