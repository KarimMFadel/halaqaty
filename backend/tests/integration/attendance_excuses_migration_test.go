//go:build integration

package integration

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const (
	migration026Up   = "000026_attendance_excuses.up.sql"
	migration026Down = "000026_attendance_excuses.down.sql"
)

// excuseMigrationFixture is a schema with one ended session and one finalized
// student, migrated up to, but not including, 000026.
type excuseMigrationFixture struct {
	*staffPeriodFixture
	student, session string
}

func newExcuseMigrationFixture(t *testing.T) *excuseMigrationFixture {
	t.Helper()
	f := &excuseMigrationFixture{staffPeriodFixture: newStaffPeriodFixture(t)}
	f.migrate(t, migration025Up)
	f.student = f.user(t, "student")
	f.join(t, f.owner, "teacher")
	f.join(t, f.student, "student")
	f.session = f.id(t, `INSERT INTO sessions (circle_id, created_by, status, actual_start, actual_end)
		VALUES ($1::uuid, $2::uuid, 'ended', NOW() - INTERVAL '1 hour', NOW()) RETURNING id::text`, f.circle, f.owner)
	f.exec(t, `INSERT INTO session_attendance (session_id, user_id, roster_source, base_status, effective_status, finalized_at)
		VALUES ($1::uuid, $2::uuid, 'start_snapshot', 'absent', 'excused', NOW())`, f.session, f.student)
	f.exec(t, `INSERT INTO attendance_corrections (session_id, user_id, actor_id, reason, previous_status, new_status)
		VALUES ($1::uuid, $2::uuid, $3::uuid, 'Before excuses', 'absent', 'excused')`, f.session, f.student, f.owner)
	f.exec(t, `INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
		VALUES ($1::uuid, 'session_ended', 'event', 'session', $2::uuid, 'Title', 'Body', NOW())`, f.student, f.session)
	f.exec(t, `INSERT INTO notification_preferences (user_id, notification_type, enabled) VALUES ($1::uuid, 'session_ended', FALSE)`, f.student)
	return f
}

func (f *excuseMigrationFixture) request(t *testing.T) string {
	t.Helper()
	return f.id(t, `INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason)
		VALUES ($1::uuid, $2::uuid, $3::uuid, 'Private') RETURNING id::text`, f.circle, f.student, f.session)
}

func (f *excuseMigrationFixture) execError(sql string, args ...any) error {
	_, err := f.pool.Exec(context.Background(), sql, args...)
	return err
}

func (f *excuseMigrationFixture) down(t *testing.T) error {
	t.Helper()
	sql, err := os.ReadFile(filepath.Join("..", "..", "migrations", migration026Down))
	if err != nil {
		t.Fatal(err)
	}
	return f.execError(string(sql))
}

func TestAttendanceExcusesMigration_UpDownUpKeepsExistingRows(t *testing.T) {
	f := newExcuseMigrationFixture(t)
	f.migrate(t, migration026Up)
	if err := f.down(t); err != nil {
		t.Fatalf("down without excuses: %v", err)
	}
	for _, sql := range []string{
		`INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
			SELECT user_id, 'excuse_decided', 'x', source_ref_type, source_ref_id, title, body, NOW() FROM notifications`,
		`INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
			SELECT user_id, type, 'x', 'excuse_request', source_ref_id, title, body, NOW() FROM notifications`,
		`UPDATE notification_preferences SET notification_type = 'excuse_decided'`,
	} {
		if err := f.execError(sql); err == nil || !strings.Contains(err.Error(), "violates check constraint") {
			t.Fatalf("restored constraint accepted %s: %v", sql, err)
		}
	}
	f.migrate(t, migration026Up)

	var corrections, notifications, preferences int
	if err := f.pool.QueryRow(context.Background(), `SELECT
		(SELECT count(*) FROM attendance_corrections WHERE reason = 'Before excuses' AND excuse_decision_id IS NULL),
		(SELECT count(*) FROM notifications), (SELECT count(*) FROM notification_preferences)`).Scan(&corrections, &notifications, &preferences); err != nil {
		t.Fatal(err)
	}
	if corrections != 1 || notifications != 1 || preferences != 1 {
		t.Fatalf("rows after up/down/up = %d/%d/%d, want 1/1/1", corrections, notifications, preferences)
	}
	f.request(t)
}

// Closing an account erases its excuse reasons, which must not scan every request.
func TestAttendanceExcusesMigration_FindsAStudentsRequestsByIndex(t *testing.T) {
	ctx := context.Background()
	f := newExcuseMigrationFixture(t)
	f.migrate(t, migration026Up)
	tx, err := f.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	// An empty table is always cheaper to scan, so ask for an index if one fits.
	if _, err := tx.Exec(ctx, `SET LOCAL enable_seqscan = off`); err != nil {
		t.Fatal(err)
	}
	var plan string
	if err := tx.QueryRow(ctx, `EXPLAIN (FORMAT JSON) SELECT 1 FROM attendance_excuse_requests WHERE student_id = '`+f.student+`'::uuid`).Scan(&plan); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(plan, "idx_attendance_excuse_requests_student") {
		t.Fatalf("no index finds a student's requests: %s", plan)
	}
}

