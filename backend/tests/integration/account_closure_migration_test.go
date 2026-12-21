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
	migration029Up   = "000029_quran_division_boundaries.up.sql"
	migration030Up   = "000030_account_closure_states.up.sql"
	migration030Down = "000030_account_closure_states.down.sql"
)

// closureMigrationFixture is a schema with one ended session, migrated up to,
// but not including, 000030.
type closureMigrationFixture struct {
	*excuseMigrationFixture
}

func newClosureMigrationFixture(t *testing.T) *closureMigrationFixture {
	t.Helper()
	f := &closureMigrationFixture{excuseMigrationFixture: newExcuseMigrationFixture(t)}
	for _, file := range []string{migration026Up, migration027Up, migration028Up, migration029Up} {
		f.migrate(t, file)
	}
	return f
}

func (f *closureMigrationFixture) down(t *testing.T) error {
	t.Helper()
	sql, err := os.ReadFile(filepath.Join("..", "..", "migrations", migration030Down))
	if err != nil {
		t.Fatal(err)
	}
	return f.execError(string(sql))
}

func (f *closureMigrationFixture) holds(t *testing.T, condition string, args ...any) bool {
	t.Helper()
	var holds bool
	if err := f.pool.QueryRow(context.Background(), `SELECT COALESCE((`+condition+`), FALSE)`, args...).Scan(&holds); err != nil {
		t.Fatalf("check %s: %v", condition, err)
	}
	return holds
}

func (f *closureMigrationFixture) expectRejected(t *testing.T, name, sql string, args ...any) {
	t.Helper()
	if err := f.execError(sql, args...); err == nil || !strings.Contains(err.Error(), "constraint") {
		t.Errorf("%s: error = %v, want a constraint violation", name, err)
	}
}

func (f *closureMigrationFixture) message(t *testing.T, sender string) string {
	t.Helper()
	return f.id(t, `INSERT INTO messages (circle_id, sender_id, idempotency_key, message_type, content)
		VALUES ($1::uuid, $2::uuid, gen_random_uuid()::text, 'text', 'Private') RETURNING id::text`, f.circle, sender)
}

func TestAccountClosureMigration_TreatsOldClosuresAsDue(t *testing.T) {
	f := newClosureMigrationFixture(t)
	closed := f.user(t, "closed")
	f.exec(t, `UPDATE users SET deleted_at = NOW() - INTERVAL '1 day', firebase_uid = NULL, email = NULL,
		deleted_firebase_uid_hash = '\x01' WHERE id = $1::uuid`, closed)
	f.migrate(t, migration030Up)

	if !f.holds(t, `SELECT erase_after = deleted_at AND erased_at IS NULL AND NOT keep_name FROM users WHERE id = $1::uuid`, closed) {
		t.Error("an account closed before the migration is not due for erasure")
	}
	if !f.holds(t, `SELECT deleted_at IS NULL AND erase_after IS NULL AND erased_at IS NULL FROM users WHERE id = $1::uuid`, f.student) {
		t.Error("the migration changed an open account")
	}
	if !f.holds(t, `SELECT NOT EXISTS (SELECT 1 FROM information_schema.columns
		WHERE table_schema = current_schema() AND column_name = 'deleted_firebase_uid_hash')`) {
		t.Error("the sign-in identity digest is still stored")
	}
}

func TestAccountClosureMigration_AllowsOnlyTheFourStates(t *testing.T) {
	f := newClosureMigrationFixture(t)
	f.migrate(t, migration030Up)
	const set = `UPDATE users SET deleted_at = %d, erase_after = %e, erased_at = %x, keep_name = %k WHERE id = $1::uuid`
	for _, tc := range []struct {
		name                              string
		deleted, eraseAfter, erased, keep string
		allowed                           bool
	}{
		{"deactivated", "NOW()", "NULL", "NULL", "FALSE", true},
		{"waiting for erasure", "NOW()", "NOW()", "NULL", "FALSE", true},
		{"waiting with a kept name", "NOW()", "NOW()", "NULL", "TRUE", true},
		{"erased", "NOW()", "NOW()", "NOW()", "FALSE", true},
		{"open again", "NULL", "NULL", "NULL", "FALSE", true},
		{"open with an erasure date", "NULL", "NOW()", "NULL", "FALSE", false},
		{"open but erased", "NULL", "NULL", "NOW()", "FALSE", false},
		{"erased without an erasure date", "NOW()", "NULL", "NOW()", "FALSE", false},
		{"open with a kept name", "NULL", "NULL", "NULL", "TRUE", false},
		{"deactivated with a kept name", "NOW()", "NULL", "NULL", "TRUE", false},
	} {
		sql := strings.NewReplacer("%d", tc.deleted, "%e", tc.eraseAfter, "%x", tc.erased, "%k", tc.keep).Replace(set)
		err := f.execError(sql, f.student)
		if tc.allowed && err != nil {
			t.Errorf("%s: %v", tc.name, err)
		}
		if !tc.allowed && (err == nil || !strings.Contains(err.Error(), "check constraint")) {
			t.Errorf("%s: error = %v, want a check violation", tc.name, err)
		}
	}
}

