package main

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"sort"

	"github.com/jackc/pgx/v5"
)

// History given to every circle, close to six months of four sessions a week.
const (
	historySessions      = 100
	historyMessages      = 2000
	historyNotifications = 100
	otherStudents        = 10
)

// Seeded rows have IDs built from their numbers, so the load can name them
// without reading them back.
func userID(circle, member int) string {
	return fmt.Sprintf("00000000-0000-4000-8000-%012x", circle*100+member)
}

func circleID(circle int) string {
	return fmt.Sprintf("00000000-0000-4001-8000-%012x", circle)
}

func backendSessionID(circle, member int) string {
	return fmt.Sprintf("00000000-0000-4002-8000-%012x", circle*100+member)
}

func firebaseUID(circle, member int) string { return fmt.Sprintf("load-%d", circle*100+member) }

func migrate(ctx context.Context, db *pgx.Conn, dir string) error {
	files, err := filepath.Glob(filepath.Join(dir, "*.up.sql"))
	if err != nil || len(files) == 0 {
		return fmt.Errorf("no migrations in %s", dir)
	}
	sort.Strings(files)
	for _, file := range files {
		sql, err := os.ReadFile(file)
		if err != nil {
			return fmt.Errorf("read migration: %w", err)
		}
		if _, err := db.Exec(ctx, string(sql)); err != nil {
			return fmt.Errorf("apply %s: %w", filepath.Base(file), err)
		}
	}
	return nil
}

