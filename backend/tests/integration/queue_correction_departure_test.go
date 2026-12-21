//go:build integration

package integration

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/google/uuid"
)

// gradedTurn seeds one completed An-Naba-An-Nas turn in an ended session whose
// grades stay editable, and returns the session, the entry and its version.
func gradedTurn(t *testing.T, a *excuseAPI) (session, entry string, version int64) {
	t.Helper()
	session = a.endedSession()
	recitation := a.Recite(testsupport.Recitation{SessionID: session, StudentID: a.student, Surah: 78, From: 1, ToSurah: 114, To: 6, Grade: "good", Notes: "FIRST-NOTE", CompletedAt: time.Now().Add(-time.Minute)})
	if err := a.Pool.QueryRow(context.Background(), `
		SELECT e.id::text, e.version
		FROM recitation_queue_entries e JOIN memorization_progress m ON m.queue_entry_id = e.id
		WHERE m.id = $1::uuid`, recitation).Scan(&entry, &version); err != nil {
		t.Fatalf("load graded turn: %v", err)
	}
	a.Exec(`UPDATE sessions SET queue_grade_correction = 'audited_any_time' WHERE id = $1::uuid`, session)
	return session, entry, version
}

// gradeEntry sends the grade correction request as user.
func gradeEntry(a *excuseAPI, user, session, entry, body string) *httptest.ResponseRecorder {
	repo := queue.NewQueueRepository(a.Pool)
	mux := http.NewServeMux()
	mux.HandleFunc("PATCH /s/{sessionId}/{entryId}", queue.NewHandler(repo, queue.NewRoundService(repo), queue.NewTurnService(repo), nil, nil).GradeEntry)
	req := httptest.NewRequest(http.MethodPatch, "/s/"+session+"/"+entry, strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: user}))
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func TestGradeCorrection_WaitingWhileSupervisorLeaves_StaysHiddenFromThem(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	session, entry, version := gradedTurn(t, a)
	tx, pid := lockRow(t, a.Pool, `SELECT pg_backend_pid() FROM sessions WHERE id = $1::uuid FOR UPDATE`, session)
	done := make(chan *httptest.ResponseRecorder, 1)
	go func() {
		done <- gradeEntry(a, a.teacher, session, entry, `{"grade":"repeat","notes":"LATER-NOTE","expected_entry_version":`+strconv.FormatInt(version, 10)+`}`)
	}()
	a.waiterOn(pid)
	a.Leave(a.circle, a.supervisor)
	if err := tx.Commit(ctx); err != nil {
		t.Fatalf("release session: %v", err)
	}
	if rec := <-done; rec.Code != http.StatusOK {
		t.Fatalf("correction = %d %s", rec.Code, rec.Body.String())
	}

	rec := a.get(a.supervisor, "/circles/"+a.circle+"/progress/"+a.student+"/sessions")
	if rec.Code != http.StatusOK {
		t.Fatalf("former supervisor reads history = %d %s", rec.Code, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), "LATER-NOTE") || !strings.Contains(rec.Body.String(), `"updated_after_access":true`) {
		t.Fatalf("former supervisor sees a later correction: %s", rec.Body.String())
	}
}

func TestGradeCorrection_SupervisorRemovedWhileWaiting_ChangesNothing(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	session, entry, version := gradedTurn(t, a)
	tx, pid := lockRow(t, a.Pool, `SELECT pg_backend_pid() FROM sessions WHERE id = $1::uuid FOR UPDATE`, session)
	done := make(chan *httptest.ResponseRecorder, 1)
	go func() {
		done <- gradeEntry(a, a.supervisor, session, entry, `{"grade":"repeat","expected_entry_version":`+strconv.FormatInt(version, 10)+`}`)
	}()
	a.waiterOn(pid)
	a.Leave(a.circle, a.supervisor)
	if err := tx.Commit(ctx); err != nil {
		t.Fatalf("release session: %v", err)
	}
	if rec := <-done; rec.Code != http.StatusConflict {
		t.Fatalf("removed supervisor's correction = %d %s", rec.Code, rec.Body.String())
	}
	if got := a.count(`SELECT count(*) FROM recitation_grade_changes WHERE queue_entry_id = $1::uuid`, entry); got != 0 {
		t.Fatalf("grade changes = %d, want 0", got)
	}
}