func TestAccountClosureMigration_ErasesExcuseReasonsOnlyAtErasure(t *testing.T) {
	f := newClosureMigrationFixture(t)
	f.migrate(t, migration030Up)
	closing := f.request(t)
	kept := f.id(t, `INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason)
		VALUES ($1::uuid, $2::uuid, $3::uuid, 'Kept') RETURNING id::text`, f.circle, f.user(t, "other"), f.session)
	const hasReason = `SELECT reason IS NOT NULL FROM attendance_excuse_requests WHERE id = $1::uuid`

	f.exec(t, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, f.student)
	if !f.holds(t, hasReason, closing) {
		t.Fatal("deactivation erased an excuse reason")
	}
	f.exec(t, `UPDATE users SET erase_after = NOW() WHERE id = $1::uuid`, f.student)
	if !f.holds(t, hasReason, closing) {
		t.Fatal("a deletion request erased an excuse reason before its date")
	}
	f.exec(t, `UPDATE users SET erased_at = NOW() WHERE id = $1::uuid`, f.student)
	if f.holds(t, hasReason, closing) {
		t.Fatal("erasure kept the excuse reason")
	}
	if !f.holds(t, hasReason, kept) {
		t.Fatal("erasure removed another student's reason")
	}
}

func TestAccountClosureMigration_AllowsErasedText(t *testing.T) {
	f := newClosureMigrationFixture(t)
	f.migrate(t, migration030Up)
	message := f.message(t, f.student)
	f.expectRejected(t, "empty text in a visible message", `UPDATE messages SET content = NULL WHERE id = $1::uuid`, message)
	f.exec(t, `UPDATE messages SET content = NULL, deleted_at = NOW() WHERE id = $1::uuid`, message)
	if !f.holds(t, `SELECT search_vector IS NULL OR search_vector = ''::tsvector FROM messages WHERE id = $1::uuid`, message) {
		t.Error("an erased message is still searchable")
	}

	upload := f.id(t, `INSERT INTO chat_uploads (uploader_id, authorization_circle_id, object_key, mime_type, original_file_name, size_bytes, state)
		VALUES ($1::uuid, $2::uuid, 'key', 'image/png', 'private.png', 1, 'attached') RETURNING id::text`, f.student, f.circle)
	f.expectRejected(t, "purged file still attached", `UPDATE chat_uploads SET purged_at = NOW() WHERE id = $1::uuid`, upload)
	f.exec(t, `UPDATE chat_uploads SET state = 'revoked', purged_at = NOW() WHERE id = $1::uuid`, upload)

	f.exec(t, `UPDATE attendance_corrections SET reason = NULL`)
	f.expectRejected(t, "blank correction reason", `UPDATE attendance_corrections SET reason = ''`)
}

func TestAccountClosureMigration_KeepsNoteOnlyGradeChangesAfterErasure(t *testing.T) {
	f := newClosureMigrationFixture(t)
	f.migrate(t, migration030Up)
	// The grade-change row needs a queue entry that this test does not care about.
	f.exec(t, `ALTER TABLE recitation_grade_changes DROP CONSTRAINT fk_recitation_grade_changes_queue_entry_id`)
	change := f.id(t, `INSERT INTO recitation_grade_changes (queue_entry_id, previous_grade, new_grade, new_notes, changed_by)
		VALUES (gen_random_uuid(), 'good', 'good', 'Private', $1::uuid) RETURNING id::text`, f.owner)
	f.expectRejected(t, "unchanged grade without erasure", `UPDATE recitation_grade_changes SET new_notes = NULL WHERE id = $1::uuid`, change)
	f.expectRejected(t, "erased notes that still have text", `UPDATE recitation_grade_changes SET notes_erased = TRUE WHERE id = $1::uuid`, change)
	f.exec(t, `UPDATE recitation_grade_changes SET new_notes = NULL, notes_erased = TRUE WHERE id = $1::uuid`, change)
}

