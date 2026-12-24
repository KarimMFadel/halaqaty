//go:build integration

package integration

import (
	"context"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// assignedWorld has one student with an assignment set 10 days ago.
type assignedWorld struct {
	*progressAPI
	teacher, student, circle string
}

func newAssignedWorld(t *testing.T, a *progressAPI, body string) *assignedWorld {
	t.Helper()
	w := &assignedWorld{progressAPI: a}
	w.teacher, w.student = w.User("Teacher"), w.User("Student")
	w.circle = w.Circle("Circle", w.teacher)
	w.Join(w.circle, w.student, "student")
	w.mustAssign(t, w.teacher, w.circle, w.student, body)
	w.setAt(w.daysBefore(10))
	return w
}

func (w *assignedWorld) setAt(at time.Time) {
	w.Exec(`UPDATE next_assignments SET set_at = $1`, at)
}

// recite completes a turn in a session of the circle that started at the given
// instant.
func (w *assignedWorld) recite(started time.Time, r testsupport.Recitation) string {
	r.SessionID, r.StudentID = w.Session(w.circle, started), w.student
	r.CompletedAt = started.Add(30 * time.Minute)
	return w.Recite(r)
}

// open returns what staff see of the single assigned part: "" when it is done.
func (w *assignedWorld) open(t *testing.T) string {
	t.Helper()
	parts := w.circleParts(t, w.teacher, w.circle, w.student)
	if len(parts) == 0 {
		return ""
	}
	return parts[0]
}

const (
	mulkOpen = `new_memorization {"surah_id":67,"from_ayah":1,"to_ayah":15}`
	mulkRest = mulkOpen + ` / {"surah_id":67,"from_ayah":11,"to_ayah":15}`
)

func mulk(from, to int) testsupport.Recitation {
	return testsupport.Recitation{Surah: 67, From: from, To: to}
}

func TestAssignmentRest_FollowsWhatWasRecited(t *testing.T) {
	const across = `{"new_memorization":{"surah_id":67,"from_ayah":20,"to_surah_id":68,"to_ayah":10}}`
	const acrossOpen = `new_memorization {"surah_id":67,"from_ayah":20,"to_surah_id":68,"to_ayah":10}`
	of := func(r testsupport.Recitation, kind, grade string) testsupport.Recitation {
		r.Type, r.Grade = kind, grade
		return r
	}
	cases := []struct {
		name, assigned string
		turns          []testsupport.Recitation
		want           string
	}{
		{"nothing", assignMulk1to15, nil, mulkOpen},
		{"all", assignMulk1to15, []testsupport.Recitation{mulk(1, 15)}, ""},
		{"more than assigned", assignMulk1to15, []testsupport.Recitation{mulk(1, 30)}, ""},
		{"the start", assignMulk1to15, []testsupport.Recitation{mulk(1, 10)}, mulkRest},
		{"the end", assignMulk1to15, []testsupport.Recitation{mulk(11, 30)}, mulkOpen + ` / {"surah_id":67,"from_ayah":1,"to_ayah":10}`},
		{"the middle", assignMulk1to15, []testsupport.Recitation{mulk(5, 8)}, mulkOpen + ` / {"surah_id":67,"from_ayah":1,"to_ayah":15}`},
		{"elsewhere", assignMulk1to15, []testsupport.Recitation{mulk(16, 30)}, mulkOpen},
		{"two turns", assignMulk1to15, []testsupport.Recitation{mulk(1, 10), mulk(11, 15)}, ""},
		{"across Surahs, in part", across, []testsupport.Recitation{mulk(20, 25)}, acrossOpen + ` / {"surah_id":67,"from_ayah":26,"to_surah_id":68,"to_ayah":10}`},
		{"across Surahs, up to the next", across, []testsupport.Recitation{{Surah: 67, From: 20, ToSurah: 68, To: 2}}, acrossOpen + ` / {"surah_id":68,"from_ayah":3,"to_ayah":10}`},
		{"across Surahs, all", across, []testsupport.Recitation{mulk(20, 30), {Surah: 68, From: 1, To: 10}}, ""},
		{"another type", assignMulk1to15, []testsupport.Recitation{of(mulk(1, 15), "revision", "")}, mulkOpen},
		{"a test", assignMulk1to15, []testsupport.Recitation{of(mulk(1, 15), "test", "good")}, mulkOpen},
		{"graded repeat", assignMulk1to15, []testsupport.Recitation{of(mulk(1, 15), "new_memorization", "repeat")}, mulkOpen},
		{"graded needs review", assignMulk1to15, []testsupport.Recitation{of(mulk(1, 15), "new_memorization", "needs_review")}, ""},
	}
	a := newProgressAPI(t)
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			w := newAssignedWorld(t, a, tc.assigned)
			for i, turn := range tc.turns {
				w.recite(w.daysBefore(9-i), turn)
			}
			if got := w.open(t); got != tc.want {
				t.Fatalf("open = %q, want %q", got, tc.want)
			}
		})
	}
}