func TestGrade_StudentWhoBecameSupervisor_CannotSetTheirOwn(t *testing.T) {
	ctx := context.Background()

	t.Run("correction", func(t *testing.T) {
		a := newExcuseAPI(t)
		session, entry, version := gradedTurn(t, a)
		a.Exec(`UPDATE circle_members SET role = 'supervisor' WHERE circle_id = $1::uuid AND user_id = $2::uuid`, a.circle, a.student)
		for _, change := range []string{`"grade":"excellent"`, `"notes":"MINE"`} {
			if rec := gradeEntry(a, a.student, session, entry, `{`+change+`,"expected_entry_version":`+strconv.FormatInt(version, 10)+`}`); rec.Code != http.StatusForbidden {
				t.Fatalf("own correction %s = %d %s, want 403", change, rec.Code, rec.Body.String())
			}
		}
		if got := a.count(`SELECT count(*) FROM recitation_grade_changes WHERE queue_entry_id = $1::uuid`, entry); got != 0 {
			t.Fatalf("grade changes = %d, want 0", got)
		}
	})

	t.Run("completion", func(t *testing.T) {
		a := newExcuseAPI(t)
		session := a.startAdHoc()
		turns, entry := recitingTurn(a, session)
		a.Exec(`UPDATE circle_members SET role = 'supervisor' WHERE circle_id = $1::uuid AND user_id = $2::uuid`, a.circle, entry.StudentID)
		repo := queue.NewQueueRepository(a.Pool)
		mux := http.NewServeMux()
		mux.HandleFunc("PUT /s/{sessionId}/{entryId}", queue.NewHandler(repo, queue.NewRoundService(repo), turns, nil, nil).UpdateEntryStatus)
		req := httptest.NewRequest(http.MethodPut, "/s/"+session+"/"+entry.ID, strings.NewReader(`{"status":"completed","grade":"excellent","expected_entry_version":`+strconv.FormatInt(entry.Version, 10)+`}`))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Idempotency-Key", uuid.NewString())
		req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: entry.StudentID}))
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusForbidden {
			t.Fatalf("own completion = %d %s, want 403", rec.Code, rec.Body.String())
		}
		grade := queue.Grade("excellent")
		if _, err := turns.Complete(ctx, entry.ID, entry.Version, a.teacher, &grade, nil, nil); err != nil {
			t.Fatalf("the teacher completes the same turn: %v", err)
		}
	})
}

func TestGradeCorrection_NoteLimitCountsCharacters(t *testing.T) {
	a := newExcuseAPI(t)
	session, entry, version := gradedTurn(t, a)
	send := func(length int) int {
		return gradeEntry(a, a.teacher, session, entry, `{"notes":"`+strings.Repeat("\u0645", length)+`","expected_entry_version":`+strconv.FormatInt(version, 10)+`}`).Code
	}
	if code := send(501); code != http.StatusUnprocessableEntity {
		t.Fatalf("501 Arabic letters = %d, want 422", code)
	}
	if code := send(500); code != http.StatusOK {
		t.Fatalf("500 Arabic letters = %d, want 200", code)
	}
}

