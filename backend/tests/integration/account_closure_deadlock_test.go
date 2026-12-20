//go:build integration

package integration

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// identityRemovals stands in for Firebase. It records each removal, and whether
// the local closure was already committed when the removal was asked for.
type identityRemovals struct {
	pool      *pgxpool.Pool
	committed []bool
}

func (f *identityRemovals) DeleteUser(ctx context.Context, uid string) error {
	var closed bool
	err := f.pool.QueryRow(ctx, `SELECT deleted_at IS NOT NULL FROM users WHERE firebase_uid=$1`, uid).Scan(&closed)
	f.committed = append(f.committed, closed)
	return err
}

func (f *identityRemovals) expectOneAfterCommit(t *testing.T) {
	t.Helper()
	if len(f.committed) != 1 || !f.committed[0] {
		t.Fatalf("identity removals with a committed closure = %v, want one", f.committed)
	}
}

// poolWithDeadlockTimeout opens the fixture's schema with another timeout. Only
// the side whose timeout passes looks for a deadlock and is cancelled.
func (a *excuseAPI) poolWithDeadlockTimeout(timeout string) *pgxpool.Pool {
	a.t.Helper()
	config := a.Pool.Config()
	config.ConnConfig.RuntimeParams["deadlock_timeout"] = timeout
	pool, err := pgxpool.NewWithConfig(context.Background(), config)
	if err != nil {
		a.t.Fatal(err)
	}
	a.t.Cleanup(pool.Close)
	return pool
}

// lockRow locks one row in a new transaction and returns its backend.
func lockRow(t *testing.T, pool *pgxpool.Pool, sql, id string) (pgx.Tx, int) {
	t.Helper()
	ctx := context.Background()
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = tx.Rollback(ctx) })
	var backend int
	if err := tx.QueryRow(ctx, sql, id).Scan(&backend); err != nil {
		t.Fatal(err)
	}
	return tx, backend
}

// waiterOn returns the backend that waits for a lock of the given backend.
func (a *excuseAPI) waiterOn(blocker int) int {
	a.t.Helper()
	for deadline := time.Now().Add(30 * time.Second); time.Now().Before(deadline); time.Sleep(10 * time.Millisecond) {
		var waiter int
		err := a.Pool.QueryRow(context.Background(), `SELECT pid FROM pg_stat_activity WHERE $1 = ANY(pg_blocking_pids(pid)) LIMIT 1`, blocker).Scan(&waiter)
		if err == nil {
			return waiter
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			a.t.Fatal(err)
		}
	}
	a.t.Fatalf("nothing waits for backend %d", blocker)
	return 0
}

