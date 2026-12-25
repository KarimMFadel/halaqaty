//go:build integration

package integration

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
)

// approvedDataChanges lists what a migration may take away or rewrite in rows
// that already exist: "table.column" for a value, or "table:text" for deleted
// rows that contain the text. A new migration that changes stored data must be
// added here on purpose.
var approvedDataChanges = map[string][]string{
	"000024_remove_managers_only_grade_visibility.up.sql": {"sessions.queue_grade_visibility", "sessions.queue_policy_version"},
	"000030_account_closure_states.up.sql":                {"users.deleted_firebase_uid_hash"},
	"000032_remove_student_joined_session.up.sql":         {`notifications:type="student_joined_session"`},
	"000034_circle_capacity_thirty.up.sql":                {"circles.max_capacity"},
	"000036_clear_profile_avatar_urls.up.sql":             {"profiles.avatar_url"},
}

// upgradeData is written while the database is at the named migration, so the
// later migrations meet rows made under the older rules. Migrations before the
// first stage meet empty tables: no database with real people is that old.
var upgradeData = map[string][]string{
	"000023_queue_prompt_occurrences.up.sql": {
		`INSERT INTO users (id, firebase_uid, email, deleted_at, deleted_firebase_uid_hash) VALUES
			('00000000-0000-0000-0000-0000000000a1', 'teacher', 'teacher@example.test', NULL, NULL),
			('00000000-0000-0000-0000-0000000000a2', 'student', 'student@example.test', NULL, NULL),
			('00000000-0000-0000-0000-0000000000a3', NULL, NULL, now() - interval '3 days', '\x01')`,
		`INSERT INTO profiles (user_id, full_name, display_name, avatar_url, timezone) VALUES
			('00000000-0000-0000-0000-0000000000a1', 'المعلمة أمينة', 'أمينة', 'https://example.test/a.png', 'Africa/Cairo'),
			('00000000-0000-0000-0000-0000000000a2', 'الطالب عمر', 'عمر', NULL, 'Asia/Riyadh')
			ON CONFLICT (user_id) DO UPDATE SET full_name = EXCLUDED.full_name, display_name = EXCLUDED.display_name,
				avatar_url = EXCLUDED.avatar_url, timezone = EXCLUDED.timezone`,
		`INSERT INTO user_sessions (user_id, last_activity_at) VALUES ('00000000-0000-0000-0000-0000000000a2', now())`,
		`INSERT INTO circles (id, name, teacher_id, invite_code, description, rules, max_capacity) VALUES
			('00000000-0000-0000-0000-0000000000c1', 'حلقة الفجر', '00000000-0000-0000-0000-0000000000a1', 'HLQ-UPGR', 'وصف', 'قواعد', 50)`,
		`INSERT INTO circle_members (circle_id, user_id, role) VALUES
			('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1', 'teacher'),
			('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a2', 'student')`,
		`INSERT INTO schedules (id, circle_id, created_by, current_version) VALUES
			('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1', 1)`,
		`INSERT INTO schedule_revisions (schedule_id, version, effective_local_date, mode, anchor_local_date, start_local_time,
				end_local_time, duration_minutes, timezone, week_cadence, weekdays) VALUES
			('00000000-0000-0000-0000-0000000000d1', 1, '2026-01-04', 'weekday_pattern', '2026-01-04', '20:00', '21:00', 60, 'Africa/Cairo', 1, '{0,3}')`,
		`INSERT INTO sessions (id, circle_id, created_by, status, actual_start, actual_end, end_reason, queue_grade_visibility) VALUES
			('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1',
			'ended', now() - interval '2 hours', now() - interval '1 hour', 'manual', 'managers_only')`,
		`INSERT INTO session_participant_presence (session_id, user_id, first_joined_at, last_joined_at) VALUES
			('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000a2', now() - interval '2 hours', now() - interval '2 hours')`,
		`INSERT INTO session_attendance (session_id, user_id, base_status, effective_status, roster_source, finalized_at) VALUES
			('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000a2', 'absent', 'present', 'start_snapshot', now())`,
		`INSERT INTO attendance_corrections (session_id, user_id, actor_id, reason, previous_status, new_status) VALUES
			('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a1', 'حضر متأخرا', 'absent', 'present')`,
		`INSERT INTO recitation_queue (id, session_id, round_number, round_type, surah_id, from_ayah, to_ayah, grading_required, lifecycle, created_by) VALUES
			('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000e1', 1, 'revision', 2, 1, 5, TRUE, 'finalized', '00000000-0000-0000-0000-0000000000a1')`,
		`INSERT INTO recitation_queue_entries (id, queue_id, student_id, position, status, grade, teacher_notes, completed_at) VALUES
			('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000a2', 1, 'completed', 'good', 'راجع المدود', now())`,
		`INSERT INTO memorization_progress (student_id, circle_id, session_id, queue_entry_id, surah_id, surah_name, from_ayah, to_ayah, type, grade, notes, date) VALUES
			('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000e1',
			'00000000-0000-0000-0000-0000000000f2', 2, 'البقرة', 1, 5, 'revision', 'good', 'راجع المدود', current_date)`,
		`INSERT INTO messages (id, circle_id, sender_id, idempotency_key, message_type, content) VALUES
			('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1', 'k1', 'text', 'السلام عليكم')`,
		`INSERT INTO messages (dm_recipient_id, sender_id, idempotency_key, message_type, content) VALUES
			('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a2', 'k2', 'text', 'سؤال عن الورد')`,
		`INSERT INTO message_reads (message_id, user_id) VALUES
			('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000a2')`,
		`INSERT INTO device_tokens (user_id, token, platform) VALUES ('00000000-0000-0000-0000-0000000000a2', 'token', 'android')`,
		`INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
			SELECT '00000000-0000-0000-0000-0000000000a2', type, type, 'session', '00000000-0000-0000-0000-0000000000e1', 'Title', 'Body', now()
			FROM unnest(ARRAY['grade_posted', 'student_joined_session']) type`,
		`INSERT INTO circle_invitations (circle_id, inviter_user_id, recipient_user_id, role) VALUES
			('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a3', 'student')`,
	},
	"000044_account_moderation.up.sql": {
		`INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason) VALUES
			('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000e1', 'مرض')`,
		`INSERT INTO surah_assessments (student_id, circle_id, surah_id, outcome, assessed_by, idempotency_key) VALUES
			('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000c1', 2, 'memorized', '00000000-0000-0000-0000-0000000000a1', 'k')`,
		`INSERT INTO circle_join_requests (circle_id, requester_user_id, source) VALUES
			('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a3', 'link')`,
		`INSERT INTO user_blocks (blocker_user_id, blocked_user_id) VALUES
			('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a2')`,
		`INSERT INTO chat_reports (reporter_user_id, reported_user_id, message_id, reason) VALUES
			('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000b1', 'other')`,
		`INSERT INTO next_assignments (circle_id, student_id, part, surah_id, from_ayah, to_ayah) VALUES
			('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000a2', 'revision', 2, 6, 10)`,
		`INSERT INTO account_actions (user_id, kind, reason, explanation, decided_by, expires_at) VALUES
			('00000000-0000-0000-0000-0000000000a2', 'warning', 'spam', 'تنبيه', '00000000-0000-0000-0000-0000000000a1', now() + interval '90 days')`,
	},
}

