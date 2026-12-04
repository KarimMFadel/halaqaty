//go:build integration

package rbac

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

func TestCircleOwnerEmitsOnlyCommittedNewCreationSignals(t *testing.T) {
	ctx := context.Background()
	repo := newIntegrationRepository(t)
	_, file, _, _ := runtime.Caller(0)
	for _, name := range []string{"000021_notification_system.up.sql", "000022_circle_invitations.up.sql"} {
		migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", name))
		if err != nil {
			t.Fatal(err)
		}
		if _, err = repo.pool.Exec(ctx, string(migration)); err != nil {
			t.Fatal(err)
		}
	}
	notices := notifications.NewRepository(repo.pool)
	probe := testsupport.StartCreationSignalProbe(t, repo.pool, notices)
	repo.SetNotificationRepository(notices)
	teacher := seedIntegrationUser(t, repo, "signal-teacher")
	recipient := seedIntegrationUser(t, repo, "signal-recipient")
	circle := seedIntegrationCircle(t, repo, "Signal Circle", teacher, "HLQ-SIG01")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	invitation, err := NewService(repo, nil).CreateCircleInvitation(ctx, teacher, circle, CreateCircleInvitationRequest{RecipientUserID: recipient, Role: RoleStudent})
	if err != nil {
		t.Fatal(err)
	}
	var id string
	if err := repo.pool.QueryRow(ctx, "SELECT id FROM notifications WHERE user_id=$1 AND source_ref_id=$2", recipient, invitation.ID).Scan(&id); err != nil {
		t.Fatal(err)
	}
	probe.Expect(t, recipient, id)
	if err := repo.WithinTransaction(ctx, func(tx Store) error { return tx.(*Repository).ProjectCircleInvitation(ctx, invitation) }); err != nil {
		t.Fatal(err)
	}
	probe.ExpectNone(t)
	rollback := errors.New("rollback")
	if err := repo.WithinTransaction(ctx, func(tx Store) error {
		invitation.ID = "00000000-0000-4000-8000-000000000001"
		if err := tx.(*Repository).ProjectCircleInvitation(ctx, invitation); err != nil {
			return err
		}
		return rollback
	}); !errors.Is(err, rollback) {
		t.Fatalf("rollback error=%v", err)
	}
	probe.ExpectNone(t)
}
