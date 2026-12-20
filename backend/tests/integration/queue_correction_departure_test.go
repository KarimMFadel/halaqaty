//go:build integration

package integration

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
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
