//go:build integration

package auth_test

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
)

// restoreFixture is a restored database: the teacher asked for deletion after
// the dump, and the dump still shows them as an open owner of their circle,
// with a waiting ownership request to the supervisor.
type restoreFixture struct {
	*closureFixture
	supervisor string
	waitingFor time.Time
}

func newRestoreFixture(t *testing.T) *restoreFixture {
	t.Helper()
	f := &restoreFixture{closureFixture: newClosureFixture(t)}
	f.repo.EnableStaffClosure(notifications.ProjectAccountClosureNotice)
	f.repo.EnableCircleTakeoverNotices(notifications.ProjectCircleTakeoverAvailable)
	f.supervisor = f.User("Sara")
	f.Join(f.circle, f.supervisor, "supervisor")
	f.Exec(`INSERT INTO user_sessions (session_id, user_id, last_activity_at) VALUES (gen_random_uuid(), $1::uuid, NOW())`, f.teacher)
	f.Exec(`INSERT INTO circle_ownership_transfers (circle_id, from_user_id, to_user_id, expires_at)
		VALUES ($1::uuid, $2::uuid, $3::uuid, NOW() + INTERVAL '7 days')`, f.circle, f.teacher, f.supervisor)
	f.Exec(`INSERT INTO circle_join_requests (circle_id, requester_user_id, source) VALUES ($1::uuid, $2::uuid, 'link')`, f.circle, f.User("Applicant"))
	f.waitingFor = time.Now().Add(20 * 24 * time.Hour).UTC().Truncate(time.Microsecond)
	return f
}

// Restore step 4 re-applies each listed person with their original erasure
// date, so a person still waiting is erased on the day they were told (SP-003),
// and archives the circles they still own, with the archive notices (SP-004).
func TestReapplyErasedList_RestoresDatesAndArchivesOwnedCircles(t *testing.T) {
	f := newRestoreFixture(t)
	erasedAfterDump := f.User("Gone")
	missing := uuid.NewString()
	entries := []auth.ErasedListEntry{
		{UserID: f.teacher, EraseAfter: f.waitingFor, KeepName: true},
		{UserID: erasedAfterDump, EraseAfter: time.Now().Add(-time.Hour).UTC().Truncate(time.Microsecond)},
		{UserID: missing, EraseAfter: time.Now().UTC()},
	}

	result, err := f.repo.ReapplyErasedList(context.Background(), auth.ErasedLists{Entries: entries})
	if err != nil {
		t.Fatalf("ReapplyErasedList: %v", err)
	}
	if result.Reapplied != 2 {
		t.Fatalf("Reapplied = %d, want 2 (the missing ID left nothing)", result.Reapplied)
	}
	if len(result.ArchivedCircles) != 1 || result.ArchivedCircles[0].CircleID.String() != f.circle || result.ArchivedCircles[0].OwnerID.String() != f.teacher {
		t.Fatalf("ArchivedCircles = %+v", result.ArchivedCircles)
	}
	var eraseAfter time.Time
	var keepName, closed bool
	if err := f.Pool.QueryRow(context.Background(), `SELECT erase_after, keep_name, deleted_at IS NOT NULL FROM users WHERE id = $1::uuid`, f.teacher).
		Scan(&eraseAfter, &keepName, &closed); err != nil {
		t.Fatal(err)
	}
	if !eraseAfter.Equal(f.waitingFor) || !keepName || !closed {
		t.Fatalf("teacher: erase_after=%v keep_name=%t closed=%t, want %v true true", eraseAfter, keepName, closed, f.waitingFor)
	}
	if got := f.text(t, `SELECT (erase_after <= NOW())::text FROM users WHERE id = $1::uuid`, erasedAfterDump); got != "true" {
		t.Fatalf("the person erased after the dump is not due again: %s", got)
	}
	for name, sql := range map[string]string{
		"archived circle":           `SELECT is_archived::text FROM circles WHERE id = '` + f.circle + `'`,
		"cancelled transfer":        `SELECT (state = 'cancelled')::text FROM circle_ownership_transfers WHERE circle_id = '` + f.circle + `'`,
		"cancelled join request":    `SELECT (state = 'cancelled')::text FROM circle_join_requests WHERE circle_id = '` + f.circle + `'`,
		"signed out":                `SELECT (count(*) = 0)::text FROM user_sessions WHERE user_id = '` + f.teacher + `'`,
		"student notified":          `SELECT (count(*) = 1)::text FROM notifications WHERE user_id = '` + f.student + `' AND type = 'circle_archived'`,
		"owner not notified":        `SELECT (count(*) = 0)::text FROM notifications WHERE user_id = '` + f.teacher + `'`,
		"supervisor may take over":  `SELECT (count(*) = 1)::text FROM notifications WHERE user_id = '` + f.supervisor + `' AND type = 'circle_takeover_available'`,
		"student not offered":       `SELECT (count(*) = 0)::text FROM notifications WHERE user_id = '` + f.student + `' AND type = 'circle_takeover_available'`,
		"supervisor keeps the role": `SELECT (role = 'supervisor')::text FROM circle_members WHERE user_id = '` + f.supervisor + `'`,
	} {
		if got := f.text(t, sql); got != "true" {
			t.Errorf("%s: %s", name, got)
		}
	}
}

