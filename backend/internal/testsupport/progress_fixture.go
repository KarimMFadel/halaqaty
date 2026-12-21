//go:build integration

package testsupport

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// ProgressFixture seeds sessions, recitations, attendance, and assessments
// directly, because progress rules depend on exact past instants that the
// services never let a caller choose.
type ProgressFixture struct {
	t    *testing.T
	Pool *pgxpool.Pool
	seq  int
}

// NewProgressFixture migrates an isolated schema with every migration. It
// skips the test when DATABASE_URL is not set.
func NewProgressFixture(t *testing.T) *ProgressFixture {
	t.Helper()
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		t.Skip("DATABASE_URL is not set; progress tests require PostgreSQL")
	}
	schema := fmt.Sprintf("test_progress_%d", time.Now().UnixNano())
	config, err := pgxpool.ParseConfig(dbURL)
	if err != nil {
		t.Fatalf("parse DATABASE_URL: %v", err)
	}
	config.ConnConfig.RuntimeParams["search_path"] = schema
	pool, err := pgxpool.NewWithConfig(context.Background(), config)
	if err != nil {
		t.Fatalf("open progress pool: %v", err)
	}
	f := &ProgressFixture{t: t, Pool: pool}
	t.Cleanup(func() {
		if _, err := pool.Exec(context.Background(), "DROP SCHEMA IF EXISTS "+pgx.Identifier{schema}.Sanitize()+" CASCADE"); err != nil {
			t.Errorf("drop progress schema: %v", err)
		}
		pool.Close()
	})
	f.Exec("CREATE SCHEMA " + pgx.Identifier{schema}.Sanitize())
	f.migrate()
	return f
}

func (f *ProgressFixture) migrate() {
	f.t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		f.t.Fatal("locate migrations")
	}
	files, err := filepath.Glob(filepath.Join(filepath.Dir(source), "..", "..", "migrations", "*.up.sql"))
	if err != nil || len(files) == 0 {
		f.t.Fatalf("list migrations: %d files, %v", len(files), err)
	}
	sort.Strings(files)
	for _, file := range files {
		sql, err := os.ReadFile(file)
		if err != nil {
			f.t.Fatalf("read migration: %v", err)
		}
		if _, err := f.Pool.Exec(context.Background(), string(sql)); err != nil {
			f.t.Fatalf("apply %s: %v", filepath.Base(file), err)
		}
	}
}

// Exec runs one statement and fails the test on error.
func (f *ProgressFixture) Exec(sql string, args ...any) {
	f.t.Helper()
	if _, err := f.Pool.Exec(context.Background(), sql, args...); err != nil {
		f.t.Fatalf("progress fixture: %v\n%s", err, sql)
	}
}

func (f *ProgressFixture) insert(sql string, args ...any) string {
	f.t.Helper()
	var id string
	if err := f.Pool.QueryRow(context.Background(), sql+" RETURNING id::text", args...).Scan(&id); err != nil {
		f.t.Fatalf("progress fixture: %v\n%s", err, sql)
	}
	return id
}

func (f *ProgressFixture) next() int {
	f.seq++
	return f.seq
}

// User creates an account whose profile carries the given display name.
func (f *ProgressFixture) User(name string) string {
	f.t.Helper()
	n := f.next()
	id := f.insert(`INSERT INTO users (firebase_uid, email) VALUES ($1, $2)`, fmt.Sprintf("uid-%d", n), fmt.Sprintf("user-%d@example.com", n))
	f.Exec(`INSERT INTO profiles (user_id, display_name) VALUES ($1::uuid, $2)
		ON CONFLICT (user_id) DO UPDATE SET display_name = EXCLUDED.display_name`, id, name)
	return id
}

// Circle creates a circle and makes the given user its current teacher.
func (f *ProgressFixture) Circle(name, teacherID string) string {
	f.t.Helper()
	id := f.insert(`INSERT INTO circles (name, teacher_id, invite_code) VALUES ($1, $2::uuid, $3)`, name, teacherID, fmt.Sprintf("HLQ-%04d", f.next()))
	f.Join(id, teacherID, "teacher")
	return id
}

// Join adds a current member.
func (f *ProgressFixture) Join(circleID, userID, role string) {
	f.t.Helper()
	f.Exec(`INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, $3)`, circleID, userID, role)
}

// Leave removes a current member.
func (f *ProgressFixture) Leave(circleID, userID string) {
	f.t.Helper()
	f.Exec(`DELETE FROM circle_members WHERE circle_id = $1::uuid AND user_id = $2::uuid`, circleID, userID)
}

// FormerStaff records a finished staff period that ended at the given instant.
func (f *ProgressFixture) FormerStaff(circleID, userID string, endedAt time.Time) {
	f.t.Helper()
	f.Exec(`INSERT INTO circle_staff_periods (circle_id, user_id, role, started_at, ended_at, source)
		VALUES ($1::uuid, $2::uuid, 'teacher', $3, $4, 'membership')`, circleID, userID, endedAt.AddDate(0, -1, 0), endedAt)
}