// seed fills circles 1..circles. The first p.circles have p.students students
// and take part in the load; the others only add data. Member 0 is the teacher.
func seed(ctx context.Context, db *pgx.Conn, p profile, circles int) error {
	if _, err := db.Exec(ctx, `CREATE TEMP TABLE seed_member AS
		SELECT c, m, m = 0 AS teacher,
			('00000000-0000-4000-8000-' || lpad(to_hex(c * 100 + m), 12, '0'))::uuid AS user_id,
			('00000000-0000-4001-8000-' || lpad(to_hex(c), 12, '0'))::uuid AS circle_id
		FROM generate_series(1, $1::int) c
		CROSS JOIN LATERAL generate_series(0, CASE WHEN c <= $2::int THEN $3::int ELSE $4::int END) m`,
		circles, p.circles, p.students, otherStudents); err != nil {
		return fmt.Errorf("list seeded members: %w", err)
	}
	if _, err := db.Exec(ctx, `CREATE TEMP TABLE seed_session AS
		SELECT gen_random_uuid() AS id, gen_random_uuid() AS round_id, circle_id, user_id AS teacher_id, k,
			date_trunc('hour', now()) - k * interval '42 hours' AS started_at
		FROM seed_member CROSS JOIN generate_series(1, $1::int) k WHERE teacher`, historySessions); err != nil {
		return fmt.Errorf("list seeded sessions: %w", err)
	}
	// Each step is a separate statement so a failure names the table it hit.
	steps := []struct{ name, sql string }{
		{"users", `INSERT INTO users (id, firebase_uid, email, terms_version, terms_accepted_at)
			SELECT user_id, 'load-' || (c * 100 + m), 'load-' || (c * 100 + m) || '@example.test', '1', now() FROM seed_member`},
		{"profiles", `INSERT INTO profiles (user_id, display_name, full_name, country, birth_year, timezone, completed_at)
			SELECT user_id, 'طالب ' || (c * 100 + m), 'طالب ' || (c * 100 + m), 'EG', 1990, 'Africa/Cairo', now() FROM seed_member
			ON CONFLICT (user_id) DO NOTHING`},
		{"backend sessions", `INSERT INTO user_sessions (session_id, user_id, last_activity_at)
			SELECT ('00000000-0000-4002-8000-' || lpad(to_hex(c * 100 + m), 12, '0'))::uuid, user_id, now() FROM seed_member`},
		{"circles", `INSERT INTO circles (id, name, teacher_id, invite_code, created_at)
			SELECT circle_id, 'حلقة ' || c, user_id, 'LOAD-' || c, now() - interval '200 days' FROM seed_member WHERE teacher`},
		{"circle members", `INSERT INTO circle_members (circle_id, user_id, role, joined_at)
			SELECT circle_id, user_id, CASE WHEN teacher THEN 'teacher' ELSE 'student' END, now() - interval '199 days' FROM seed_member`},
		{"schedules", `INSERT INTO schedules (circle_id, created_by, current_version)
			SELECT circle_id, user_id, 1 FROM seed_member WHERE teacher`},
		{"schedule revisions", `INSERT INTO schedule_revisions (schedule_id, version, effective_local_date, mode, anchor_local_date,
				start_local_time, end_local_time, duration_minutes, timezone, week_cadence, weekdays)
			SELECT id, 1, current_date - 190, 'weekday_pattern', current_date - 190, '20:00', '21:00', 60, 'Africa/Cairo', 1, '{0,1,2,3,4,5,6}'
			FROM schedules`},
		{"sessions", `INSERT INTO sessions (id, circle_id, created_by, status, scheduled_at, actual_start, actual_end, end_reason, created_at)
			SELECT id, circle_id, teacher_id, 'ended', started_at, started_at, started_at + interval '1 hour', 'manual', started_at FROM seed_session`},
		{"attendance", `INSERT INTO session_attendance (session_id, user_id, roster_source, base_status, effective_status, first_presence_at, finalized_at)
			SELECT s.id, m.user_id, 'start_snapshot', a.status, a.status, CASE a.status WHEN 'absent' THEN NULL ELSE s.started_at END, s.started_at + interval '1 hour'
			FROM seed_session s JOIN seed_member m USING (circle_id)
			CROSS JOIN LATERAL (SELECT CASE (s.k + m.m) % 10 WHEN 0 THEN 'absent' WHEN 1 THEN 'late' ELSE 'present' END AS status) a
			WHERE NOT m.teacher`},
		{"presence", `INSERT INTO session_participant_presence (session_id, user_id, first_joined_at, last_joined_at, last_left_at)
			SELECT s.id, m.user_id, s.started_at, s.started_at, s.started_at + interval '1 hour'
			FROM seed_session s JOIN seed_member m USING (circle_id)`},
		{"rounds", `INSERT INTO recitation_queue (id, session_id, round_number, round_type, surah_id, from_ayah, to_ayah, grading_required, lifecycle, created_by, created_at)
			SELECT round_id, id, 1, 'new_memorization', 1 + k % 114, 1, 3, TRUE, 'finalized', teacher_id, started_at FROM seed_session`},
		{"queue entries", `INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, grade, completed_at, resolved_by, created_at, updated_at)
			SELECT s.round_id, m.user_id, m.m, 'completed', (ARRAY['excellent','good','acceptable'])[1 + (s.k + m.m) % 3],
				s.started_at, s.teacher_id, s.started_at, s.started_at
			FROM seed_session s JOIN seed_member m USING (circle_id) WHERE NOT m.teacher`},
		{"progress", `INSERT INTO memorization_progress (student_id, circle_id, session_id, queue_entry_id, surah_id, surah_name, from_ayah, to_ayah, type, grade, date, created_at, updated_at)
			SELECT e.student_id, s.circle_id, s.id, e.id, q.surah_id, n.name_arabic, 1, 3, q.round_type, e.grade, s.started_at::date, s.started_at, s.started_at
			FROM recitation_queue_entries e JOIN seed_session s ON s.round_id = e.queue_id
			JOIN recitation_queue q ON q.id = e.queue_id JOIN quran_surahs n ON n.id = q.surah_id`},
	}
	for _, step := range steps {
		if _, err := db.Exec(ctx, step.sql); err != nil {
			return fmt.Errorf("seed %s: %w", step.name, err)
		}
	}
	if _, err := db.Exec(ctx, `INSERT INTO messages (circle_id, sender_id, idempotency_key, message_type, content, sent_at)
		SELECT t.circle_id, m.user_id, 'seed-' || k, 'text', 'السلام عليكم، رسالة رقم ' || k || ' عن درس اليوم والمراجعة', now() - k * interval '2 hours'
		FROM seed_member t CROSS JOIN generate_series(1, $1::int) k
		JOIN seed_member m ON m.circle_id = t.circle_id AND m.m = k % $2::int WHERE t.teacher`,
		historyMessages, min(p.students, otherStudents)+1); err != nil {
		return fmt.Errorf("seed messages: %w", err)
	}
	if _, err := db.Exec(ctx, `INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, created_at,
			push_expires_at, is_read, read_at, delivery_state)
		SELECT user_id, 'group_message', 'seed-' || user_id || '-' || k, 'circle', circle_id, 'رسالة جديدة', 'افتح التطبيق', now() - k * interval '6 hours',
			now(), k > 5, CASE WHEN k > 5 THEN now() END, 'accepted_by_provider'
		FROM seed_member CROSS JOIN generate_series(1, $1::int) k`, historyNotifications); err != nil {
		return fmt.Errorf("seed notifications: %w", err)
	}
	if _, err := db.Exec(ctx, "ANALYZE"); err != nil {
		return fmt.Errorf("analyze: %w", err)
	}
	return nil
}
