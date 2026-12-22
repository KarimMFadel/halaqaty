//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// assessmentCall is one POST to the assessment endpoint.
type assessmentCall struct{ caller, circle, student, surah, outcome, key string }

func (a *progressAPI) assess(call assessmentCall) *httptest.ResponseRecorder {
	path := "/circles/" + call.circle + "/progress/" + call.student + "/surahs/" + call.surah + "/assessments"
	return a.request(http.MethodPost, call.caller, path, `{"outcome":"`+call.outcome+`"}`, call.key)
}

func (a *progressAPI) countAssessments(t *testing.T) int {
	t.Helper()
	var count int
	if err := a.Pool.QueryRow(context.Background(), `SELECT COUNT(*) FROM surah_assessments`).Scan(&count); err != nil {
		t.Fatalf("count assessments: %v", err)
	}
	return count
}

func decodeAssessment(t *testing.T, rec *httptest.ResponseRecorder) progress.Assessment {
	t.Helper()
	var got progress.Assessment
	if err := json.Unmarshal(rec.Body.Bytes(), &got); rec.Code != http.StatusCreated || err != nil {
		t.Fatalf("status %d, decode error %v, body %s; want 201", rec.Code, err, rec.Body.String())
	}
	return got
}

// QS 8: approval at partial coverage.
func TestAssessment_ApprovalKeepsRecordedCoverage(t *testing.T) {
	a := newProgressAPI(t)
	teacher, student := a.User("Ustadh"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, student, "student")
	// 70 of Al-Baqarah's 286 Ayahs.
	a.Recite(testsupport.Recitation{SessionID: a.Session(circle, a.daysBefore(3)), StudentID: student, Surah: 2, From: 1, To: 70, Grade: "repeat", CompletedAt: a.daysBefore(3)})

	stored := decodeAssessment(t, a.assess(assessmentCall{teacher, circle, student, "2", "memorized", "approve"}))
	if *stored.TeacherName != "Ustadh" || stored.CircleID != circle || stored.SurahID != 2 || stored.Outcome != progress.OutcomeMemorized || time.Since(stored.AssessedAt) > time.Minute {
		t.Fatalf("assessment = %+v", stored)
	}
	got := readProgress[progress.SurahDetail](t, a, student, "/students/me/progress/surahs/2")
	if got.Surah.Status != progress.StatusMemorized || got.Surah.CoveredAyahs != 70 || len(got.Recitations) != 1 || *got.Recitations[0].Grade != "repeat" {
		t.Fatalf("surah = %+v with %d recitations, want memorized at 70 Ayahs and an unchanged grade", got.Surah, len(got.Recitations))
	}
	if len(got.Assessments) != 1 || got.Assessments[0].ID != stored.ID || *got.Assessments[0].TeacherName != "Ustadh" {
		t.Fatalf("assessments = %+v, want the stored one", got.Assessments)
	}
}

// QS 43: a weak grade after the approval never takes it back.
func TestAssessment_MemorizedSurvivesALaterRepeatGrade(t *testing.T) {
	a := newProgressAPI(t)
	teacher, student := a.User("Teacher"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, student, "student")
	a.Assess(circle, student, teacher, 2, "memorized", a.daysBefore(5))
	a.Recite(testsupport.Recitation{SessionID: a.Session(circle, a.daysBefore(1)), StudentID: student, Surah: 2, From: 1, To: 70, Grade: "repeat", CompletedAt: a.daysBefore(1)})

	got := readProgress[progress.SurahDetail](t, a, student, "/students/me/progress/surahs/2")
	if len(got.Recitations) != 1 || *got.Recitations[0].Grade != "repeat" || got.Surah.Status != progress.StatusMemorized {
		t.Fatalf("status = %s with recitations %+v, want memorized after the repeat grade", got.Surah.Status, got.Recitations)
	}
}