// Session creates a one-hour ended session.
func (f *ProgressFixture) Session(circleID string, start time.Time) string {
	f.t.Helper()
	return f.insert(`INSERT INTO sessions (circle_id, created_by, status, actual_start, actual_end, created_at)
		SELECT id, teacher_id, 'ended', $2, $3, $2 FROM circles WHERE id = $1::uuid`, circleID, start, start.Add(time.Hour))
}

// Recitation describes one completed turn. Grade may be empty. ToSurah is zero
// for a range in one Surah; otherwise To is an Ayah of that Surah.
type Recitation struct {
	SessionID, StudentID string
	Surah, From, To      int
	ToSurah              int
	Type, Grade, Notes   string
	CompletedAt          time.Time
}

// Recite stores a completed turn and returns its progress record ID.
func (f *ProgressFixture) Recite(r Recitation) string {
	f.t.Helper()
	if r.Type == "" {
		r.Type = "new_memorization"
	}
	round := f.insert(`INSERT INTO recitation_queue (session_id, round_number, round_type, surah_id, from_ayah, to_ayah, grading_required, lifecycle, created_by, to_surah_id)
		SELECT id, $2, $3, $4, $5, $6, $7::text <> '', 'finalized', created_by, NULLIF($8::int, 0) FROM sessions WHERE id = $1::uuid`,
		r.SessionID, f.next(), r.Type, r.Surah, r.From, r.To, r.Grade, r.ToSurah)
	entry := f.insert(`INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, grade, teacher_notes, completed_at, resolved_by, created_at, updated_at)
		SELECT id, $2::uuid, 1, 'completed', NULLIF($3, ''), NULLIF($4, ''), $5, created_by, $5, $5 FROM recitation_queue WHERE id = $1::uuid`,
		round, r.StudentID, r.Grade, r.Notes, r.CompletedAt)
	return f.insert(`INSERT INTO memorization_progress (student_id, circle_id, session_id, queue_entry_id, surah_id, surah_name, from_ayah, to_ayah, type, grade, notes, date, created_at, updated_at, to_surah_id)
		SELECT $2::uuid, s.circle_id, s.id, $3::uuid, q.id, q.name_arabic, $5, $6, $7, NULLIF($8, ''), NULLIF($9, ''), $10::timestamptz::date, $10, $10, NULLIF($11::int, 0)
		FROM sessions s, quran_surahs q WHERE s.id = $1::uuid AND q.id = $4`,
		r.SessionID, r.StudentID, entry, r.Surah, r.From, r.To, r.Type, r.Grade, r.Notes, r.CompletedAt, r.ToSurah)
}

// Regrade applies a grade correction with its history row at the given instant.
func (f *ProgressFixture) Regrade(recitationID, grade string, at time.Time) {
	f.t.Helper()
	f.Exec(`INSERT INTO recitation_grade_changes (queue_entry_id, previous_grade, new_grade, previous_notes, new_notes, changed_by, changed_at)
		SELECT queue_entry_id, grade, $2, notes, notes, student_id, $3 FROM memorization_progress WHERE id = $1::uuid`, recitationID, grade, at)
	f.Exec(`UPDATE memorization_progress SET grade = $2, updated_at = $3 WHERE id = $1::uuid`, recitationID, grade, at)
}

// Attend stores finalized attendance for an ended session.
func (f *ProgressFixture) Attend(sessionID, userID, status string) {
	f.t.Helper()
	f.Exec(`INSERT INTO session_attendance (session_id, user_id, roster_source, base_status, effective_status, finalized_at)
		SELECT id, $2::uuid, 'start_snapshot', $3, $3, actual_end FROM sessions WHERE id = $1::uuid`, sessionID, userID, status)
}

// CorrectAttendance applies an attendance correction at the given instant.
func (f *ProgressFixture) CorrectAttendance(sessionID, userID, status string, at time.Time) {
	f.t.Helper()
	f.Exec(`INSERT INTO attendance_corrections (session_id, user_id, actor_id, at, reason, previous_status, new_status)
		SELECT session_id, user_id, user_id, $4, 'fixture', effective_status, $3 FROM session_attendance
		WHERE session_id = $1::uuid AND user_id = $2::uuid`, sessionID, userID, status, at)
	f.Exec(`UPDATE session_attendance SET effective_status = $3 WHERE session_id = $1::uuid AND user_id = $2::uuid`, sessionID, userID, status)
}

// Assess stores a teacher's decision on a Surah.
func (f *ProgressFixture) Assess(circleID, studentID, teacherID string, surah int, outcome string, at time.Time) {
	f.t.Helper()
	f.Exec(`INSERT INTO surah_assessments (student_id, circle_id, surah_id, outcome, assessed_by, assessed_at, idempotency_key)
		VALUES ($1::uuid, $2::uuid, $3, $4, $5::uuid, $6, $7)`, studentID, circleID, surah, outcome, teacherID, at, fmt.Sprintf("key-%d", f.next()))
}
