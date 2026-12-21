//go:build integration

package auth_test

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/google/uuid"
)

type closureFixture struct {
	*testsupport.ProgressFixture
	repo                     *auth.SessionRepository
	teacher, student, circle string
}

func newClosureFixture(t *testing.T) *closureFixture {
	t.Helper()
	f := &closureFixture{ProgressFixture: testsupport.NewProgressFixture(t)}
	f.repo = auth.NewSessionRepository(f.Pool)
	f.teacher, f.student = f.User("Teacher"), f.User("Maryam")
	f.circle = f.Circle("Home", f.teacher)
	f.Join(f.circle, f.student, "student")
	return f
}

// snapshot reads everything closing must leave alone for one person.
func (f *closureFixture) snapshot(t *testing.T, userID string) string {
	t.Helper()
	var rows string
	if err := f.Pool.QueryRow(context.Background(), `
		SELECT jsonb_pretty(jsonb_build_array(
			(SELECT to_jsonb(u) - 'deleted_at' - 'erase_after' - 'keep_name' - 'updated_at' FROM users u WHERE id = $1::uuid),
			(SELECT to_jsonb(p) FROM profiles p WHERE user_id = $1::uuid),
			(SELECT jsonb_agg(m) FROM circle_members m WHERE user_id = $1::uuid),
			(SELECT jsonb_agg(m) FROM messages m WHERE sender_id = $1::uuid),
			(SELECT jsonb_agg(r) FROM attendance_excuse_requests r WHERE student_id = $1::uuid),
			(SELECT jsonb_agg(m) FROM memorization_progress m WHERE student_id = $1::uuid),
			(SELECT jsonb_agg(e) FROM recitation_queue_entries e WHERE student_id = $1::uuid),
			(SELECT jsonb_agg(a) FROM session_attendance a WHERE user_id = $1::uuid)
		))`, userID).Scan(&rows); err != nil {
		t.Fatalf("read the person's data: %v", err)
	}
	return rows
}

func (f *closureFixture) holds(t *testing.T, condition, userID string) bool {
	t.Helper()
	var ok bool
	if err := f.Pool.QueryRow(context.Background(), `SELECT `+condition+` FROM users WHERE id = $1::uuid`, userID).Scan(&ok); err != nil {
		t.Fatalf("read %s: %v", condition, err)
	}
	return ok
}

// device signs the student in on one more device.
func (f *closureFixture) device(t *testing.T) auth.Session {
	t.Helper()
	session := auth.Session{ID: uuid.NewString(), UserID: f.student, LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)}
	if err := f.repo.CreateSession(context.Background(), session); err != nil {
		t.Fatalf("create session: %v", err)
	}
	return session
}

// liveSession starts a session in the circle and records the student in it.
func (f *closureFixture) liveSession(present bool) {
	live := f.Session(f.circle, time.Now())
	f.Exec(`UPDATE sessions SET status = 'active', actual_end = NULL WHERE id = $1::uuid`, live)
	f.Exec(`INSERT INTO session_participant_presence (session_id, user_id, is_currently_present) VALUES ($1::uuid, $2::uuid, $3)`, live, f.student, present)
}

