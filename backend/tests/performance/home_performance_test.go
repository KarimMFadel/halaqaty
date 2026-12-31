//go:build integration

package performance

import (
	"context"
	"slices"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/home"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

const (
	homeCircles          = 10
	homeStudents         = 30
	homeCircleSessions   = 250
	homeTurnsPerSession  = 2
	homeSessionsPerSurah = 5
	homePerformanceLimit = 500 * time.Millisecond
	homeSamples          = 20
)

// homeWorld is one teacher with 10 circles of 30 students, who each recited
// 500 times over about two years.
type homeWorld struct {
	*testsupport.ProgressFixture
	teacher, student string
}

func newHomeWorld(t *testing.T) *homeWorld {
	t.Helper()
	w := &homeWorld{ProgressFixture: testsupport.NewProgressFixture(t)}
	w.teacher = w.User("Teacher")
	for range homeCircles {
		circle := w.Circle("Circle", w.teacher)
		for range homeStudents {
			w.student = w.User("Student")
			w.Join(circle, w.student, "student")
		}
	}
	w.Exec(`UPDATE circle_members SET joined_at = NOW() - INTERVAL '3 years'`)
	w.Exec(`INSERT INTO sessions (circle_id, created_by, status, actual_start, actual_end, created_at)
		SELECT c.id, c.teacher_id, 'ended', at, at + INTERVAL '1 hour', at
		FROM circles c, generate_series(1, $1::int) n, LATERAL (SELECT NOW() - n * INTERVAL '3 days' AS at) moment`, homeCircleSessions)
	w.Exec(`INSERT INTO session_attendance (session_id, user_id, roster_source, base_status, effective_status, finalized_at)
		SELECT s.id, m.user_id, 'start_snapshot', 'present', 'present', s.actual_end
		FROM sessions s JOIN circle_members m ON m.circle_id = s.circle_id AND m.role = 'student'`)
	// Without statistics, the joins below take minutes.
	w.Exec(`ANALYZE sessions, circle_members, session_attendance`)
	w.Exec(`INSERT INTO recitation_queue (session_id, round_number, round_type, surah_id, from_ayah, to_ayah, grading_required, lifecycle, created_by)
		SELECT id, n, 'new_memorization', 78 + ((dense_rank() OVER (PARTITION BY circle_id ORDER BY actual_start))::int / $2::int + n * 3 + dense_rank() OVER (ORDER BY circle_id) * 4) % 37, 1, 3, TRUE, 'finalized', created_by
		FROM sessions, generate_series(1, $1::int) n`, homeTurnsPerSession, homeSessionsPerSurah)
	w.Exec(`ANALYZE recitation_queue`)
	w.Exec(`INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, grade, completed_at, resolved_by, created_at, updated_at)
		SELECT q.id, m.user_id, row_number() OVER (PARTITION BY q.id), 'completed',
		       (ARRAY['repeat', 'needs_review', 'acceptable', 'good', 'excellent'])[1 + (row_number() OVER ())::int % 5],
		       s.actual_start + INTERVAL '10 minutes', s.created_by, s.actual_start, s.actual_start
		FROM recitation_queue q JOIN sessions s ON s.id = q.session_id JOIN circle_members m ON m.circle_id = s.circle_id AND m.role = 'student'`)
	w.Exec(`ANALYZE recitation_queue_entries`)
	w.Exec(`INSERT INTO memorization_progress (student_id, circle_id, session_id, queue_entry_id, surah_id, surah_name, from_ayah, to_ayah, type, grade, date, created_at, updated_at)
		SELECT e.student_id, s.circle_id, s.id, e.id, r.id, r.name_arabic, 1, r.ayah_count, q.round_type, e.grade, e.completed_at::date, e.completed_at, e.completed_at
		FROM recitation_queue_entries e JOIN recitation_queue q ON q.id = e.queue_id JOIN sessions s ON s.id = q.session_id JOIN quran_surahs r ON r.id = q.surah_id`)
	w.Exec(`ANALYZE`)
	return w
}

func TestHomePerformance_AnswerWithinLimit(t *testing.T) {
	if testing.Short() {
		t.Skip("large data; run without -short")
	}
	w := newHomeWorld(t)
	service := home.NewService(home.NewSources(w.Pool))
	for name, person := range map[string]string{"teacher of ten circles": w.teacher, "student": w.student} {
		if _, err := service.Get(context.Background(), person); err != nil {
			t.Fatal(err)
		}
		samples := make([]time.Duration, homeSamples)
		for i := range samples {
			started := time.Now()
			if _, err := service.Get(context.Background(), person); err != nil {
				t.Fatal(err)
			}
			samples[i] = time.Since(started)
		}
		slices.Sort(samples)
		p95 := samples[homeSamples*95/100-1]
		t.Logf("%s: median %s, p95 %s", name, samples[homeSamples/2], p95)
		if p95 > homePerformanceLimit {
			t.Errorf("%s: p95 %s, want at most %s", name, p95, homePerformanceLimit)
		}
	}
}
