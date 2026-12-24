//go:build integration

package auth_test

import (
	"context"
	"errors"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/jackc/pgx/v5"
)

const (
	// personalMark is in every text that belongs to the leaving person.
	personalMark = "leavingmark"
	// othersMark is in every text about somebody else that the person wrote.
	othersMark = "othersmark"
)

// newErasureFixture fills every column that can hold text about the student.
// The student has also taught a neighbor, so they wrote about somebody else.
func newErasureFixture(t *testing.T) (f *closureFixture, neighbor string) {
	t.Helper()
	f = newClosureFixture(t)
	f.repo.SetChatErasure(chat.EraseMessagesAndUploads)
	neighbor = f.User("Neighbor")
	f.Join(f.circle, neighbor, "student")
	session := f.Session(f.circle, time.Now().Add(-48*time.Hour))
	for _, record := range []struct{ student, writer, mark string }{
		{f.student, f.teacher, personalMark}, {neighbor, f.student, othersMark},
	} {
		recitation := f.Recite(testsupport.Recitation{SessionID: session, StudentID: record.student, Surah: 78, From: 1, To: 5, Grade: "good",
			Notes: record.mark, CompletedAt: time.Now().Add(-47 * time.Hour)})
		f.Exec(`INSERT INTO recitation_grade_changes (queue_entry_id, previous_grade, new_grade, previous_notes, new_notes, changed_by)
			SELECT queue_entry_id, grade, grade, 'old ' || $2, notes, $3::uuid FROM memorization_progress WHERE id = $1::uuid`, recitation, record.mark, record.writer)
		f.Attend(session, record.student, "absent")
		f.Exec(`INSERT INTO attendance_corrections (session_id, user_id, actor_id, reason, previous_status, new_status)
			VALUES ($1::uuid, $2::uuid, $3::uuid, $4, 'absent', 'present')`, session, record.student, record.writer, record.mark)
		f.Exec(`INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason) VALUES ($1::uuid, $2::uuid, $3::uuid, $4)`,
			f.circle, record.student, session, record.mark)
		f.Exec(`INSERT INTO messages (circle_id, sender_id, message_type, content, idempotency_key) VALUES ($1::uuid, $2::uuid, 'text', $3, 'erasure-message')`,
			f.circle, record.student, record.mark)
		f.Exec(`INSERT INTO chat_uploads (uploader_id, authorization_circle_id, object_key, mime_type, original_file_name, size_bytes, state)
			VALUES ($1::uuid, $2::uuid, 'chat/' || $1, 'image/png', $3, 10, 'attached')`, record.student, f.circle, record.mark)
		f.Exec(`INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at)
			VALUES ($1::uuid, 'grade_posted', 'erasure-' || $1, 'session', $2::uuid, $3, $3, NOW())`, record.student, session, record.mark)
		f.Exec(`INSERT INTO notification_preferences (user_id, notification_type, enabled) VALUES ($1::uuid, 'grade_posted', FALSE)`, record.student)
		f.Exec(`INSERT INTO next_assignments (circle_id, student_id, part, surah_id, from_ayah, to_ayah) VALUES ($1::uuid, $2::uuid, 'revision', 78, 1, 5)`, f.circle, record.student)
	}
	f.Exec(`UPDATE users SET email = $2 || '@example.com', firebase_uid = 'uid-' || $2, terms_version = $2, terms_accepted_at = NOW() WHERE id = $1::uuid`, f.student, personalMark)
	f.Exec(`UPDATE profiles SET display_name = $2, full_name = $2, country = $2, phone = $2, bio = $2, avatar_url = $2, timezone = $2,
		preferred_language = 'en', completed_at = NOW(), birth_year = 1990 WHERE user_id = $1::uuid`, f.student, personalMark)
	// A report the person made stays for staff without their ID or note (OQ-077).
	f.Exec(`INSERT INTO chat_reports (reporter_user_id, reported_user_id, reason, note) VALUES ($1::uuid, $2::uuid, 'harassment', $3)`,
		f.student, neighbor, personalMark)
	elsewhere := f.Circle("Elsewhere", f.teacher)
	f.Exec(`INSERT INTO circle_invitations (circle_id, inviter_user_id, recipient_user_id, role) VALUES ($1::uuid, $2::uuid, $3::uuid, 'student')`, elsewhere, f.teacher, f.student)
	f.Exec(`INSERT INTO circle_invitations (circle_id, inviter_user_id, recipient_user_id, role) VALUES ($1::uuid, $2::uuid, $3::uuid, 'student')`, elsewhere, f.student, neighbor)
	return f, neighbor
}