// tableContent holds each row as column to text, with NULL as a missing column.
type tableContent struct {
	columns []string
	rows    []map[string]*string
}

// TestMigrations_KeepExistingData upgrades one database, which already holds
// data, through every migration in order. It fails when a migration cannot run
// on real rows, or loses or rewrites a stored value without being listed in
// approvedDataChanges. New migrations are picked up from the folder.
func TestMigrations_KeepExistingData(t *testing.T) {
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		t.Skip("DATABASE_URL is not set; the upgrade test requires PostgreSQL")
	}
	ctx := context.Background()
	db, err := pgx.Connect(ctx, dbURL)
	if err != nil {
		t.Fatalf("connect: %v", err)
	}
	defer func() { _ = db.Close(ctx) }()
	schema := fmt.Sprintf("test_upgrade_%d", time.Now().UnixNano())
	exec := func(step, sql string) {
		t.Helper()
		if _, err := db.Exec(ctx, sql); err != nil {
			t.Fatalf("%s: %v\n%.200s", step, err, sql)
		}
	}
	exec("create schema", "CREATE SCHEMA "+schema)
	defer func() { _, _ = db.Exec(ctx, "DROP SCHEMA "+schema+" CASCADE") }()
	exec("use schema", "SET search_path TO "+schema)

	files, err := filepath.Glob(filepath.Join("..", "..", "migrations", "*.up.sql"))
	if err != nil || len(files) == 0 {
		t.Fatalf("list migrations: %d files, %v", len(files), err)
	}
	sort.Strings(files)
	stages := 0
	for _, file := range files {
		name := filepath.Base(file)
		sql, err := os.ReadFile(file)
		if err != nil {
			t.Fatalf("read migration: %v", err)
		}
		before := readTables(t, db, schema)
		exec(name, string(sql))
		for _, lost := range lostData(before, readTables(t, db, schema), approvedDataChanges[name]) {
			t.Errorf("%s: %s", name, lost)
		}
		if statements, ok := upgradeData[name]; ok {
			stages++
			for _, statement := range statements {
				exec("data after "+name, statement)
			}
		}
	}
	if stages != len(upgradeData) {
		t.Fatalf("data was written at %d of %d stages; a migration file was renamed", stages, len(upgradeData))
	}
}