// Running the step twice changes nothing more, and an account already erased
// in the dump is left alone.
func TestReapplyErasedList_IsRepeatableAndLeavesErasedAccounts(t *testing.T) {
	f := newRestoreFixture(t)
	erased := f.User("Erased")
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '31 days', erase_after = NOW() - INTERVAL '1 day', erased_at = NOW() - INTERVAL '1 day', email = NULL
		WHERE id = $1::uuid`, erased)
	before := f.text(t, `SELECT to_jsonb(u)::text FROM users u WHERE id = $1::uuid`, erased)
	entries := []auth.ErasedListEntry{{UserID: f.teacher, EraseAfter: f.waitingFor}, {UserID: erased, EraseAfter: time.Now().UTC(), KeepName: true}}

	if _, err := f.repo.ReapplyErasedList(context.Background(), auth.ErasedLists{Entries: entries}); err != nil {
		t.Fatal(err)
	}
	second, err := f.repo.ReapplyErasedList(context.Background(), auth.ErasedLists{Entries: entries})
	if err != nil {
		t.Fatal(err)
	}
	if len(second.ArchivedCircles) != 0 {
		t.Fatalf("second run archived again: %+v", second.ArchivedCircles)
	}
	if got := f.text(t, `SELECT count(*)::text FROM notifications WHERE user_id = $1::uuid`, f.student); got != "1" {
		t.Fatalf("student notices after two runs = %s, want 1", got)
	}
	if got := f.text(t, `SELECT count(*)::text FROM notifications WHERE user_id = $1::uuid AND type = 'circle_takeover_available'`, f.supervisor); got != "1" {
		t.Fatalf("supervisor takeover notices after two runs = %s, want 1", got)
	}
	if after := f.text(t, `SELECT to_jsonb(u)::text FROM users u WHERE id = $1::uuid`, erased); after != before {
		t.Fatalf("an erased account changed:\nbefore %s\nafter  %s", before, after)
	}
}

// The step needs both notices; without them it changes nothing.
func TestReapplyErasedList_RefusesWithoutArchiveNotices(t *testing.T) {
	f := newClosureFixture(t)
	_, err := f.repo.ReapplyErasedList(context.Background(), auth.ErasedLists{Entries: []auth.ErasedListEntry{{UserID: f.teacher, EraseAfter: time.Now()}}})
	if err == nil || !strings.Contains(err.Error(), "notices are not configured") {
		t.Fatalf("err = %v, want a refusal without archive notices", err)
	}
	if got := f.text(t, `SELECT (deleted_at IS NULL)::text FROM users WHERE id = $1::uuid`, f.teacher); got != "true" {
		t.Fatal("the account changed although the step was refused")
	}
}

func (f *closureFixture) text(t *testing.T, sql string, args ...any) string {
	t.Helper()
	var value string
	if err := f.Pool.QueryRow(context.Background(), sql, args...).Scan(&value); err != nil {
		t.Fatalf("%v\n%s", err, sql)
	}
	return value
}

// Cancelling a deletion never undoes a closure by app staff (F-022).
func TestReapplyErasedList_LeavesStaffClosuresClosed(t *testing.T) {
	f := newRestoreFixture(t)
	closed := f.User("Closed by staff")
	f.Exec(`UPDATE users SET deleted_at = NOW(), closed_by_staff_at = NOW(), erase_after = NOW() + INTERVAL '3 days' WHERE id = $1::uuid`, closed)
	if _, err := f.repo.ReapplyErasedList(context.Background(), auth.ErasedLists{
		Entries: []auth.ErasedListEntry{{UserID: f.teacher, EraseAfter: f.waitingFor}}, Cancelled: []string{closed},
	}); err != nil {
		t.Fatal(err)
	}
	if got := f.text(t, `SELECT (deleted_at = closed_by_staff_at AND erase_after IS NULL)::text FROM users WHERE id = $1::uuid`, closed); got != "true" {
		t.Fatalf("closed by staff and without a date = %s", got)
	}
}

// A person who cancelled their deletion after the dump gets their account back,
// as the cancel did; nobody erased is reopened (Karim, 2026-12-23).
func TestReapplyErasedList_ReopensWhoCancelledAfterTheDump(t *testing.T) {
	f := newRestoreFixture(t)
	cancelled, erased := f.User("Stayed"), f.User("Erased")
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '40 days', erase_after = NOW() - INTERVAL '10 days', keep_name = TRUE WHERE id = $1::uuid`, cancelled)
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '31 days', erase_after = NOW() - INTERVAL '1 day', erased_at = NOW() - INTERVAL '1 day', email = NULL
		WHERE id = $1::uuid`, erased)
	before := f.text(t, `SELECT to_jsonb(u)::text FROM users u WHERE id = $1::uuid`, erased)

	result, err := f.repo.ReapplyErasedList(context.Background(), auth.ErasedLists{
		Entries:   []auth.ErasedListEntry{{UserID: f.teacher, EraseAfter: f.waitingFor}},
		Cancelled: []string{cancelled, erased},
	})
	if err != nil {
		t.Fatalf("ReapplyErasedList: %v", err)
	}
	if result.Reopened != 1 {
		t.Fatalf("Reopened = %d, want 1", result.Reopened)
	}
	if got := f.text(t, `SELECT (deleted_at IS NULL AND erase_after IS NULL AND NOT keep_name)::text FROM users WHERE id = $1::uuid`, cancelled); got != "true" {
		t.Fatalf("the person who cancelled is not open again: %s", got)
	}
	if after := f.text(t, `SELECT to_jsonb(u)::text FROM users u WHERE id = $1::uuid`, erased); after != before {
		t.Fatalf("an erased account changed:\nbefore %s\nafter  %s", before, after)
	}
}