// mentions lists every column of the database that contains the text.
func (f *closureFixture) mentions(t *testing.T, text string) []string {
	t.Helper()
	rows, err := f.Pool.Query(context.Background(), `SELECT table_name::text FROM information_schema.tables WHERE table_schema = current_schema()`)
	if err != nil {
		t.Fatal(err)
	}
	tables, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatal(err)
	}
	var found []string
	for _, table := range tables {
		rows, err := f.Pool.Query(context.Background(), `SELECT DISTINCT c.key FROM `+pgx.Identifier{table}.Sanitize()+` r, jsonb_each_text(to_jsonb(r)) c
			WHERE c.value ILIKE '%' || $1 || '%'`, text)
		if err != nil {
			t.Fatal(err)
		}
		columns, err := pgx.CollectRows(rows, pgx.RowTo[string])
		if err != nil {
			t.Fatal(err)
		}
		for _, column := range columns {
			found = append(found, table+"."+column)
		}
	}
	slices.Sort(found)
	return found
}

func (f *closureFixture) count(t *testing.T, query string, args ...any) int {
	t.Helper()
	var n int
	if err := f.Pool.QueryRow(context.Background(), `SELECT count(*) FROM `+query, args...).Scan(&n); err != nil {
		t.Fatalf("%v\n%s", err, query)
	}
	return n
}

func (f *closureFixture) erase(t *testing.T) {
	t.Helper()
	if erased, err := f.repo.EraseAccount(context.Background(), f.student); err != nil || !erased {
		t.Fatalf("EraseAccount = %t, %v; want true", erased, err)
	}
}

// keepName answers the name question as if the person had agreed.
func keepName(f *closureFixture, t *testing.T) time.Time {
	closed := deletionDue(f, t)
	f.Exec(`UPDATE users SET keep_name = TRUE WHERE id = $1::uuid`, f.student)
	return closed
}

// legacyClosed is an account closed by the old rule: closed long ago, with a
// date in the past and no email.
func legacyClosed(f *closureFixture, _ *testing.T) time.Time {
	closed := time.Now().AddDate(0, -6, 0)
	f.Exec(`UPDATE users SET deleted_at = $2, erase_after = $2, email = NULL WHERE id = $1::uuid`, f.student, closed)
	f.Exec(`UPDATE circle_invitations SET state = 'revoked', resolved_at = NOW()`)
	return closed
}