func TestAccountClosureMigration_ConstrainsTransfers(t *testing.T) {
	f := newClosureMigrationFixture(t)
	f.migrate(t, migration030Up)
	const insert = `INSERT INTO circle_ownership_transfers (circle_id, from_user_id, to_user_id, state, created_at, expires_at, resolved_at)
		VALUES ($1::uuid, $2::uuid, $3::uuid, $4, NOW(), NOW() + $5::interval, CASE WHEN $6::boolean THEN NOW() END)`
	week := "7 days"
	f.expectRejected(t, "transfer to oneself", insert, f.circle, f.owner, f.owner, "pending", week, false)
	f.expectRejected(t, "unknown state", insert, f.circle, f.owner, f.student, "waiting", week, true)
	f.expectRejected(t, "resolved but pending", insert, f.circle, f.owner, f.student, "pending", week, true)
	f.expectRejected(t, "refused without a time", insert, f.circle, f.owner, f.student, "refused", week, false)
	f.expectRejected(t, "expired at creation", insert, f.circle, f.owner, f.student, "pending", "0 days", false)

	f.exec(t, insert, f.circle, f.owner, f.student, "refused", week, true)
	f.exec(t, insert, f.circle, f.owner, f.student, "pending", week, false)
	f.expectRejected(t, "second pending request", insert, f.circle, f.owner, f.user(t, "second"), "pending", week, false)

	for _, kind := range []string{"ownership_transfer_requested", "ownership_transfer_decided"} {
		f.exec(t, `INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
			VALUES ($1::uuid, $2, 'event', 'ownership_transfer', gen_random_uuid(), 'Title', 'Body', NOW())`, f.student, kind)
		f.expectRejected(t, kind+" preference", `INSERT INTO notification_preferences (user_id, notification_type, enabled)
			VALUES ($1::uuid, $2, FALSE)`, f.owner, kind)
	}
}

func TestAccountClosureMigration_DownUpKeepsOpenAccounts(t *testing.T) {
	f := newClosureMigrationFixture(t)
	f.migrate(t, migration030Up)
	message := f.message(t, f.student)
	request := f.request(t)
	if err := f.down(t); err != nil {
		t.Fatalf("down without closed accounts: %v", err)
	}
	f.expectRejected(t, "restored message constraint", `UPDATE messages SET content = NULL, deleted_at = NOW() WHERE id = $1::uuid`, message)
	f.expectRejected(t, "restored correction constraint", `UPDATE attendance_corrections SET reason = NULL`)
	f.exec(t, `UPDATE users SET deleted_at = NOW(), deleted_firebase_uid_hash = '\x01' WHERE id = $1::uuid`, f.student)
	if f.holds(t, `SELECT reason IS NOT NULL FROM attendance_excuse_requests WHERE id = $1::uuid`, request) {
		t.Error("the earlier excuse trigger was not restored")
	}
	f.migrate(t, migration030Up)
}

func TestAccountClosureMigration_DownRefusesToLoseClosures(t *testing.T) {
	f := newClosureMigrationFixture(t)
	f.migrate(t, migration030Up)
	for _, tc := range []struct{ name, create, remove string }{
		{"deactivated account", `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`,
			`UPDATE users SET deleted_at = NULL WHERE id = $1::uuid`},
		{"transfer", `INSERT INTO circle_ownership_transfers (circle_id, from_user_id, to_user_id, state, expires_at)
			SELECT id, teacher_id, $1::uuid, 'pending', NOW() + INTERVAL '7 days' FROM circles LIMIT 1`,
			`DELETE FROM circle_ownership_transfers WHERE to_user_id = $1::uuid`},
		{"notification", `INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
			VALUES ($1::uuid, 'ownership_transfer_requested', 'x', 'ownership_transfer', gen_random_uuid(), 'Title', 'Body', NOW())`,
			`DELETE FROM notifications WHERE user_id = $1::uuid AND type = 'ownership_transfer_requested'`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f.exec(t, tc.create, f.student)
			if err := f.down(t); err == nil || !strings.Contains(err.Error(), "cannot roll back account closure") {
				t.Fatalf("down error = %v, want a refusal", err)
			}
			f.exec(t, tc.remove, f.student)
		})
	}
	if err := f.down(t); err != nil {
		t.Fatalf("down after removing closure data: %v", err)
	}
}