func TestCloseAccount_EndsAccessAndErasesNothing(t *testing.T) {
	ctx := context.Background()
	for _, tc := range []struct {
		name  string
		kind  auth.ClosureKind
		state string
	}{
		{"deactivation", auth.ClosureDeactivation, `deleted_at IS NOT NULL AND erase_after IS NULL AND erased_at IS NULL`},
		{"deletion", auth.ClosureDeletion, `erase_after - deleted_at = INTERVAL '720 hours' AND erased_at IS NULL`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			session := f.Session(f.circle, time.Now().Add(-48*time.Hour))
			f.Recite(testsupport.Recitation{SessionID: session, StudentID: f.student, Surah: 78, From: 1, To: 5, Grade: "good", Notes: "Steady", CompletedAt: time.Now().Add(-47 * time.Hour)})
			f.Attend(session, f.student, "present")
			f.Exec(`UPDATE profiles SET full_name = 'Maryam Ali', country = 'EG', phone = '+201000000000', bio = 'About me', timezone = 'Africa/Cairo' WHERE user_id = $1::uuid`, f.student)
			f.Exec(`INSERT INTO messages (circle_id, sender_id, message_type, content, idempotency_key) VALUES ($1::uuid, $2::uuid, 'text', 'Salam', 'closure-message')`, f.circle, f.student)
			f.Exec(`INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason) VALUES ($1::uuid, $2::uuid, $3::uuid, 'Ill')`, f.circle, f.student, session)
			device := f.device(t)
			f.device(t)
			if err := f.repo.UpsertDeviceToken(ctx, f.student, "closure-token", "android", nil); err != nil {
				t.Fatal(err)
			}
			before := f.snapshot(t, f.student)
			for _, seeded := range []string{"Maryam Ali", "Salam", "Ill", "Steady", "present"} {
				if !strings.Contains(before, seeded) {
					t.Fatalf("the snapshot does not cover %q", seeded)
				}
			}

			eraseAfter, err := f.repo.CloseAccount(ctx, f.student, auth.AccountClosure{Kind: tc.kind})
			if err != nil {
				t.Fatalf("CloseAccount: %v", err)
			}

			if !f.holds(t, tc.state, f.student) {
				t.Errorf("state after closing does not match %q", tc.state)
			}
			if (eraseAfter != nil) != (tc.kind == auth.ClosureDeletion) {
				t.Errorf("returned erasure date = %v", eraseAfter)
			}
			if after := f.snapshot(t, f.student); after != before {
				t.Errorf("closing changed the person's data\nbefore: %s\nafter: %s", before, after)
			}
			if f.holds(t, `EXISTS (SELECT 1 FROM user_sessions WHERE user_id = users.id) OR EXISTS (SELECT 1 FROM device_tokens WHERE user_id = users.id)`, f.student) {
				t.Error("a backend session or device token survived")
			}
			if _, err := f.repo.GetByID(ctx, device.ID); !errors.Is(err, auth.ErrSessionNotFound) {
				t.Errorf("old session = %v, want %v", err, auth.ErrSessionNotFound)
			}
			if err := f.repo.UpsertDeviceToken(ctx, f.student, "closure-token", "android", nil); !errors.Is(err, auth.ErrAccountDeleted) {
				t.Errorf("new device token = %v, want %v", err, auth.ErrAccountDeleted)
			}
			if err := f.repo.CreateSession(ctx, auth.Session{ID: uuid.NewString(), UserID: f.student, LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)}); !errors.Is(err, auth.ErrAccountDeleted) {
				t.Errorf("new session = %v, want %v", err, auth.ErrAccountDeleted)
			}
			if _, err := f.repo.GetUserProfileByUserID(ctx, f.student); !errors.Is(err, auth.ErrUserNotFound) {
				t.Errorf("profile = %v, want %v", err, auth.ErrUserNotFound)
			}

			f.Exec(`CREATE TABLE first_closure AS SELECT id, deleted_at, erase_after FROM users WHERE deleted_at IS NOT NULL`)
			if _, err := f.repo.CloseAccount(ctx, f.student, auth.AccountClosure{Kind: auth.ClosureDeletion}); !errors.Is(err, auth.ErrAccountDeleted) {
				t.Errorf("repeated closure = %v, want %v", err, auth.ErrAccountDeleted)
			}
			if !f.holds(t, `EXISTS (SELECT 1 FROM first_closure f WHERE f.id = users.id AND f.deleted_at = users.deleted_at AND f.erase_after IS NOT DISTINCT FROM users.erase_after)`, f.student) {
				t.Error("a repeated request moved the dates")
			}
		})
	}
}