// SC-009, CQ19, CQ23, CQ29, CQ30. The Firebase UID goes in the last step, after
// Firebase answers.
func TestEraseAccount_LeavesNoTextAboutThePerson(t *testing.T) {
	seeded := []string{
		"attendance_corrections.reason", "attendance_excuse_requests.reason", "chat_reports.note", "chat_uploads.original_file_name",
		"memorization_progress.notes", "messages.content", "messages.search_vector", "notifications.body", "notifications.title",
		"profiles.avatar_url", "profiles.bio", "profiles.country", "profiles.display_name", "profiles.full_name", "profiles.phone", "profiles.timezone",
		"recitation_grade_changes.new_notes", "recitation_grade_changes.previous_notes", "recitation_queue_entries.teacher_notes",
		"users.email", "users.firebase_uid", "users.terms_version",
	}
	var planned []string
	for table, rule := range erasureInventory {
		for _, column := range strings.Fields(rule.erase + " " + rule.unlessNameKept) {
			planned = append(planned, table+"."+column)
		}
	}
	for _, column := range seeded {
		if table, _, _ := strings.Cut(column, "."); !erasureInventory[table].rowsDeleted && !slices.Contains(planned, column) {
			t.Errorf("the inventory does not erase %s", column)
		}
	}
	notText := []string{"profiles.completed_at", "profiles.preferred_language", "profiles.birth_year", "messages.is_pinned", "messages.pinned_at",
		"chat_uploads.state", "circle_invitations.state", "circle_ownership_transfers.state", "chat_reports.reporter_user_id", "users.terms_accepted_at", "users.is_staff"}
	for _, column := range planned {
		if !slices.Contains(seeded, column) && !slices.Contains(notText, column) {
			t.Errorf("the fixture does not fill %s", column)
		}
	}
	// A later change time would hide the kept grade from staff who have left
	// (scopedCTEs in the progress package).
	changedNow := `(SELECT updated_at FROM memorization_progress UNION ALL SELECT updated_at FROM recitation_queue_entries) r WHERE updated_at > NOW() - INTERVAL '1 day'`
	for _, tc := range []struct {
		name  string
		close func(*closureFixture, *testing.T) time.Time
		left  []string
	}{
		{"name not kept", deletionDue, []string{"users.firebase_uid"}},
		{"account closed under the old rule", legacyClosed, []string{"users.firebase_uid"}},
		{"name kept", keepName, []string{
			"attendance_corrections.reason", "memorization_progress.notes", "profiles.display_name",
			"recitation_grade_changes.new_notes", "recitation_grade_changes.previous_notes", "recitation_queue_entries.teacher_notes", "users.firebase_uid",
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f, neighbor := newErasureFixture(t)
			if got := f.mentions(t, personalMark); !slices.Equal(got, seeded) {
				t.Fatalf("the fixture fills %v, want %v", got, seeded)
			}
			aboutOthers := f.mentions(t, othersMark)
			tc.close(f, t)
			if got := f.count(t, `next_assignments WHERE student_id = $1::uuid`, f.student); got != 1 {
				t.Error("closing the account deleted the assignment, which returns with it")
			}
			// Closing already removes these, so put them back.
			f.Exec(`INSERT INTO user_sessions (user_id, last_activity_at, device_name) VALUES ($1::uuid, NOW(), $2)`, f.student, personalMark)
			f.Exec(`INSERT INTO device_tokens (user_id, token, platform, device_label) VALUES ($1::uuid, $2::text, 'android', $2::text)`, f.student, personalMark)

			f.erase(t)

			if got := f.mentions(t, personalMark); !slices.Equal(got, tc.left) {
				t.Errorf("columns that still name the person = %v, want %v", got, tc.left)
			}
			if got := f.mentions(t, othersMark); !slices.Equal(got, aboutOthers) {
				t.Errorf("columns about others = %v, want %v", got, aboutOthers)
			}
			if !f.holds(t, `erased_at IS NOT NULL AND deleted_at IS NOT NULL AND email IS NULL AND terms_accepted_at IS NULL`, f.student) {
				t.Error("the account is not marked as erased")
			}
			for query, want := range map[string]int{
				`notifications WHERE user_id = $1::uuid`:                                                                              0,
				`notification_preferences WHERE user_id = $1::uuid`:                                                                   0,
				`next_assignments WHERE student_id = $1::uuid`:                                                                        0,
				`circle_invitations WHERE state = 'pending' AND $1::uuid IN (inviter_user_id, recipient_user_id)`:                     0,
				`profiles WHERE user_id = $1::uuid AND (preferred_language <> 'ar' OR timezone <> 'UTC' OR completed_at IS NOT NULL)`: 0,
				`profiles WHERE user_id = $1::uuid AND birth_year IS NOT NULL`:                                                        0,
				`memorization_progress WHERE student_id = $1::uuid AND grade = 'good'`:                                                1,
				`recitation_queue_entries WHERE student_id = $1::uuid AND grade = 'good'`:                                             1,
				`session_attendance WHERE user_id = $1::uuid`:                                                                         1,
				`attendance_corrections WHERE user_id = $1::uuid AND new_status = 'present'`:                                          1,
				`circle_members WHERE user_id = $1::uuid`:                                                                             1,
			} {
				if got := f.count(t, query, f.student); got != want {
					t.Errorf("%s = %d rows, want %d", query, got, want)
				}
			}
			if got := f.count(t, changedNow); got != 0 {
				t.Errorf("erasure changed the time of %d kept records", got)
			}
			if got := f.count(t, `chat_reports WHERE reporter_user_id IS NULL AND note IS NULL AND reported_user_id = $1::uuid`, neighbor); got != 1 {
				t.Errorf("the person's report about a neighbor = %d anonymous rows, want 1", got)
			}
			if got := f.count(t, `notification_preferences WHERE user_id = $1::uuid`, neighbor); got != 1 {
				t.Error("erasure changed another person's settings")
			}
			if got := f.count(t, `next_assignments WHERE student_id = $1::uuid`, neighbor); got != 1 {
				t.Error("erasure deleted another person's assignment")
			}
		})
	}
}

