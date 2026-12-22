//go:build integration

package integration

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/jackc/pgx/v5"
)

// whileBlocked runs a request that must wait for the open change, then finishes
// and commits the change, and returns the response.
func (a *excuseAPI) whileBlocked(change func(tx pgx.Tx), request func() *httptest.ResponseRecorder, finish ...func(tx pgx.Tx)) *httptest.ResponseRecorder {
	a.t.Helper()
	ctx := context.Background()
	tx, err := a.Pool.Begin(ctx)
	if err != nil {
		a.t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	var backend int
	if err := tx.QueryRow(ctx, `SELECT pg_backend_pid()`).Scan(&backend); err != nil {
		a.t.Fatal(err)
	}
	change(tx)
	done := make(chan *httptest.ResponseRecorder, 1)
	go func() { done <- request() }()
	a.waitUntilBlockedBy(a.t, backend, done)
	for _, step := range finish {
		step(tx)
	}
	if err := tx.Commit(ctx); err != nil {
		a.t.Fatal(err)
	}
	return <-done
}

func (a *excuseAPI) changeIn(sql string, args ...any) func(pgx.Tx) {
	return func(tx pgx.Tx) {
		a.t.Helper()
		if _, err := tx.Exec(context.Background(), sql, args...); err != nil {
			a.t.Fatal(err)
		}
	}
}

func TestExcuseRace_EveryWriteWaitsForAccessChanges(t *testing.T) {
	demote := `UPDATE circle_members SET role='student' WHERE circle_id=$1::uuid AND user_id=$2::uuid`
	promote := `UPDATE circle_members SET role='supervisor' WHERE circle_id=$1::uuid AND user_id=$2::uuid`
	remove := `DELETE FROM circle_members WHERE circle_id=$1::uuid AND user_id=$2::uuid`
	// Account closure locks the account FOR UPDATE before it changes the row.
	closeAccount := `WITH closing AS (SELECT id FROM users WHERE id=$2::uuid AND $1::uuid IS NOT NULL FOR UPDATE)
		UPDATE users SET deleted_at=NOW() FROM closing WHERE users.id=closing.id`
	archive := `UPDATE circles SET is_archived=TRUE WHERE id=$1::uuid AND $2::uuid IS NOT NULL`
	for _, tc := range []struct {
		name, change                string
		staff                       bool
		submitting, editing, decide int
	}{
		{"reviewer loses the role", demote, true, 0, 0, http.StatusNotFound},
		{"reviewer is removed", remove, true, 0, 0, http.StatusNotFound},
		{"reviewer closes the account", closeAccount, true, 0, 0, http.StatusNotFound},
		{"circle is archived", archive, true, http.StatusForbidden, http.StatusForbidden, http.StatusConflict},
		{"student becomes a supervisor", promote, false, http.StatusForbidden, http.StatusForbidden, 0},
		{"student is removed", remove, false, http.StatusForbidden, http.StatusForbidden, 0},
		{"student closes the account", closeAccount, false, http.StatusForbidden, http.StatusForbidden, 0},
	} {
		for _, target := range []string{"session", "date"} {
			t.Run(tc.name+" with a "+target, func(t *testing.T) {
				a := newExcuseAPI(t)
				existing, next := sessionTarget(a.endedSession()), sessionTarget(a.endedSession())
				if target == "date" {
					schedule := a.mondays()
					existing, next = dateTarget(schedule, excuseMonday), dateTarget(schedule, excuseMonday.AddDate(0, 0, 7))
				}
				request := a.submit(existing)
				person := a.student
				if tc.staff {
					person = a.supervisor
				}
				for _, write := range []struct {
					want int
					run  func() *httptest.ResponseRecorder
				}{
					{tc.submitting, func() *httptest.ResponseRecorder { return a.trySubmit(a.student, next, "Reason") }},
					{tc.editing, func() *httptest.ResponseRecorder { return a.tryEdit(a.student, request.ID, "Edited", 1) }},
					{tc.decide, func() *httptest.ResponseRecorder { return a.tryDecide(a.supervisor, request.ID, "approved", 1) }},
				} {
					if write.want == 0 {
						continue
					}
					a.expect(a.whileBlocked(a.changeIn(tc.change, a.circle, person), write.run), write.want)
					a.Exec(`UPDATE circles SET is_archived=FALSE WHERE id=$1::uuid`, a.circle)
					a.Exec(`UPDATE users SET deleted_at=NULL WHERE id=$1::uuid`, person)
					a.Leave(a.circle, person)
					a.Join(a.circle, person, map[bool]string{true: "supervisor", false: "student"}[tc.staff])
				}
				if a.count(`SELECT count(*) FROM attendance_excuse_requests`) != 1 || a.decisions(request.ID) != 0 {
					t.Fatal("a refused write was stored")
				}
			})
		}
	}
}

func TestExcuseRace_ErasureDuringAnEditLeavesNoReason(t *testing.T) {
	a := newExcuseAPI(t)
	request := a.submit(sessionTarget(a.endedSession()))
	a.whileBlocked(a.changeIn(`WITH closing AS (SELECT id FROM users WHERE id=$1::uuid FOR UPDATE)
		UPDATE users SET deleted_at=NOW(), erase_after=NOW(), erased_at=NOW() FROM closing WHERE users.id=closing.id`, a.student), func() *httptest.ResponseRecorder {
		return a.tryEdit(a.student, request.ID, "Too late", request.Version)
	})
	if got := a.count(`SELECT count(*) FROM attendance_excuse_requests WHERE reason IS NOT NULL`); got != 0 {
		t.Fatalf("%d reasons survive the erasure", got)
	}
}

func TestExcuseRace_ConcurrentDecisions(t *testing.T) {
	a := newExcuseAPI(t)
	for _, second := range []string{"approved", "rejected"} {
		t.Run("approved against "+second, func(t *testing.T) {
			a.t = t
			session := a.endedSession()
			request := a.submit(sessionTarget(session))
			before := a.notices(a.student, "excuse_decided")
			codes := make([]int, 2)
			a.together(
				func() { codes[0] = a.tryDecide(a.teacher, request.ID, "approved", request.Version).Code },
				func() { codes[1] = a.tryDecide(a.supervisor, request.ID, second, request.Version).Code },
			)
			final := a.read(a.teacher, request.ID)
			if a.decisions(request.ID) != 1 || final.Version != request.Version+1 || a.notices(a.student, "excuse_decided") != before+1 {
				t.Fatalf("codes %v left %+v, want exactly one decision", codes, final)
			}
			if second == "approved" && (codes[0] != http.StatusOK || codes[1] != http.StatusOK) {
				t.Fatalf("equal decisions = %v, want both accepted", codes)
			}
			if second == "rejected" && codes[0]+codes[1] != http.StatusOK+http.StatusConflict {
				t.Fatalf("opposite decisions = %v, want one conflict", codes)
			}
			a.expectEffective(session, map[attendance.ExcuseStatus]string{"approved": "excused", "rejected": "absent"}[final.Status])
		})
	}
}

func (a *excuseAPI) together(runs ...func()) {
	var group sync.WaitGroup
	for _, run := range runs {
		group.Add(1)
		go func() {
			defer group.Done()
			run()
		}()
	}
	group.Wait()
}

// Without a session, only the request row orders an edit and a decision.
func TestExcuseRace_DecisionRefusesAnEditCommittedWhileItWaited(t *testing.T) {
	a := newExcuseAPI(t)
	request := a.submit(dateTarget(a.mondays(), excuseMonday))
	rec := a.whileBlocked(a.changeIn(`UPDATE attendance_excuse_requests SET reason = 'New text', version = version + 1 WHERE id = $1::uuid`, request.ID), func() *httptest.ResponseRecorder {
		return a.tryDecide(a.teacher, request.ID, "approved", request.Version)
	})
	a.expect(rec, http.StatusConflict)
	if a.decisions(request.ID) != 0 {
		t.Fatal("the reviewer decided on text they had not seen")
	}
}

func TestExcuseRace_ConcurrentSubmissionsCreateOneRequest(t *testing.T) {
	a := newExcuseAPI(t)
	target := dateTarget(a.mondays(), excuseMonday)
	codes := make([]int, 6)
	runs := make([]func(), len(codes))
	for i := range runs {
		reason := map[bool]string{true: "First", false: "Second"}[i%2 == 0]
		runs[i] = func() { codes[i] = a.trySubmit(a.student, target, reason).Code }
	}
	a.together(runs...)
	created := 0
	for _, code := range codes {
		if code == http.StatusCreated {
			created++
		} else if code != http.StatusConflict {
			t.Fatalf("codes = %v", codes)
		}
	}
	if created != 3 || a.count(`SELECT count(*) FROM attendance_excuse_requests`) != 1 || a.notices(a.teacher, "excuse_requested") != 1 {
		t.Fatalf("codes = %v, want one request and one notice", codes)
	}
}

// The approval and the ending commit in either order; the absence must be
// excused exactly once.
func TestExcuseRace_ApprovalDuringTheEnding(t *testing.T) {
	a := newExcuseAPI(t)
	for range 10 {
		session := a.startAdHoc()
		request := a.submit(sessionTarget(session))
		a.together(
			func() { a.tryDecide(a.teacher, request.ID, "approved", request.Version) },
			func() { a.end(session) },
			func() { _ = a.attendance.Finalize(context.Background(), session) },
		)
		a.finalizeAgain(session)
		if got := a.read(a.teacher, request.ID); got.Status != "approved" {
			t.Fatalf("request = %+v", got)
		}
		a.expectEffective(session, "excused")
		if got := a.count(`SELECT count(*) FROM attendance_corrections WHERE session_id=$1::uuid`, session); got != 1 {
			t.Fatalf("corrections = %d, want 1", got)
		}
	}
}

func TestExcuseRace_WriteDuringAnOccurrenceStartUsesTheNewSession(t *testing.T) {
	for _, write := range []string{"submit", "edit", "decide"} {
		t.Run(write, func(t *testing.T) {
			a := newExcuseAPI(t)
			schedule := a.mondays()
			target := dateTarget(schedule, excuseMonday)
			var request attendance.ExcuseRequest
			if write != "submit" {
				request = a.submit(target)
			}
			starting, release := make(chan struct{}), make(chan struct{})
			a.media.ensure = func() { close(starting); <-release }
			started := make(chan string, 1)
			go func() { started <- a.startOccurrence(schedule, excuseMonday) }()
			<-starting
			done := make(chan *httptest.ResponseRecorder, 1)
			go func() {
				switch write {
				case "submit":
					done <- a.trySubmit(a.student, target, "PRIVATE-CANARY")
				case "edit":
					done <- a.tryEdit(a.student, request.ID, "Edited", request.Version)
				default:
					done <- a.tryDecide(a.teacher, request.ID, "approved", request.Version)
				}
			}()
			select {
			case rec := <-done:
				t.Fatalf("%s did not wait for the start: %d", write, rec.Code)
			case <-time.After(300 * time.Millisecond):
			}
			close(release)
			session := <-started
			want := map[string]int{"submit": http.StatusCreated}[write]
			if want == 0 {
				want = http.StatusOK
			}
			result := a.decode(<-done, want)
			if !result.IsApplicable {
				t.Fatalf("%s = %+v", write, result)
			}
			if write != "decide" {
				a.decide(result, "approved")
			}
			a.end(session)
			a.expectEffective(session, "excused")
		})
	}
}

// Session start locks the circle and then the session. A write that waits for
// the circle must not hold the session, or PostgreSQL could cancel the start.
func TestExcuseRace_WritesLockTheCircleBeforeTheSession(t *testing.T) {
	for _, write := range []string{"submit", "edit", "decision", "correction"} {
		t.Run(write, func(t *testing.T) {
			a := newExcuseAPI(t)
			session := a.endedSession()
			request := a.submit(sessionTarget(session))
			rec := a.whileBlocked(a.changeIn(`SELECT 1 FROM circles WHERE id = $1::uuid FOR UPDATE`, a.circle), func() *httptest.ResponseRecorder {
				switch write {
				case "submit":
					return a.trySubmit(a.classmate, sessionTarget(session), "Ill")
				case "edit":
					return a.tryEdit(a.student, request.ID, "Edited", request.Version)
				case "decision":
					return a.tryDecide(a.teacher, request.ID, "approved", request.Version)
				default:
					return a.send(a.teacher, http.MethodPatch, "/sessions/"+session+"/attendance/"+a.student, map[string]any{"status": "late", "reason": "Late"})
				}
			}, a.changeIn(`SELECT 1 FROM sessions WHERE id = $1::uuid FOR UPDATE NOWAIT`, session))
			if rec.Code != http.StatusOK && rec.Code != http.StatusCreated {
				t.Fatalf("%s after the start = %d, body %s", write, rec.Code, rec.Body.String())
			}
		})
	}
}

// Membership changes lock users before the circle, the opposite of an excuse or
// a correction. These writes must never wait for that user lock: the wait is one
// half of a deadlock.
func TestExcuseRace_WritesDoNotWaitForMembershipUserLocks(t *testing.T) {
	a := newExcuseAPI(t)
	session := a.endedSession()
	err := rbac.NewRepository(a.Pool).WithinTransaction(context.Background(), func(tx rbac.Store) error {
		for _, user := range []string{a.teacher, a.student} {
			if err := tx.LockUser(context.Background(), user); err != nil {
				return err
			}
		}
		done := make(chan struct{})
		go func() {
			defer close(done)
			request := a.submit(sessionTarget(session))
			a.expect(a.tryDecide(a.teacher, request.ID, "approved", request.Version), http.StatusOK)
			a.expect(a.send(a.teacher, http.MethodPatch, "/sessions/"+session+"/attendance/"+a.student, map[string]any{"status": "late", "reason": "Late"}), http.StatusOK)
		}()
		select {
		case <-done:
			return nil
		case <-time.After(10 * time.Second):
			return errors.New("the write waits for a membership change")
		}
	})
	if err != nil {
		t.Fatal(err)
	}
}

// Closing an account locks the user exclusively before the circle. PostgreSQL
// cancels the decision, which must succeed on its retry.
//
// PostgreSQL checks a wait for a deadlock once, when its deadlock_timeout
// passes, and cancels the side that checks. The decision waits first, so with
// equal timeouts a removal that blocks after the decision's check is the side
// cancelled. The decision checks after 5s, long after the removal blocks, and
// the removal never checks within the test.
func TestExcuseRace_DecisionsRetryOnceAfterADeadlock(t *testing.T) {
	ctx := context.Background()
	for _, write := range []string{"decision", "correction"} {
		t.Run(write, func(t *testing.T) {
			a := newExcuseAPIWithDeadlockTimeout(t, "5s")
			session := a.endedSession()
			request := a.submit(sessionTarget(session))
			removal, err := a.poolWithDeadlockTimeout("30s").Begin(ctx)
			if err != nil {
				t.Fatal(err)
			}
			defer func() { _ = removal.Rollback(ctx) }()
			var backend int
			if err := removal.QueryRow(ctx, `SELECT pg_backend_pid() FROM users WHERE id=$1::uuid FOR UPDATE`, a.teacher).Scan(&backend); err != nil {
				t.Fatal(err)
			}
			done := make(chan *httptest.ResponseRecorder, 1)
			go func() {
				if write == "decision" {
					done <- a.tryDecide(a.teacher, request.ID, "approved", request.Version)
					return
				}
				done <- a.send(a.teacher, http.MethodPatch, "/sessions/"+session+"/attendance/"+a.student, map[string]any{"status": "excused", "reason": "Deadlock"})
			}()
			a.waitUntilBlockedBy(t, backend, done)
			deadlocks := a.count(`SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()`)
			if _, err := removal.Exec(ctx, `SELECT id FROM circles WHERE id=$1::uuid FOR UPDATE`, a.circle); err != nil {
				t.Fatalf("the removing side was cancelled instead: %v", err)
			}
			if err := removal.Commit(ctx); err != nil {
				t.Fatal(err)
			}
			a.expect(<-done, http.StatusOK)
			a.expectEffective(session, "excused")
			if got := a.count(`SELECT count(*) FROM attendance_corrections WHERE session_id=$1::uuid`, session); got != 1 {
				t.Fatalf("corrections = %d, want 1", got)
			}
			deadline := time.Now().Add(5 * time.Second)
			for a.count(`SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()`) == deadlocks {
				if time.Now().After(deadline) {
					t.Fatal("no deadlock happened, so the retry was not tested")
				}
				time.Sleep(50 * time.Millisecond)
			}
		})
	}
}