// Q6: only sessions that started after the part was set count.
func TestAssignmentRest_AppliesFromTheNextSession(t *testing.T) {
	w := newAssignedWorld(t, newProgressAPI(t), assignMulk1to15)
	started := w.daysBefore(9)
	session := w.Session(w.circle, started)
	reciteIn := func(session string, at time.Time) {
		r := mulk(1, 15)
		r.SessionID, r.StudentID, r.CompletedAt = session, w.student, at
		w.Recite(r)
	}

	w.setAt(started.Add(5 * time.Minute))
	reciteIn(session, started.Add(20*time.Minute))
	if got := w.open(t); got != mulkOpen {
		t.Fatalf("set after the session started, before the first turn: open = %q", got)
	}
	w.setAt(started.Add(25 * time.Minute))
	reciteIn(session, started.Add(30*time.Minute))
	if got := w.open(t); got != mulkOpen {
		t.Fatalf("set during a turn: open = %q", got)
	}
	reciteIn(session, started.Add(50*time.Minute))
	if got := w.open(t); got != mulkOpen {
		t.Fatalf("a second round the same evening closed it: open = %q", got)
	}
	restarted := started.Add(70 * time.Minute)
	reciteIn(w.Session(w.circle, restarted), restarted.Add(10*time.Minute))
	if got := w.open(t); got != "" {
		t.Fatalf("a session started later the same evening: open = %q, want done", got)
	}
}

func TestAssignmentRest_IgnoresOtherCircles(t *testing.T) {
	w := newAssignedWorld(t, newProgressAPI(t), assignMulk1to15)
	other := w.Circle("Other", w.teacher)
	w.Join(other, w.student, "student")
	turn := mulk(1, 15)
	turn.SessionID, turn.StudentID, turn.CompletedAt = w.Session(other, w.daysBefore(5)), w.student, w.daysBefore(5)
	w.Recite(turn)
	if got := w.open(t); got != mulkOpen {
		t.Fatalf("open = %q, want the whole part", got)
	}
}

func TestAssignmentRest_SettingTheSameRangeOpensItAgain(t *testing.T) {
	w := newAssignedWorld(t, newProgressAPI(t), assignMulk1to15)
	w.recite(w.daysBefore(5), mulk(1, 15))
	if got := w.open(t); got != "" {
		t.Fatalf("open = %q, want done", got)
	}
	w.mustAssign(t, w.teacher, w.circle, w.student, assignMulk1to15)
	if got := w.open(t); got != mulkOpen {
		t.Fatalf("open = %q, want it open again", got)
	}
}

func TestAssignmentRest_FollowsAGradeCorrection(t *testing.T) {
	w := newAssignedWorld(t, newProgressAPI(t), assignMulk1to15)
	turn := mulk(1, 15)
	turn.Grade = "good"
	recitation := w.recite(w.daysBefore(5), turn)
	w.Regrade(recitation, "repeat", w.daysBefore(4))
	if got := w.open(t); got != mulkOpen {
		t.Fatalf("corrected to repeat: open = %q, want the whole part", got)
	}
	w.Regrade(recitation, "excellent", w.daysBefore(3))
	if got := w.open(t); got != "" {
		t.Fatalf("corrected from repeat: open = %q, want done", got)
	}
}

func TestAssignmentRest_StudentGetsTheSameRest(t *testing.T) {
	w := newAssignedWorld(t, newProgressAPI(t), assignMulk1to15)
	w.recite(w.daysBefore(5), mulk(1, 10))
	if mine := w.myAssignments(t, w.student); len(mine) != 1 || partRanges(mine[0].Parts)[0] != mulkRest {
		t.Fatalf("my assignments = %+v, want %s", mine, mulkRest)
	}
}

// 30 students with three parts and 30 turns each.
func TestAssignmentRest_AFullCircleIsFast(t *testing.T) {
	a := newProgressAPI(t)
	teacher := a.User("Teacher")
	circle := a.Circle("Circle", teacher)
	for i := range 30 {
		student := a.User(fmt.Sprintf("Student %d", i))
		a.Join(circle, student, "student")
		a.Exec(`INSERT INTO next_assignments (circle_id, student_id, part, surah_id, from_ayah, to_surah_id, to_ayah, set_at)
			SELECT $1::uuid, $2::uuid, part, 2, 1, 4, 100, $3 FROM unnest(ARRAY['new_memorization', 'revision', 'old_revision']) AS part`,
			circle, student, a.daysBefore(800))
		a.Recite(testsupport.Recitation{SessionID: a.Session(circle, a.daysBefore(700)), StudentID: student, Surah: 2, From: 1, To: 100, CompletedAt: a.daysBefore(700)})
	}
	// Every student recites in every round.
	a.Exec(`INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, completed_at)
		SELECT q.id, m.user_id, 1000 + row_number() OVER (PARTITION BY q.id ORDER BY m.user_id), 'completed', NOW()
		FROM recitation_queue q CROSS JOIN circle_members m WHERE m.role = 'student'
		ON CONFLICT DO NOTHING`)
	a.Exec(`INSERT INTO memorization_progress (student_id, circle_id, session_id, queue_entry_id, surah_id, surah_name, from_ayah, to_ayah, type, date)
		SELECT e.student_id, $1::uuid, q.session_id, e.id, 2, 'x', 1 + e.position % 200, 5 + e.position % 200, 'new_memorization', NOW()
		FROM recitation_queue_entries e JOIN recitation_queue q ON q.id = e.queue_id ON CONFLICT DO NOTHING`, circle)

	start := time.Now()
	rec := a.get(teacher, "/circles/"+circle+"/assignments")
	if took := time.Since(start); rec.Code != http.StatusOK || took > 500*time.Millisecond {
		t.Fatalf("status %d in %s, want 200 within 500ms", rec.Code, took)
	}
	var turns int
	if err := a.Pool.QueryRow(context.Background(), `SELECT COUNT(*) FROM memorization_progress`).Scan(&turns); err != nil || turns != 900 {
		t.Fatalf("%d turns, %v; want 900", turns, err)
	}
}