// A manager's closure locks the account and then the circle. Attendance and
// session start lock the circle and then the account. PostgreSQL cancels the
// closure, which must run again against what the other side committed.
func TestAccountClosure_ManagerRetriesOnceAfterADeadlock(t *testing.T) {
	ctx := context.Background()
	for _, tc := range []struct {
		name  string
		write func(a *excuseAPI, pool *pgxpool.Pool) (session string, run func() error)
		want  error
	}{
		{"excuse decision", func(a *excuseAPI, pool *pgxpool.Pool) (string, func() error) {
			session := a.endedSession()
			request := a.submit(sessionTarget(session))
			return session, func() error {
				_, err := attendance.NewExcuseRepository(pool).Decide(ctx, attendance.ExcuseVerdict{ActorID: a.teacher, RequestID: request.ID, Decision: attendance.ExcuseApproved, ExpectedVersion: request.Version})
				return err
			}
		}, nil},
		{"attendance correction", func(a *excuseAPI, pool *pgxpool.Pool) (string, func() error) {
			session := a.endedSession()
			return session, func() error {
				_, err := attendance.NewCorrectionService(attendance.NewRepository(pool)).Correct(ctx, attendance.CorrectionCommand{ActorID: a.teacher, SessionID: session, UserID: a.student, IdempotencyKey: a.key(), Status: attendance.StatusExcused, Reason: "Ill"})
				return err
			}
		}, nil},
		{"session start", func(a *excuseAPI, pool *pgxpool.Pool) (string, func() error) {
			session, err := a.sessions.CreateAdHocSession(ctx, a.circle, a.teacher)
			if err != nil {
				a.t.Fatal(err)
			}
			store := sessions.NewSessionRepository(pool)
			store.SetAttendanceLifecycle(attendance.NewRepository(pool))
			live, err := sessions.NewServiceWithRoomKey(store, a.media, rbac.NewRepository(pool), []byte("closure-test-room-key"))
			if err != nil {
				a.t.Fatal(err)
			}
			return session.ID, func() error {
				_, _, err := live.StartSession(ctx, a.teacher, session.ID)
				return err
			}
		}, auth.ErrAccountActiveSession},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := newExcuseAPI(t)
			session, write := tc.write(a, a.poolWithDeadlockTimeout("10min"))
			accounts := auth.NewSessionRepository(a.poolWithDeadlockTimeout("3s"))
			accounts.SetManagerNoticeProjector(notifications.ProjectManagerDeletionNotice)
			attempts := 0
			accounts.SetNotificationTransactionWrapper(func(tx pgx.Tx) pgx.Tx { attempts++; return tx })
			firebase := &identityRemovals{pool: a.Pool}

			// The write holds the circle and waits for the session. The closure
			// then holds the account and waits for the circle.
			gate, gatekeeper := lockRow(t, a.Pool, `SELECT pg_backend_pid() FROM sessions WHERE id=$1::uuid FOR UPDATE`, session)
			written, closed := make(chan error, 1), make(chan error, 1)
			go func() { written <- write() }()
			writer := a.waiterOn(gatekeeper)
			go func() {
				_, err := auth.NewAccountDeletionService(accounts, firebase).DeleteManager(ctx, a.teacher, time.Now(),
					[]auth.SupervisorHandoff{{CircleID: uuid.MustParse(a.circle), SupervisorUserID: uuid.MustParse(a.supervisor)}})
				closed <- err
			}()
			a.waiterOn(writer)
			if err := gate.Commit(ctx); err != nil {
				t.Fatal(err)
			}

			if err := <-written; err != nil {
				t.Fatalf("%s: %v", tc.name, err)
			}
			if err := <-closed; !errors.Is(err, tc.want) {
				t.Fatalf("closure = %v, want %v", err, tc.want)
			}
			if attempts != 2 {
				t.Fatalf("closure ran %d times, want a deadlock and one retry", attempts)
			}
			archived := a.count(`SELECT count(*) FROM notifications WHERE type='circle_archived'`)
			if tc.want != nil {
				if len(firebase.committed) != 0 || archived != 0 {
					t.Fatalf("a refused closure removed %d identities and sent %d notices", len(firebase.committed), archived)
				}
				return
			}
			firebase.expectOneAfterCommit(t)
			if archived != 3 {
				t.Fatalf("archive notices = %d, want one for each other member", archived)
			}
			a.expectEffective(session, "excused")
		})
	}
}

// A student's closure never locks a circle, so no current write closes the cycle.
// The other side here is artificial: it takes the student's device session before
// the account.
func TestAccountClosure_StudentRetriesOnceAfterADeadlock(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	accounts := auth.NewSessionRepository(a.poolWithDeadlockTimeout("3s"))
	device := auth.Session{ID: uuid.NewString(), UserID: a.student, LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)}
	if err := accounts.CreateSession(ctx, device); err != nil {
		t.Fatal(err)
	}
	other, backend := lockRow(t, a.poolWithDeadlockTimeout("10min"), `SELECT pg_backend_pid() FROM user_sessions WHERE session_id=$1::uuid FOR UPDATE`, device.ID)
	closed := make(chan error, 1)
	go func() {
		_, err := accounts.CloseAccount(ctx, a.student, auth.AccountClosure{Kind: auth.ClosureDeletion})
		closed <- err
	}()
	a.waiterOn(backend)
	// The closure holds the account and waits for the device session, so this
	// lock is granted only after PostgreSQL cancels the closure.
	if _, err := other.Exec(ctx, `SELECT 1 FROM users WHERE id=$1::uuid FOR KEY SHARE`, a.student); err != nil {
		t.Fatal(err)
	}
	if err := other.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-closed; err != nil {
		t.Fatalf("closure after the deadlock: %v", err)
	}
	if got := a.count(`SELECT count(*) FROM users u WHERE u.id=$1::uuid AND u.erase_after IS NOT NULL
		AND NOT EXISTS (SELECT 1 FROM user_sessions s WHERE s.user_id = u.id)`, a.student); got != 1 {
		t.Fatal("the retried closure did not close the account and end its sessions")
	}
}