func TestCloseAccount_RefusalsChangeNothing(t *testing.T) {
	ctx := context.Background()
	for _, tc := range []struct {
		name    string
		prepare func(*closureFixture)
		archive []uuid.UUID
		want    error
	}{
		{"present in a live session", func(f *closureFixture) { f.liveSession(true) }, nil, auth.ErrAccountActiveSession},
		{"supervisor", func(f *closureFixture) { f.Join(f.Circle("Other", f.teacher), f.student, "supervisor") }, nil, auth.ErrAccountIneligible},
		{"teacher", func(f *closureFixture) { f.Join(f.Circle("Other", f.teacher), f.student, "teacher") }, nil, auth.ErrAccountIneligible},
		{"owner", func(f *closureFixture) { f.Circle("Own", f.student) }, nil, auth.ErrAccountIneligible},
		{"names a circle they do not own", func(*closureFixture) {}, []uuid.UUID{uuid.New()}, auth.ErrCirclesUnsettled},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			tc.prepare(f)
			device := f.device(t)
			if _, err := f.repo.CloseAccount(ctx, f.student, auth.AccountClosure{Kind: auth.ClosureDeletion, ArchiveCircleIDs: tc.archive}); !errors.Is(err, tc.want) {
				t.Fatalf("CloseAccount = %v, want %v", err, tc.want)
			}
			f.expectOpen(t, device)
		})
	}
}

func (f *closureFixture) expectOpen(t *testing.T, device auth.Session) {
	t.Helper()
	if !f.holds(t, `deleted_at IS NULL AND erase_after IS NULL`, f.student) {
		t.Error("the failed closure changed the account")
	}
	if _, err := f.repo.GetByID(context.Background(), device.ID); err != nil {
		t.Errorf("the failed closure ended a session: %v", err)
	}
}

func TestCloseAccount_RollsBackWhenTheLastStepFails(t *testing.T) {
	f := newClosureFixture(t)
	device := f.device(t)
	f.Exec(`CREATE FUNCTION fail_session_delete() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fail'; END $$`)
	f.Exec(`CREATE TRIGGER fail_session_delete BEFORE DELETE ON user_sessions FOR EACH ROW EXECUTE FUNCTION fail_session_delete()`)
	if _, err := f.repo.CloseAccount(context.Background(), f.student, auth.AccountClosure{Kind: auth.ClosureDeletion}); err == nil || !strings.Contains(err.Error(), "revoke sessions") {
		t.Fatalf("CloseAccount = %v, want a session failure", err)
	}
	f.expectOpen(t, device)
}

func TestCloseAccount_AllowsAPersonWhoLeftTheLiveSession(t *testing.T) {
	f := newClosureFixture(t)
	f.liveSession(false)
	if _, err := f.repo.CloseAccount(context.Background(), f.student, auth.AccountClosure{Kind: auth.ClosureDeletion}); err != nil {
		t.Fatalf("CloseAccount = %v, want success", err)
	}
}

// The question is for people whose name stands on somebody else's record. A
// past teacher who is only a student today is still asked.
func TestCloseAccount_AsksAboutTheNameOnlyAfterWritingAboutOthers(t *testing.T) {
	ctx := context.Background()
	recite := func(f *closureFixture, reciter, grade, notes string) string {
		return f.Recite(testsupport.Recitation{SessionID: f.Session(f.circle, time.Now().Add(-time.Hour)), StudentID: reciter, Surah: 78, From: 1, To: 5, Grade: grade, Notes: notes, CompletedAt: time.Now()})
	}
	resolve := func(f *closureFixture) {
		f.Exec(`UPDATE recitation_queue_entries SET resolved_by = $1::uuid`, f.student)
	}
	for _, tc := range []struct {
		name  string
		write func(f *closureFixture, other string)
		want  bool
	}{
		{"graded by others", func(f *closureFixture, _ string) { recite(f, f.student, "good", "Steady") }, false},
		{"own record only", func(f *closureFixture, _ string) { recite(f, f.student, "good", ""); resolve(f) }, false},
		{"ended a turn with no grade", func(f *closureFixture, other string) { recite(f, other, "", ""); resolve(f) }, false},
		{"grade", func(f *closureFixture, other string) { recite(f, other, "good", ""); resolve(f) }, true},
		{"note", func(f *closureFixture, other string) { recite(f, other, "", "Steady"); resolve(f) }, true},
		{"grade correction", func(f *closureFixture, other string) {
			f.Regrade(recite(f, other, "good", ""), "excellent", time.Now())
			f.Exec(`UPDATE recitation_grade_changes SET changed_by = $1::uuid`, f.student)
		}, true},
		{"surah assessment", func(f *closureFixture, other string) {
			f.Assess(f.circle, other, f.student, 78, "memorized", time.Now())
		}, true},
		{"attendance correction", func(f *closureFixture, other string) {
			session := f.Session(f.circle, time.Now().Add(-time.Hour))
			f.Attend(session, other, "absent")
			f.CorrectAttendance(session, other, "present", time.Now())
			f.Exec(`UPDATE attendance_corrections SET actor_id = $1::uuid`, f.student)
		}, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			other := f.User("Other")
			f.Join(f.circle, other, "student")
			tc.write(f, other)

			status, err := f.repo.AccountClosureStatus(ctx, f.student)
			if err != nil || status.AskKeepName != tc.want {
				t.Fatalf("ask about the name = %t (err=%v), want %t", status.AskKeepName, err, tc.want)
			}
			_, err = f.repo.CloseAccount(ctx, f.student, auth.AccountClosure{Kind: auth.ClosureDeletion})
			if tc.want != errors.Is(err, auth.ErrNameAnswerRequired) {
				t.Fatalf("deletion without an answer = %v, want a refusal: %t", err, tc.want)
			}
			if tc.want != f.holds(t, `deleted_at IS NULL`, f.student) {
				t.Fatalf("account still open = %t, want %t", !tc.want, tc.want)
			}
		})
	}
}