func TestClosedStudent_TakesNoPartInLaterSessions(t *testing.T) {
	ctx := context.Background()
	for _, policy := range []string{"all_active_students", "present_at_activation"} {
		t.Run(policy, func(t *testing.T) {
			a := newExcuseAPI(t)
			if _, err := auth.NewSessionRepository(a.Pool).CloseAccount(ctx, a.student, auth.AccountClosure{Kind: auth.ClosureDeactivation}); err != nil {
				t.Fatalf("close account: %v", err)
			}
			session := a.startAdHoc()
			a.Exec(`UPDATE sessions SET queue_population_policy = $2 WHERE id = $1::uuid`, session, policy)
			a.Exec(`INSERT INTO session_participant_presence (session_id, user_id, first_joined_at, is_currently_present)
				VALUES ($1::uuid, $2::uuid, NOW(), TRUE)`, session, a.student)
			lastSurah := 114
			round, err := queue.NewRoundService(queue.NewQueueRepository(a.Pool)).Prepare(ctx, queue.PrepareRoundInput{
				SessionID: session, Type: "new_memorization", SurahID: 78, FromAyah: 1, ToSurahID: &lastSurah, ToAyah: 6, GradingRequired: true, CreatedBy: a.teacher})
			if err != nil {
				t.Fatalf("prepare round: %v", err)
			}
			if round.Lifecycle != queue.RoundLifecycleActive {
				t.Fatalf("round lifecycle = %s, want active", round.Lifecycle)
			}
			if got := a.count(`SELECT count(*) FROM recitation_queue_entries WHERE queue_id = $1::uuid AND student_id = $2::uuid`, round.ID, a.student); got != 0 {
				t.Errorf("closed student has %d turns, want 0", got)
			}
			a.end(session)
			if list := a.get(a.teacher, "/sessions/"+session+"/attendance").Body.String(); strings.Contains(list, a.student) {
				t.Errorf("closed student is on a later attendance list: %s", list)
			}
		})
	}
}

// prepareRound prepares an An-Naba round in the teacher's name.
func prepareRound(a *excuseAPI, session string, preorder ...string) queue.Round {
	a.t.Helper()
	round, err := queue.NewRoundService(queue.NewQueueRepository(a.Pool)).Prepare(context.Background(), queue.PrepareRoundInput{
		SessionID: session, Type: "new_memorization", SurahID: 78, FromAyah: 1, ToAyah: 40, GradingRequired: true, CreatedBy: a.teacher, Preorder: preorder})
	if err != nil {
		a.t.Fatalf("prepare round: %v", err)
	}
	return round
}

// recitingTurn starts the first turn of a graded round in an active session.
func recitingTurn(a *excuseAPI, session string) (*queue.TurnService, queue.QueueEntry) {
	a.t.Helper()
	ctx := context.Background()
	a.Exec(`UPDATE sessions SET queue_population_policy = 'all_active_students' WHERE id = $1::uuid`, session)
	round := prepareRound(a, session)
	turns := queue.NewTurnService(queue.NewQueueRepository(a.Pool))
	selected, err := turns.Advance(ctx, round.ID, round.Version)
	if err != nil {
		a.t.Fatalf("advance: %v", err)
	}
	entry, err := turns.Start(ctx, *selected.SelectedEntryID, 1, a.teacher)
	if err != nil {
		a.t.Fatalf("start turn: %v", err)
	}
	return turns, entry
}

func TestTurnCompletion_SupervisorRemovedWhileWaiting_RecordsNothing(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	session := a.startAdHoc()
	turns, entry := recitingTurn(a, session)
	tx, pid := lockRow(t, a.Pool, `SELECT pg_backend_pid() FROM sessions WHERE id = $1::uuid FOR UPDATE`, session)
	done := make(chan error, 1)
	go func() {
		grade := queue.Grade("repeat")
		_, err := turns.Complete(ctx, entry.ID, entry.Version, a.supervisor, &grade, nil, nil)
		done <- err
	}()
	a.waiterOn(pid)
	a.Leave(a.circle, a.supervisor)
	if err := tx.Commit(ctx); err != nil {
		t.Fatalf("release session: %v", err)
	}
	var refused *queue.QueueError
	if err := <-done; !errors.As(err, &refused) || refused.Code != queue.QueueErrorCodeInvalidTransition {
		t.Fatalf("removed supervisor's completion = %v, want an invalid transition", err)
	}
	if got := a.count(`SELECT count(*) FROM memorization_progress WHERE queue_entry_id = $1::uuid`, entry.ID); got != 0 {
		t.Fatalf("progress rows = %d, want 0", got)
	}
}