// QS 9: the latest decision wins overall, and each circle keeps its own.
func TestAssessment_CirclesDisagree(t *testing.T) {
	a := newProgressAPI(t)
	first, second, student := a.User("First"), a.User("Second"), a.User("Student")
	one, two := a.Circle("One", first), a.Circle("Two", second)
	a.Join(one, student, "student")
	a.Join(two, student, "student")
	a.Assess(one, student, first, 1, "memorized", time.Date(2026, 3, 1, 18, 0, 0, 0, time.UTC))
	a.Assess(two, student, second, 1, "needs_revision", time.Date(2026, 3, 10, 18, 0, 0, 0, time.UTC))

	cases := []struct {
		name, caller, path string
		want               progress.SurahStatus
	}{
		{"student, combined", student, "/students/me/progress", progress.StatusNeedsRecap},
		{"student, first circle", student, "/students/me/progress?circle_id=" + one, progress.StatusMemorized},
		{"first teacher, combined", first, "/circles/" + one + "/progress/" + student + "?scope=all", progress.StatusNeedsRecap},
		{"first teacher, own circle", first, "/circles/" + one + "/progress/" + student, progress.StatusMemorized},
		{"second teacher, own circle", second, "/circles/" + two + "/progress/" + student, progress.StatusNeedsRecap},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := readProgress[progress.QuranMap](t, a, tc.caller, tc.path).Surahs[0].Status; got != tc.want {
				t.Fatalf("status %s, want %s", got, tc.want)
			}
		})
	}
}

// QS 44: full coverage only suggests, and only to someone who may assess.
func TestAssessment_IsSuggestedToTheTeacherOnly(t *testing.T) {
	a := newProgressAPI(t)
	teacher, supervisor, student := a.User("Teacher"), a.User("Supervisor"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, supervisor, "supervisor")
	a.Join(circle, student, "student")
	a.Recite(testsupport.Recitation{SessionID: a.Session(circle, a.daysBefore(3)), StudentID: student, Surah: 1, From: 1, To: 7, Grade: "excellent", CompletedAt: a.daysBefore(3)})

	path := "/circles/" + circle + "/progress/" + student + "/surahs/1"
	for caller, suggested := range map[string]bool{teacher: true, supervisor: false, student: false} {
		got := readProgress[progress.SurahDetail](t, a, caller, path)
		if got.AssessmentSuggested != suggested || got.CanAssess != suggested || got.Surah.Status != progress.StatusInProgress {
			t.Errorf("suggested %v, can assess %v, status %s; want %v and in progress", got.AssessmentSuggested, got.CanAssess, got.Surah.Status, suggested)
		}
	}
	decodeAssessment(t, a.assess(assessmentCall{teacher, circle, student, "1", "deferred", "later"}))
	if readProgress[progress.SurahDetail](t, a, teacher, path).AssessmentSuggested {
		t.Error("still suggested after the teacher deferred")
	}
}

func TestAssessment_RetriesAreSafe(t *testing.T) {
	a := newProgressAPI(t)
	teacher, colleague, student, classmate := a.User("Teacher"), a.User("Colleague"), a.User("Student"), a.User("Classmate")
	circle, other := a.Circle("Circle", teacher), a.Circle("Other", teacher)
	a.Join(circle, colleague, "teacher")
	for _, member := range []string{student, classmate} {
		a.Join(circle, member, "student")
		a.Join(other, member, "student")
	}
	original := assessmentCall{teacher, circle, student, "1", "memorized", "key"}

	// The same command at the same time, as after a lost response.
	responses := make([]*httptest.ResponseRecorder, 5)
	var wait sync.WaitGroup
	for i := range responses {
		wait.Add(1)
		go func() {
			defer wait.Done()
			responses[i] = a.assess(original)
		}()
	}
	wait.Wait()
	firstID := decodeAssessment(t, responses[0]).ID
	for _, rec := range responses {
		if id := decodeAssessment(t, rec).ID; id != firstID {
			t.Fatalf("retry returned assessment %s, want %s", id, firstID)
		}
	}

	// A newer decision does not change what a retry returns.
	newer := original
	newer.outcome, newer.key = "needs_revision", "second"
	decodeAssessment(t, a.assess(newer))
	if got := decodeAssessment(t, a.assess(original)); got.ID != firstID || got.Outcome != progress.OutcomeMemorized {
		t.Fatalf("retry = %+v, want the first assessment", got)
	}

	for name, call := range map[string]assessmentCall{
		"outcome": {teacher, circle, student, "1", "deferred", "key"},
		"surah":   {teacher, circle, student, "2", "memorized", "key"},
		"student": {teacher, circle, classmate, "1", "memorized", "key"},
		"circle":  {teacher, other, student, "1", "memorized", "key"},
	} {
		if rec := a.assess(call); rec.Code != http.StatusConflict {
			t.Errorf("same key with another %s: status %d, want 409", name, rec.Code)
		}
	}
	if count := a.countAssessments(t); count != 2 {
		t.Fatalf("%d assessments stored, want 2", count)
	}
	// Keys belong to one teacher.
	if got := decodeAssessment(t, a.assess(assessmentCall{colleague, circle, student, "1", "deferred", "key"})); *got.TeacherName != "Colleague" {
		t.Fatalf("colleague's assessment = %+v", got)
	}
}

