//go:build integration

package integration

import (
	"net/http"
	"reflect"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

func sessionRecitationsPath(circle, session string) string {
	return "/circles/" + circle + "/sessions/" + session + "/recitations"
}

// sessionTurns reduces each turn to its student's name, kind, and grade.
func (a *progressAPI) sessionTurns(t *testing.T, caller, circle, session string) []string {
	t.Helper()
	got := []string{}
	for _, turn := range readProgress[progress.SessionRecitationList](t, a, caller, sessionRecitationsPath(circle, session)).Data {
		text := turn.StudentName + " " + string(turn.Recitation.Type)
		if turn.Recitation.Grade != nil {
			text += " " + string(*turn.Recitation.Grade)
		}
		got = append(got, text)
	}
	return got
}

func TestSessionRecitations_OnlyCurrentStaffOfAnActiveCircle(t *testing.T) {
	w := newMatrixWorld(t)
	const missing = "00000000-0000-0000-0000-0000000000ff"
	path := sessionRecitationsPath(w.home, w.late)

	for name, caller := range map[string]string{"teacher": w.teacher, "supervisor": w.supervisor} {
		if got, want := w.sessionTurns(t, caller, w.home, w.late), 2; len(got) != want {
			t.Errorf("%s reads %v, want %d turns", name, got, want)
		}
	}
	for name, caller := range map[string]string{
		"a student who recited": w.student, "another student": w.newcomer, "former teacher": w.former,
		"teacher of another circle": w.otherTeacher, "stranger": w.stranger,
	} {
		if rec := w.get(caller, path); rec.Code != http.StatusForbidden {
			t.Errorf("%s: status %d, want 403", name, rec.Code)
		}
	}
	// The former teacher may read this older session's turns one student at a
	// time (F-007), but not as a summary.
	if rec := w.get(w.former, sessionRecitationsPath(w.home, w.early)); rec.Code != http.StatusForbidden {
		t.Errorf("former teacher, session before they left: status %d, want 403", rec.Code)
	}
	refused := w.get(w.teacher, sessionRecitationsPath(missing, w.late))
	if refused.Code != http.StatusForbidden || refused.Body.String() != w.get(w.stranger, path).Body.String() {
		t.Errorf("missing circle: status %d, body %s; want the stranger's refusal", refused.Code, refused.Body.String())
	}
	w.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, w.home)
	if rec := w.get(w.teacher, path); rec.Code != http.StatusForbidden {
		t.Errorf("archived circle: status %d, want 403", rec.Code)
	}
}

func TestSessionRecitations_ListsCompletedTurnsInOrder(t *testing.T) {
	a := newProgressAPI(t)
	teacher, maryam, yusuf, left := a.User("Teacher"), a.User("Maryam"), a.User("Yusuf"), a.User("Left")
	circle := a.Circle("Circle", teacher)
	for _, student := range []string{maryam, yusuf, left} {
		a.Join(circle, student, "student")
	}
	start := a.daysBefore(2)
	session := a.Session(circle, start)
	recite := func(session, student, kind, grade string, minute int) string {
		return a.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 67, From: 1, To: 15, Type: kind, Grade: grade, CompletedAt: start.Add(time.Duration(minute) * time.Minute)})
	}
	recite(session, maryam, "new_memorization", "", 20)
	corrected := recite(session, maryam, "revision", "excellent", 5)
	recite(session, left, "revision", "good", 10)
	recite(a.Session(circle, a.daysBefore(1)), yusuf, "revision", "good", 5)
	a.Regrade(corrected, "repeat", a.now)
	a.Leave(circle, left)
	for position, status := range []string{"skipped", "opted_out"} {
		a.Exec(`INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, resolved_by)
			SELECT id, $2::uuid, $3 + 2, $4, created_by FROM recitation_queue WHERE session_id = $1::uuid ORDER BY round_number LIMIT 1 OFFSET $3`, session, yusuf, position, status)
	}

	want := []string{"Maryam revision repeat", "Left revision good", "Maryam new_memorization"}
	if got := a.sessionTurns(t, teacher, circle, session); !reflect.DeepEqual(got, want) {
		t.Fatalf("turns = %v, want %v", got, want)
	}

	// A person erased without a kept name is left out, not listed without a name.
	a.Exec(`UPDATE users SET deleted_at = NOW(), erase_after = NOW(), erased_at = NOW() WHERE id = $1::uuid`, left)
	if got := a.sessionTurns(t, teacher, circle, session); !reflect.DeepEqual(got, []string{want[0], want[2]}) {
		t.Fatalf("turns after erasure = %v, want Maryam's two", got)
	}
}

func TestSessionRecitations_AreEmptyOutsideAnEndedSessionOfTheCircle(t *testing.T) {
	w := newMatrixWorld(t)
	elsewhere := w.Session(w.other, w.daysBefore(1))
	w.Recite(testsupport.Recitation{SessionID: elsewhere, StudentID: w.student, Surah: 3, From: 1, To: 5, CompletedAt: w.daysBefore(1)})
	quiet := w.Session(w.home, w.daysBefore(1))
	w.Exec(`UPDATE sessions SET status = 'active', actual_end = NULL WHERE id = $1::uuid`, w.early)

	for name, session := range map[string]string{
		"another circle's session": elsewhere, "a session without turns": quiet, "a session still running": w.early,
		"a session that does not exist": "00000000-0000-0000-0000-0000000000ff",
	} {
		rec := w.get(w.teacher, sessionRecitationsPath(w.home, session))
		if rec.Code != http.StatusOK || rec.Body.String() != "{\"data\":[]}\n" {
			t.Errorf("%s: status %d, body %q; want an empty list", name, rec.Code, rec.Body.String())
		}
	}
}