func TestStudentClosingDuringPopulation_IsLeftOut(t *testing.T) {
	ctx := context.Background()
	// closeWhile commits the student's closure only once run waits for it.
	closeWhile := func(a *excuseAPI, run func()) {
		tx, pid := lockRow(a.t, a.Pool, `SELECT pg_backend_pid() FROM users WHERE id = $1::uuid FOR UPDATE`, a.student)
		if _, err := tx.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, a.student); err != nil {
			a.t.Fatalf("close account: %v", err)
		}
		done := make(chan struct{})
		go func() { defer close(done); run() }()
		a.waiterOn(pid)
		if err := tx.Commit(ctx); err != nil {
			a.t.Fatalf("commit closure: %v", err)
		}
		<-done
	}

	for _, policy := range []string{"all_active_students", "present_at_activation"} {
		t.Run("round with "+policy, func(t *testing.T) {
			a := newExcuseAPI(t)
			session := a.startAdHoc()
			a.join(session, a.student)
			a.Exec(`UPDATE sessions SET queue_population_policy = $2 WHERE id = $1::uuid`, session, policy)
			closeWhile(a, func() {
				if _, err := queue.NewRoundService(queue.NewQueueRepository(a.Pool)).Prepare(ctx, queue.PrepareRoundInput{
					SessionID: session, Type: "revision", SurahID: 78, FromAyah: 1, ToAyah: 40, CreatedBy: a.teacher}); err != nil {
					t.Errorf("prepare round: %v", err)
				}
			})
			if got := a.count(`SELECT count(*) FROM recitation_queue_entries WHERE student_id = $1::uuid`, a.student); got != 0 {
				t.Fatalf("closed student has %d turns, want 0", got)
			}
		})
	}

	t.Run("session start", func(t *testing.T) {
		a := newExcuseAPI(t)
		session, err := a.sessions.CreateAdHocSession(ctx, a.circle, a.teacher)
		if err != nil {
			t.Fatalf("create session: %v", err)
		}
		closeWhile(a, func() {
			if _, _, err := a.live.StartSession(ctx, a.teacher, session.ID); err != nil {
				t.Errorf("start session: %v", err)
			}
		})
		if got := a.count(`SELECT count(*) FROM session_attendance WHERE user_id = $1::uuid`, a.student); got != 0 {
			t.Fatalf("closed student has %d attendance rows, want 0", got)
		}
	})
}

func TestPreparedOrder_CanBeChangedAfterAStudentIsGone(t *testing.T) {
	ctx := context.Background()
	for name, goes := range map[string]func(a *excuseAPI) error{
		"closed the account": func(a *excuseAPI) error {
			_, err := auth.NewSessionRepository(a.Pool).CloseAccount(ctx, a.student, auth.AccountClosure{Kind: auth.ClosureDeletion})
			return err
		},
		"left the circle": func(a *excuseAPI) error { a.Leave(a.circle, a.student); return nil },
	} {
		t.Run(name, func(t *testing.T) {
			a := newExcuseAPI(t)
			first, second := a.User("First"), a.User("Second")
			a.Join(a.circle, first, "student")
			a.Join(a.circle, second, "student")
			session, err := a.sessions.CreateAdHocSession(ctx, a.circle, a.teacher)
			if err != nil {
				t.Fatalf("create session: %v", err)
			}
			round := prepareRound(a, session.ID, a.student, first, second)
			if err := goes(a); err != nil {
				t.Fatalf("student goes: %v", err)
			}
			repo := queue.NewQueueRepository(a.Pool)
			state, err := repo.LoadQueueState(ctx, round.ID, queue.Viewer{UserID: a.teacher, IsManager: true})
			if err != nil {
				t.Fatalf("load queue: %v", err)
			}
			var listed []string
			for _, candidate := range state.Preorder {
				listed = append(listed, candidate.StudentID)
			}
			if !slices.Equal(listed, []string{first, second}) {
				t.Fatalf("listed order = %v, want the two remaining students", listed)
			}
			slices.Reverse(listed)
			if _, err := queue.NewRoundService(repo).Reorder(ctx, round.ID, a.teacher, round.Version, listed); err != nil {
				t.Fatalf("reorder the listed students: %v", err)
			}
		})
	}
}