func readTables(t *testing.T, db *pgx.Conn, schema string) map[string]tableContent {
	t.Helper()
	ctx := context.Background()
	rows, err := db.Query(ctx, `SELECT table_name, array_agg(column_name::text ORDER BY column_name)
		FROM information_schema.columns JOIN information_schema.tables USING (table_schema, table_name)
		WHERE table_schema = $1 AND table_type = 'BASE TABLE' GROUP BY table_name`, schema)
	if err != nil {
		t.Fatalf("list tables: %v", err)
	}
	tables := map[string]tableContent{}
	for rows.Next() {
		var name string
		var content tableContent
		if err := rows.Scan(&name, &content.columns); err != nil {
			t.Fatalf("scan table: %v", err)
		}
		tables[name] = content
	}
	if err := rows.Err(); err != nil {
		t.Fatalf("list tables: %v", err)
	}
	for name, content := range tables {
		rows, err := db.Query(ctx, `SELECT (SELECT jsonb_object_agg(key, value) FROM jsonb_each_text(to_jsonb(t))) FROM `+pgx.Identifier{name}.Sanitize()+` t`)
		if err != nil {
			t.Fatalf("read %s: %v", name, err)
		}
		content.rows, err = pgx.CollectRows(rows, pgx.RowTo[map[string]*string])
		if err != nil {
			t.Fatalf("read %s: %v", name, err)
		}
		tables[name] = content
	}
	return tables
}

// lostData describes every earlier row that is no longer there with the same
// values. Added tables, columns, and rows are fine.
func lostData(before, after map[string]tableContent, approved []string) []string {
	var lost []string
	for name, old := range before {
		if len(old.rows) == 0 {
			continue
		}
		current, ok := after[name]
		if !ok {
			lost = append(lost, "table "+name+" and its rows are gone")
			continue
		}
		var compared []string
		for _, column := range old.columns {
			switch {
			case slices.Contains(approved, name+"."+column):
			case !slices.Contains(current.columns, column):
				lost = append(lost, "column "+name+"."+column+" is gone")
			default:
				compared = append(compared, column)
			}
		}
		kept := map[string]int{}
		for _, row := range current.rows {
			kept[rowText(row, compared)]++
		}
		for _, row := range old.rows {
			text := rowText(row, compared)
			if kept[text] == 0 {
				if slices.ContainsFunc(approved, func(entry string) bool {
					deleted, ok := strings.CutPrefix(entry, name+":")
					return ok && strings.Contains(text, deleted)
				}) {
					continue
				}
				lost = append(lost, "a row of "+name+" is gone or changed: "+text)
				continue
			}
			kept[text]--
		}
	}
	return lost
}

func rowText(row map[string]*string, columns []string) string {
	var text strings.Builder
	for _, column := range columns {
		value := "NULL"
		if row[column] != nil {
			value = fmt.Sprintf("%q", *row[column])
		}
		fmt.Fprintf(&text, "%s=%s ", column, value)
	}
	return text.String()
}