func TestAssessment_RefusalStoresNothing(t *testing.T) {
	a := newProgressAPI(t)
	teacher, supervisor, student := a.User("Teacher"), a.User("Supervisor"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, supervisor, "supervisor")
	a.Join(circle, student, "student")
	original := assessmentCall{teacher, circle, student, "1", "memorized", "key"}
	decodeAssessment(t, a.assess(original))
	a.Leave(circle, teacher)
	cases := []struct {
		name string
		call assessmentCall
		want int
	}{
		{"unknown outcome", assessmentCall{teacher, circle, student, "1", "perfect", "bad"}, http.StatusUnprocessableEntity},
		{"retry after leaving", original, http.StatusForbidden},
		{"supervisor", assessmentCall{supervisor, circle, student, "1", "memorized", "s"}, http.StatusForbidden},
		{"the student", assessmentCall{student, circle, student, "1", "memorized", "m"}, http.StatusForbidden},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if rec := a.assess(tc.call); rec.Code != tc.want {
				t.Fatalf("status %d, want %d", rec.Code, tc.want)
			}
			if count := a.countAssessments(t); count != 1 {
				t.Fatalf("%d assessments stored, want only the first", count)
			}
		})
	}
}

// The resolver still sees the old state in each case, so only the check inside
// the transaction can refuse.
func TestAssessment_WaitsForChangesInProgress(t *testing.T) {
	const teacherName, studentName = "Teacher", "Student"
	cases := []struct {
		name, sql, person string
	}{
		{"teacher removed", `DELETE FROM circle_members m USING profiles p WHERE p.user_id = m.user_id AND p.display_name = $1`, teacherName},
		{"teacher becomes supervisor", `UPDATE circle_members m SET role = 'supervisor' FROM profiles p WHERE p.user_id = m.user_id AND p.display_name = $1`, teacherName},
		{"student removed", `DELETE FROM circle_members m USING profiles p WHERE p.user_id = m.user_id AND p.display_name = $1`, studentName},
		{"circle archived", `UPDATE circles c SET is_archived = TRUE FROM profiles p WHERE p.user_id = c.teacher_id AND p.display_name = $1`, teacherName},
		// Account closure first locks the row FOR UPDATE.
		{"student account closed", `WITH closing AS (SELECT u.id FROM users u JOIN profiles p ON p.user_id = u.id WHERE p.display_name = $1 FOR UPDATE OF u)
			UPDATE users SET deleted_at = NOW() FROM closing WHERE users.id = closing.id`, studentName},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			a := newProgressAPI(t)
			teacher, student := a.User(teacherName), a.User(studentName)
			circle := a.Circle("Circle", teacher)
			a.Join(circle, student, "student")
			tx, blocker := a.beginBlocking(t, tc.sql, tc.person)
			done := make(chan *httptest.ResponseRecorder, 1)
			go func() { done <- a.assess(assessmentCall{teacher, circle, student, "1", "memorized", "key"}) }()
			a.waitUntilBlockedBy(t, blocker, done)
			if err := tx.Commit(context.Background()); err != nil {
				t.Fatalf("commit change: %v", err)
			}
			rec := <-done
			if count := a.countAssessments(t); rec.Code != http.StatusForbidden || count != 0 {
				t.Fatalf("status %d with %d assessments, want 403 and none", rec.Code, count)
			}
		})
	}
}

