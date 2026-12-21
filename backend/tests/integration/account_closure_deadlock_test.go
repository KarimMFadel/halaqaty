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

// Attendance and session start lock the circle and then need the account. The
// closure must wait for them instead of closing a cycle: it holds the account
// with a lock they can pass, and takes the strong one after the circle.
func TestAccountClosure_OwnerWaitsWithoutADeadlock(t *testing.T) {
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
		}, auth.ErrOwnedCircleActiveSession},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := newExcuseAPI(t)
			session, write := tc.write(a, a.poolWithDeadlockTimeout("10min"))
			accounts := auth.NewSessionRepository(a.poolWithDeadlockTimeout("3s"))
			accounts.EnableStaffClosure(notifications.ProjectAccountClosureNotice)
			attempts := 0
			accounts.SetNotificationTransactionWrapper(func(tx pgx.Tx) pgx.Tx { attempts++; return tx })

			// The write holds the circle and waits for the session. The closure
			// then holds the account and waits for the circle.
			gate, gatekeeper := lockRow(t, a.Pool, `SELECT pg_backend_pid() FROM sessions WHERE id=$1::uuid FOR UPDATE`, session)
			written, closed := make(chan error, 1), make(chan error, 1)
			go func() { written <- write() }()
			writer := a.waiterOn(gatekeeper)
			go func() {
				_, err := accounts.CloseAccount(ctx, a.teacher, auth.AccountClosure{Kind: auth.ClosureDeactivation, ArchiveCircleIDs: []uuid.UUID{uuid.MustParse(a.circle)}})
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
			if attempts != 1 {
				t.Fatalf("closure ran %d times, want once with no deadlock", attempts)
			}
			archived := a.count(`SELECT count(*) FROM notifications WHERE type='circle_archived'`)
			if tc.want != nil {
				if archived != 0 {
					t.Fatalf("a refused closure sent %d notices", archived)
				}
				return
			}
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

// CQ18: whichever side wins, the owner's account and circle move together. Each
// run uses a new owner, and the short timeout turns a deadlock into a quick
// failure or retry instead of a hang.
func TestAccountClosure_RacesLeaveNoMixedState(t *testing.T) {
	const runs = 100
	type race struct {
		write func(context.Context) error
		// settles means that the write may take the circle away from the owner.
		settles bool
	}
	start := func(a *excuseAPI, _ *pgxpool.Pool, owner, circle string) race {
		session, err := a.sessions.CreateAdHocSession(context.Background(), circle, owner)
		if err != nil {
			a.t.Fatal(err)
		}
		return race{write: func(ctx context.Context) error {
			_, _, err := a.live.StartSession(ctx, owner, session.ID)
			return err
		}}
	}
	for _, tc := range []struct {
		name    string
		prepare func(a *excuseAPI, pool *pgxpool.Pool, owner, circle string) race
	}{
		{"session start", start},
		{"membership change", func(a *excuseAPI, pool *pgxpool.Pool, owner, circle string) race {
			a.Exec(`UPDATE circle_members SET role = 'teacher' WHERE circle_id = $1::uuid AND user_id = $2::uuid`, circle, a.supervisor)
			return race{settles: true, write: func(ctx context.Context) error {
				_, err := rbac.NewService(rbac.NewRepository(pool), nil).AssignRole(ctx, a.supervisor, circle, owner, "student")
				return err
			}}
		}},
		{"transfer acceptance", func(a *excuseAPI, pool *pgxpool.Pool, owner, circle string) race {
			circles := rbac.NewService(rbac.NewRepository(pool), nil)
			transfer, err := circles.CreateOwnershipTransfer(context.Background(), owner, circle, a.supervisor)
			if err != nil {
				a.t.Fatal(err)
			}
			return race{settles: true, write: func(ctx context.Context) error {
				_, err := circles.AcceptOwnershipTransfer(ctx, a.supervisor, transfer.ID)
				return err
			}}
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := newExcuseAPI(t) // before Parallel, because schema names come from the clock
			t.Parallel()
			pool := a.poolWithDeadlockTimeout("50ms")
			accounts := auth.NewSessionRepository(pool)
			accounts.EnableStaffClosure(notifications.ProjectAccountClosureNotice)
			ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
			defer cancel()
			closures := 0
			for run := range runs {
				owner := a.User("Owner")
				circle := a.Circle("Race", owner)
				a.Join(circle, a.supervisor, "supervisor")
				r := tc.prepare(a, pool, owner, circle)
				var closeErr, writeErr error
				// A growing head start for the closure lets each side win some runs.
				runTogether(func() { closeErr = closeOwner(ctx, accounts, owner, circle) }, func() {
					time.Sleep(time.Duration(run%20) * time.Millisecond)
					writeErr = r.write(ctx)
				})

				closed := a.count(`SELECT count(*) FROM users WHERE id = $1::uuid AND deleted_at IS NOT NULL`, owner) == 1
				archived := a.count(`SELECT count(*) FROM circles WHERE id = $1::uuid AND is_archived AND teacher_id = $2::uuid`, circle, owner) == 1
				moved := a.count(`SELECT count(*) FROM circles WHERE id = $1::uuid AND teacher_id <> $2::uuid`, circle, owner) == 1
				active := a.count(`SELECT count(*) FROM sessions WHERE circle_id = $1::uuid AND status = 'active'`, circle) == 1
				if closeErr == nil {
					closures++
					if !closed || !archived || active || writeErr == nil {
						t.Fatalf("run %d: closed=%t archived=%t active=%t write=%v after a successful closure", run, closed, archived, active, writeErr)
					}
					continue
				}
				want := auth.ErrOwnedCircleActiveSession
				if r.settles {
					want = auth.ErrCirclesUnsettled
				}
				if !errors.Is(closeErr, want) || writeErr != nil || closed || archived || moved != r.settles || active == r.settles {
					t.Fatalf("run %d: closed=%t archived=%t moved=%t active=%t closure=%v write=%v after a refused closure", run, closed, archived, moved, active, closeErr, writeErr)
				}
			}
			if closures == 0 || closures == runs {
				t.Errorf("the closure won %d of %d races, want both sides to win some", closures, runs)
			}
		})
	}
	t.Run("second owner", func(t *testing.T) {
		a := newExcuseAPI(t)
		t.Parallel()
		accounts := auth.NewSessionRepository(a.poolWithDeadlockTimeout("50ms"))
		accounts.EnableStaffClosure(notifications.ProjectAccountClosureNotice)
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
		defer cancel()
		for run := range runs {
			first, second := a.User("First"), a.User("Second")
			firstCircle, secondCircle := a.Circle("First", first), a.Circle("Second", second)
			a.Join(firstCircle, second, "supervisor")
			a.Join(secondCircle, first, "supervisor")
			var firstErr, secondErr error
			runTogether(func() { firstErr = closeOwner(ctx, accounts, first, firstCircle) }, func() { secondErr = closeOwner(ctx, accounts, second, secondCircle) })
			if firstErr != nil || secondErr != nil {
				t.Fatalf("run %d: closures = %v and %v, want both to finish", run, firstErr, secondErr)
			}
			if got := a.count(`SELECT count(*) FROM users u JOIN circles c ON c.teacher_id = u.id WHERE u.id = ANY($1::uuid[]) AND u.deleted_at IS NOT NULL AND c.is_archived`, []string{first, second}); got != 2 {
				t.Fatalf("run %d: %d owners closed with an archived circle, want 2", run, got)
			}
		}
	})
}

func closeOwner(ctx context.Context, accounts *auth.SessionRepository, owner, circle string) error {
	_, err := accounts.CloseAccount(ctx, owner, auth.AccountClosure{Kind: auth.ClosureDeactivation, ArchiveCircleIDs: []uuid.UUID{uuid.MustParse(circle)}})
	return err
}