func TestCloseAccount_StoresTheAnswerAboutTheName(t *testing.T) {
	keep, drop := true, false
	for _, tc := range []struct {
		name    string
		closure auth.AccountClosure
		graded  bool
		want    string
	}{
		{"agreed", auth.AccountClosure{Kind: auth.ClosureDeletion, KeepName: &keep}, true, `keep_name`},
		{"refused", auth.AccountClosure{Kind: auth.ClosureDeletion, KeepName: &drop}, true, `NOT keep_name`},
		{"answered without being asked", auth.AccountClosure{Kind: auth.ClosureDeletion, KeepName: &keep}, false, `NOT keep_name`},
		{"deactivation never asks", auth.AccountClosure{Kind: auth.ClosureDeactivation}, true, `NOT keep_name`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			if tc.graded {
				other := f.User("Other")
				f.Join(f.circle, other, "student")
				f.Assess(f.circle, other, f.student, 78, "memorized", time.Now())
			}
			if _, err := f.repo.CloseAccount(context.Background(), f.student, tc.closure); err != nil {
				t.Fatal(err)
			}
			if !f.holds(t, `deleted_at IS NOT NULL AND `+tc.want, f.student) {
				t.Fatalf("stored answer is not %s", tc.want)
			}
		})
	}
}

func TestAccountClosureStatus_ListsWhatMustBeSettled(t *testing.T) {
	ctx := context.Background()
	f := newClosureFixture(t)
	quiet, archived := f.Circle("Quiet", f.teacher), f.Circle("Archived", f.teacher)
	f.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, archived)
	f.liveSession(true)

	owner, err := f.repo.AccountClosureStatus(ctx, f.teacher)
	if err != nil {
		t.Fatal(err)
	}
	if owner.Available || owner.InLiveSession || len(owner.OwnedCircles) != 2 ||
		owner.OwnedCircles[0] != (auth.OwnedCircle{ID: uuid.MustParse(f.circle), Name: "Home", HasActiveSession: true}) ||
		owner.OwnedCircles[1] != (auth.OwnedCircle{ID: uuid.MustParse(quiet), Name: "Quiet"}) {
		t.Errorf("owner status = %+v, want unavailable, with Home live and Quiet not", owner)
	}
	student, err := f.repo.AccountClosureStatus(ctx, f.student)
	if err != nil {
		t.Fatal(err)
	}
	if !student.Available || !student.InLiveSession || student.OwnedCircles == nil || len(student.OwnedCircles) != 0 {
		t.Errorf("student status = %+v, want available, in a live session, and an empty list", student)
	}
}