func TestAttendanceExcusesMigration_DownRefusesToDiscardExcuses(t *testing.T) {
	f := newExcuseMigrationFixture(t)
	f.migrate(t, migration026Up)
	for _, tc := range []struct{ name, insert, remove string }{
		{"request", `INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason)
			SELECT s.circle_id, a.user_id, s.id, 'Private' FROM sessions s JOIN session_attendance a ON a.session_id = s.id`,
			`DELETE FROM attendance_excuse_requests`},
		{"notification", `INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
			SELECT user_id, 'excuse_decided', 'x', 'excuse_request', source_ref_id, title, body, NOW() FROM notifications`,
			`DELETE FROM notifications WHERE type = 'excuse_decided'`},
		{"preference", `INSERT INTO notification_preferences (user_id, notification_type, enabled)
			SELECT user_id, 'excuse_requested', FALSE FROM notification_preferences`,
			`DELETE FROM notification_preferences WHERE notification_type = 'excuse_requested'`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f.exec(t, tc.insert)
			if err := f.down(t); err == nil || !strings.Contains(err.Error(), "cannot roll back attendance excuses") {
				t.Fatalf("down error = %v, want a refusal", err)
			}
			// The refused migration must leave the new schema usable.
			f.exec(t, tc.remove)
		})
	}
	if err := f.down(t); err != nil {
		t.Fatalf("down after removing excuse data: %v", err)
	}
}

func TestAttendanceExcusesMigration_ConstraintsRejectInvalidRows(t *testing.T) {
	f := newExcuseMigrationFixture(t)
	f.migrate(t, migration026Up)
	schedule := f.id(t, `INSERT INTO schedules (circle_id, created_by, current_version) VALUES ($1::uuid, $2::uuid, 1) RETURNING id::text`, f.circle, f.owner)
	request := f.request(t)
	f.exec(t, `INSERT INTO attendance_excuse_requests (circle_id, student_id, schedule_id, original_local_date, reason)
		VALUES ($1::uuid, $2::uuid, $3::uuid, '2030-01-07', 'Private')`, f.circle, f.student, schedule)
	decision := f.id(t, `INSERT INTO attendance_excuse_decisions (request_id, decision, decided_by) VALUES ($1::uuid, 'approved', $2::uuid) RETURNING id::text`, request, f.owner)
	f.exec(t, `INSERT INTO attendance_corrections (session_id, user_id, actor_id, reason, new_status, excuse_decision_id)
		VALUES ($1::uuid, $2::uuid, $3::uuid, 'excuse_approved', 'excused', $4::uuid)`, f.session, f.student, f.owner, decision)

	insertRequest := func(session, schedule, date, reason, status any) error {
		return f.execError(`INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, schedule_id, original_local_date, reason, status)
			VALUES ($1::uuid, $2::uuid, $3::uuid, $4::uuid, $5::date, $6, $7)`, f.circle, f.owner, session, schedule, date, reason, status)
	}
	for _, tc := range []struct {
		name string
		err  error
	}{
		{"no target", insertRequest(nil, nil, nil, "r", "pending")},
		{"two targets", insertRequest(f.session, schedule, "2030-01-07", "r", "pending")},
		{"schedule without date", insertRequest(nil, schedule, nil, "r", "pending")},
		{"blank reason", insertRequest(f.session, nil, nil, "", "pending")},
		{"reason over 500 characters", insertRequest(f.session, nil, nil, strings.Repeat("x", 501), "pending")},
		{"unknown status", insertRequest(f.session, nil, nil, "r", "withdrawn")},
		{"second request for the session", f.execError(`INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason)
			VALUES ($1::uuid, $2::uuid, $3::uuid, 'again')`, f.circle, f.student, f.session)},
		{"second request for the occurrence", f.execError(`INSERT INTO attendance_excuse_requests (circle_id, student_id, schedule_id, original_local_date, reason)
			VALUES ($1::uuid, $2::uuid, $3::uuid, '2030-01-07', 'again')`, f.circle, f.student, schedule)},
		{"unknown decision", f.execError(`INSERT INTO attendance_excuse_decisions (request_id, decision, decided_by) VALUES ($1::uuid, 'pending', $2::uuid)`, request, f.owner)},
		{"two corrections for one decision", f.execError(`INSERT INTO attendance_corrections (session_id, user_id, actor_id, reason, new_status, excuse_decision_id)
			VALUES ($1::uuid, $2::uuid, $3::uuid, 'excuse_withdrawn', 'absent', $4::uuid)`, f.session, f.student, f.owner, decision)},
		{"private text in an excuse correction", f.execError(`UPDATE attendance_corrections SET reason = 'Private' WHERE excuse_decision_id IS NOT NULL`)},
	} {
		if tc.err == nil || !strings.Contains(tc.err.Error(), "constraint") {
			t.Errorf("%s: error = %v, want a constraint violation", tc.name, tc.err)
		}
	}
}

func TestAttendanceExcusesMigration_AccountClosureErasesOnlyThatStudentsReason(t *testing.T) {
	f := newExcuseMigrationFixture(t)
	f.migrate(t, migration026Up)
	closed := f.request(t)
	kept := f.id(t, `INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason)
		VALUES ($1::uuid, $2::uuid, $3::uuid, 'Kept') RETURNING id::text`, f.circle, f.user(t, "other"), f.session)
	f.exec(t, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, f.student)

	reason := func(id string) *string {
		var value *string
		if err := f.pool.QueryRow(context.Background(), `SELECT reason FROM attendance_excuse_requests WHERE id = $1::uuid`, id).Scan(&value); err != nil {
			t.Fatal(err)
		}
		return value
	}
	if got := reason(closed); got != nil {
		t.Fatalf("closed account still has reason %q", *got)
	}
	if got := reason(kept); got == nil || *got != "Kept" {
		t.Fatalf("another student's reason = %v, want it kept", got)
	}
}