// A person closes once, so an owner's or a recipient's request can only be
// left by an older version or a race. FR-045 names it all the same.
func TestEraseAccount_CancelsPendingTransfers(t *testing.T) {
	f, _ := newErasureFixture(t)
	f.Exec(`INSERT INTO circle_ownership_transfers (circle_id, from_user_id, to_user_id, expires_at) VALUES ($1::uuid, $2::uuid, $3::uuid, NOW() + INTERVAL '1 day')`,
		f.circle, f.teacher, f.student)
	deletionDue(f, t)
	f.Exec(`UPDATE circle_ownership_transfers SET state = 'pending', resolved_at = NULL`)
	f.erase(t)
	if got := f.count(t, `circle_ownership_transfers WHERE state = 'cancelled' AND resolved_at IS NOT NULL`); got != 1 {
		t.Error("the pending transfer was not cancelled")
	}
}

// FR-047, FR-048, CQ5: only an account past its date is erased, and only once.
func TestEraseAccount_TouchesOnlyDueAccounts(t *testing.T) {
	for _, tc := range []struct {
		name  string
		close func(*closureFixture, *testing.T)
		due   bool
	}{
		{"open", func(*closureFixture, *testing.T) {}, false},
		{"deactivated for a year", func(f *closureFixture, t *testing.T) {
			deactivate(f, t)
			f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '1 year' WHERE id = $1::uuid`, f.student)
		}, false},
		{"waiting, one minute left", func(f *closureFixture, t *testing.T) {
			requestDeletion(f, t)
			f.Exec(`UPDATE users SET erase_after = NOW() + INTERVAL '1 minute' WHERE id = $1::uuid`, f.student)
		}, false},
		{"restored after the request", func(f *closureFixture, t *testing.T) {
			closed := requestDeletion(f, t)
			if _, _, _, err := f.signIn(t, closed.Add(time.Second), true); err != nil {
				t.Fatal(err)
			}
		}, false},
		{"due", func(f *closureFixture, t *testing.T) { deletionDue(f, t) }, true},
		{"already erased", func(f *closureFixture, t *testing.T) { deletionDue(f, t); f.erase(t) }, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f, _ := newErasureFixture(t)
			tc.close(f, t)
			before := f.snapshot(t, f.student)

			due, err := f.repo.ListDueErasures(context.Background(), nil, 10)
			if err != nil || slices.Contains(due, f.student) != tc.due {
				t.Errorf("ListDueErasures = %v, %v; want the student: %t", due, err, tc.due)
			}
			erased, err := f.repo.EraseAccount(context.Background(), f.student)
			if err != nil || erased != tc.due {
				t.Fatalf("EraseAccount = %t, %v; want %t", erased, err, tc.due)
			}
			if after := f.snapshot(t, f.student); (after != before) != tc.due {
				t.Errorf("data changed: %t, want %t", after != before, tc.due)
			}
		})
	}
}

// FR-047: an interrupted step leaves no half-erased account, and a retry works.
func TestEraseAccount_FailureChangesNothing(t *testing.T) {
	f, _ := newErasureFixture(t)
	deletionDue(f, t)
	before := f.mentions(t, personalMark)
	outage := errors.New("chat erasure failed")
	f.repo.SetChatErasure(func(ctx context.Context, tx pgx.Tx, userID string) error {
		return errors.Join(chat.EraseMessagesAndUploads(ctx, tx, userID), outage)
	})
	if _, err := f.repo.EraseAccount(context.Background(), f.student); !errors.Is(err, outage) {
		t.Fatalf("EraseAccount = %v, want %v", err, outage)
	}
	if got := f.mentions(t, personalMark); !slices.Equal(got, before) {
		t.Errorf("after a failure %v still name the person, want %v", got, before)
	}
	f.repo.SetChatErasure(chat.EraseMessagesAndUploads)
	f.erase(t)
}

// Marking an account erased while its messages stay would hide them for good.
func TestEraseAccount_RefusesWithoutChatErasure(t *testing.T) {
	f := newClosureFixture(t)
	deletionDue(f, t)
	if erased, err := f.repo.EraseAccount(context.Background(), f.student); err == nil || erased {
		t.Fatalf("EraseAccount = %t, %v; want an error", erased, err)
	}
	if !f.holds(t, `erased_at IS NULL`, f.student) {
		t.Error("the account was marked as erased")
	}
}

// FR-049, CQ18: exactly one of the two takes effect. The date moves into the
// past while both run, so either may come first.
func TestEraseAccount_RacesWithRestore(t *testing.T) {
	const runs = 100
	f, _ := newErasureFixture(t)
	outcomes := map[string]int{}
	for run := range runs {
		person := f.User(personalMark)
		uid := strings.ReplaceAll(person, "-", "")
		f.Exec(`UPDATE users SET firebase_uid = $2, deleted_at = NOW() - INTERVAL '30 days', erase_after = clock_timestamp() + $3::int * INTERVAL '1 millisecond' WHERE id = $1::uuid`,
			person, uid, run%12)
		var (
			wg                   sync.WaitGroup
			restored, wasErased  bool
			restoreErr, eraseErr error
			ctx, cancel          = context.WithTimeout(context.Background(), 20*time.Second)
			session, authTime    = auth.Session{ID: person, LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)}, time.Now()
		)
		wg.Add(2)
		go func() {
			defer wg.Done()
			_, restored, restoreErr = f.repo.StartSession(ctx, auth.SignIn{FirebaseUID: uid, AuthTime: authTime, Session: session, CancelDeletion: true})
		}()
		go func() {
			defer wg.Done()
			for eraseErr == nil && !wasErased && ctx.Err() == nil && !f.holds(t, `deleted_at IS NULL`, person) {
				wasErased, eraseErr = f.repo.EraseAccount(ctx, person)
			}
		}()
		wg.Wait()
		cancel()

		if eraseErr != nil || restored == wasErased || (restoreErr != nil && !errors.Is(restoreErr, auth.ErrAccountDeleted)) {
			t.Fatalf("run %d: restored %t (%v), erased %t (%v)", run, restored, restoreErr, wasErased, eraseErr)
		}
		whole := `deleted_at IS NULL AND erased_at IS NULL AND email IS NOT NULL AND EXISTS (SELECT 1 FROM profiles WHERE user_id = users.id) AND EXISTS (SELECT 1 FROM user_sessions WHERE user_id = users.id)`
		if wasErased {
			whole = `erased_at IS NOT NULL AND email IS NULL AND NOT EXISTS (SELECT 1 FROM profiles WHERE user_id = users.id) AND NOT EXISTS (SELECT 1 FROM user_sessions WHERE user_id = users.id)`
		}
		if !f.holds(t, whole, person) {
			t.Fatalf("run %d left a mixed state (erased %t)", run, wasErased)
		}
		outcomes[map[bool]string{true: "erased", false: "restored"}[wasErased]]++
	}
	if outcomes["erased"] == 0 || outcomes["restored"] == 0 {
		t.Fatalf("the race never went both ways: %v", outcomes)
	}
	t.Logf("%d runs: %v", runs, outcomes)
}
