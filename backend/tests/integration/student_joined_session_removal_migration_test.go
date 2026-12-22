//go:build integration

package integration

import (
	"os"
	"path/filepath"
	"testing"
)

const (
	migration032Up   = "000032_remove_student_joined_session.up.sql"
	migration032Down = "000032_remove_student_joined_session.down.sql"
)

// newStudentJoinedSessionFixture returns a schema migrated through 000030 with
// one stored setting and one history row of the removed type (FR-013).
func newStudentJoinedSessionFixture(t *testing.T) *closureMigrationFixture {
	t.Helper()
	f := newClosureMigrationFixture(t)
	f.migrate(t, migration030Up)
	f.exec(t, `INSERT INTO notification_preferences (user_id, notification_type, enabled)
		VALUES ($1::uuid, 'student_joined_session', FALSE), ($1::uuid, 'student_joined_circle', FALSE)`, f.owner)
	f.exec(t, `INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
		VALUES ($1::uuid, 'student_joined_session', 'joined', 'session', $2::uuid, 'Title', 'Body', NOW())`, f.owner, f.session)
	return f
}

func (f *closureMigrationFixture) down032(t *testing.T) {
	t.Helper()
	sql, err := os.ReadFile(filepath.Join("..", "..", "migrations", migration032Down))
	if err != nil {
		t.Fatal(err)
	}
	f.exec(t, string(sql))
}

const insertJoinedSessionSetting = `INSERT INTO notification_preferences (user_id, notification_type, enabled)
	VALUES ($1::uuid, 'student_joined_session', FALSE)`

func TestStudentJoinedSessionRemoval_DeletesOnlyTheRemovedType(t *testing.T) {
	f := newStudentJoinedSessionFixture(t)
	f.migrate(t, migration032Up)

	if f.holds(t, `SELECT EXISTS (SELECT 1 FROM notification_preferences WHERE notification_type = 'student_joined_session')`) {
		t.Error("a stored student_joined_session setting survived the migration")
	}
	if f.holds(t, `SELECT EXISTS (SELECT 1 FROM notifications WHERE type = 'student_joined_session')`) {
		t.Error("a student_joined_session history row survived the migration")
	}
	if !f.holds(t, `SELECT NOT enabled FROM notification_preferences
		WHERE user_id = $1::uuid AND notification_type = 'student_joined_circle'`, f.owner) {
		t.Error("the migration changed the student_joined_circle setting")
	}
	if !f.holds(t, `SELECT NOT enabled FROM notification_preferences
		WHERE user_id = $1::uuid AND notification_type = 'session_ended'`, f.student) {
		t.Error("the migration changed another stored setting")
	}
	if !f.holds(t, `SELECT EXISTS (SELECT 1 FROM notifications WHERE user_id = $1::uuid AND type = 'session_ended')`, f.student) {
		t.Error("the migration deleted another history row")
	}

	f.expectRejected(t, "new setting", insertJoinedSessionSetting, f.student)
	f.expectRejected(t, "new history row", `INSERT INTO notifications
		(user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
		VALUES ($1::uuid, 'student_joined_session', 'again', 'session', $2::uuid, 'Title', 'Body', NOW())`, f.student, f.session)
}

func TestStudentJoinedSessionRemoval_DownAllowsTheTypeAndUpRemovesItAgain(t *testing.T) {
	f := newStudentJoinedSessionFixture(t)
	f.migrate(t, migration032Up)
	f.down032(t)

	f.exec(t, insertJoinedSessionSetting, f.student)
	f.migrate(t, migration032Up)
	if f.holds(t, `SELECT EXISTS (SELECT 1 FROM notification_preferences WHERE notification_type = 'student_joined_session')`) {
		t.Error("re-running the migration kept a student_joined_session setting")
	}
}