// The removal happens after the assessment's transaction began and before the
// assessment got its locks, so the person left first.
func TestAssessment_DatedAfterTheLocksItWaitedFor(t *testing.T) {
	a := newProgressAPI(t)
	teacher, supervisor, student := a.User("Teacher"), a.User("Supervisor"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, supervisor, "supervisor")
	a.Join(circle, student, "student")
	a.Attend(a.Session(circle, a.daysBefore(3)), student, "present")
	tx, blocker := a.beginBlocking(t, `SELECT 1 FROM circles WHERE id = $1::uuid FOR UPDATE`, circle)
	done := make(chan *httptest.ResponseRecorder, 1)
	go func() { done <- a.assess(assessmentCall{teacher, circle, student, "1", "memorized", "key"}) }()
	a.waitUntilBlockedBy(t, blocker, done)
	a.Leave(circle, supervisor)
	if err := tx.Commit(context.Background()); err != nil {
		t.Fatalf("release circle: %v", err)
	}
	decodeAssessment(t, <-done)

	got := readProgress[progress.SurahDetail](t, a, supervisor, "/circles/"+circle+"/progress/"+student+"/surahs/1")
	if len(got.Assessments) != 0 || got.Surah.Status != progress.StatusNotStarted {
		t.Fatalf("former supervisor sees %+v with status %s, want nothing", got.Assessments, got.Surah.Status)
	}
}

// Account closure locks accounts before circles. While the assessment waits for
// the first account it must hold nothing that closure needs next. The teacher is
// stored first with the higher ID, so storage order and ID order differ.
func TestAssessment_LocksAccountsInOrderBeforeTheCircle(t *testing.T) {
	a := newProgressAPI(t)
	const teacher, student = "ffffffff-0000-0000-0000-000000000000", "00000000-0000-0000-0000-000000000001"
	for _, id := range []string{teacher, student} {
		a.Exec(`INSERT INTO users (id, firebase_uid, email) VALUES ($1::uuid, $2, $2 || '@example.com')`, id, "fixed-"+id)
	}
	circle := a.Circle("Circle", teacher)
	a.Join(circle, student, "student")
	const lockAccount = `SELECT 1 FROM users WHERE id = $1::uuid FOR UPDATE NOWAIT`
	tx, blocker := a.beginBlocking(t, lockAccount, student)
	done := make(chan *httptest.ResponseRecorder, 1)
	go func() { done <- a.assess(assessmentCall{teacher, circle, student, "1", "memorized", "key"}) }()
	a.waitUntilBlockedBy(t, blocker, done)
	for _, lock := range []struct{ sql, id string }{
		{lockAccount, teacher},
		{`SELECT 1 FROM circles WHERE id = $1::uuid FOR UPDATE NOWAIT`, circle},
		{`SELECT 1 FROM circle_members WHERE circle_id = $1::uuid FOR UPDATE NOWAIT`, circle},
	} {
		if _, err := tx.Exec(context.Background(), lock.sql, lock.id); err != nil {
			t.Fatalf("waiting assessment already holds a later lock: %v", err)
		}
	}
	if err := tx.Commit(context.Background()); err != nil {
		t.Fatalf("release locks: %v", err)
	}
	decodeAssessment(t, <-done)
}

// beginBlocking runs one statement in an open transaction and returns that
// transaction with its backend ID.
func (a *progressAPI) beginBlocking(t *testing.T, sql, arg string) (pgx.Tx, int) {
	t.Helper()
	ctx := context.Background()
	tx, err := a.Pool.Begin(ctx)
	if err != nil {
		t.Fatalf("begin change: %v", err)
	}
	t.Cleanup(func() { _ = tx.Rollback(ctx) })
	if changed, err := tx.Exec(ctx, sql, arg); err != nil || changed.RowsAffected() != 1 {
		t.Fatalf("change %d rows: %v", changed.RowsAffected(), err)
	}
	var backend int
	if err := tx.QueryRow(ctx, `SELECT pg_backend_pid()`).Scan(&backend); err != nil {
		t.Fatalf("read backend: %v", err)
	}
	return tx, backend
}

func (a *progressAPI) waitUntilBlockedBy(t *testing.T, blocker int, done <-chan *httptest.ResponseRecorder) {
	t.Helper()
	deadline := time.After(10 * time.Second)
	for {
		var blocked bool
		if err := a.Pool.QueryRow(context.Background(), `SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE $1 = ANY(pg_blocking_pids(pid)))`, blocker).Scan(&blocked); err != nil {
			t.Fatalf("read blocked backends: %v", err)
		}
		if blocked {
			return
		}
		select {
		case rec := <-done:
			t.Fatalf("assessment did not wait: status %d", rec.Code)
		case <-deadline:
			t.Fatal("assessment neither finished nor waited")
		case <-time.After(10 * time.Millisecond):
		}
	}
}
