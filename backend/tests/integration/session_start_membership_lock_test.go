//go:build integration

package integration

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// Membership changes lock users before the circle, while a session start locks
// the circle before it references users. The start must therefore never wait for
// a membership user lock: that wait is one half of a deadlock.
func TestSessionStart_DoesNotWaitForMembershipUserLocks(t *testing.T) {
	for _, locked := range []string{"teacher", "student"} {
		t.Run(locked, func(t *testing.T) {
			env := setupSessionIntegEnv(t)
			env.repo.SetAttendanceLifecycle(attendance.NewRepository(env.pool))
			sessionID := env.scheduledSession(t)
			err := rbac.NewRepository(env.pool).WithinTransaction(context.Background(), func(tx rbac.Store) error {
				if err := tx.LockUser(context.Background(), env.userIDs[locked]); err != nil {
					return err
				}
				ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
				defer cancel()
				_, _, err := env.svc.StartSession(ctx, env.userIDs["teacher"], sessionID)
				return err
			})
			if err != nil {
				t.Fatalf("start while a membership change holds the %s: %v", locked, err)
			}
		})
	}
}

// Account closure locks the user row exclusively, so admission must still wait
// for it and then refuse the closed account.
func TestSessionAdmission_WaitsForAccountClosure(t *testing.T) {
	for _, tc := range []struct {
		name, user string
		admit      func(context.Context, *sessionIntegEnv, string) error
	}{
		{name: "start", user: "supervisor", admit: func(ctx context.Context, env *sessionIntegEnv, sessionID string) error {
			_, _, err := env.svc.StartSession(ctx, env.userIDs["supervisor"], sessionID)
			return err
		}},
		{name: "join", user: "student", admit: func(ctx context.Context, env *sessionIntegEnv, sessionID string) error {
			_, _, err := env.svc.JoinSession(ctx, env.userIDs["student"], sessionID)
			return err
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			env := setupSessionIntegEnv(t)
			ctx, cancel := context.WithTimeout(context.Background(), 2*lockWaitTimeout)
			defer cancel()
			sessionID := env.scheduledSession(t)
			if tc.name == "join" {
				if _, _, err := env.svc.StartSession(ctx, env.userIDs["teacher"], sessionID); err != nil {
					t.Fatalf("start session: %v", err)
				}
			}
			tx, err := env.pool.Begin(ctx)
			if err != nil {
				t.Fatalf("begin closure: %v", err)
			}
			defer func() { _ = tx.Rollback(context.Background()) }()
			// The same two statements as account closure in the auth package.
			for _, statement := range []string{
				`SELECT firebase_uid FROM users WHERE id = $1::uuid AND deleted_at IS NULL FOR UPDATE`,
				`UPDATE users SET deleted_at = NOW(), email = NULL, deleted_firebase_uid_hash = 'closed', updated_at = NOW() WHERE id = $1::uuid`,
			} {
				if _, err := tx.Exec(ctx, statement, env.userIDs[tc.user]); err != nil {
					t.Fatalf("close account: %v", err)
				}
			}
			done := make(chan error, 1)
			go func() { done <- tc.admit(ctx, env, sessionID) }()
			env.waitForBlockedQueries(t, 1)
			if err := tx.Commit(ctx); err != nil {
				t.Fatalf("commit closure: %v", err)
			}
			if err := <-done; !errors.Is(err, sessions.ErrAccountDeleted) {
				t.Fatalf("admission after closure: got %v, want ErrAccountDeleted", err)
			}
		})
	}
}

// TestSessionStart_RaceWithRoleChange counts every database error, so a failure
// shows how often the two transactions collide.
func TestSessionStart_RaceWithRoleChange(t *testing.T) {
	env := setupSessionIntegEnv(t)
	env.repo.SetAttendanceLifecycle(attendance.NewRepository(env.pool))
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	teacher, student := env.userIDs["teacher"], env.userIDs["student"]
	members := env.archiveService(nil)
	const rounds = 80
	failed := 0
	var last error
	for i := range rounds {
		sessionID := env.scheduledSession(t)
		role := []string{rbac.RoleSupervisor, rbac.RoleStudent}[i%2]
		var roleErr, startErr error
		runTogether(
			func() { _, roleErr = members.AssignRole(ctx, teacher, env.circleID, student, role) },
			func() {
				time.Sleep(time.Duration(i%10) * 300 * time.Microsecond)
				_, _, startErr = env.svc.StartSession(ctx, teacher, sessionID)
			},
		)
		for _, err := range []error{roleErr, startErr} {
			var pgErr *pgconn.PgError
			if errors.As(err, &pgErr) {
				failed, last = failed+1, err
			} else if err != nil {
				t.Fatalf("round %d: %v", i, err)
			}
		}
		// Only one session may run in a circle, and a lost start leaves none.
		if startErr == nil {
			if _, err := env.svc.EndSession(ctx, teacher, sessionID, sessions.EndReasonManual); err != nil {
				t.Fatalf("round %d: end session: %v", i, err)
			}
		}
	}
	if failed != 0 {
		t.Fatalf("%d of %d rounds failed with a database error, last: %v", failed, rounds, last)
	}
}
