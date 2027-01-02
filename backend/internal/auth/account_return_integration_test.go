//go:build integration

package auth_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/google/uuid"
)

// uid reads the student's Firebase UID.
func (f *closureFixture) uid(t *testing.T) string {
	t.Helper()
	var uid string
	if err := f.Pool.QueryRow(context.Background(), `SELECT firebase_uid FROM users WHERE id = $1::uuid`, f.student).Scan(&uid); err != nil {
		t.Fatal(err)
	}
	return uid
}

// closedAt closes the student's account and returns the closing time.
func (f *closureFixture) closedAt(t *testing.T, kind auth.ClosureKind) time.Time {
	t.Helper()
	closure := auth.AccountClosure{Kind: kind}
	if kind == auth.ClosureDeletion {
		closure.KeepName = new(bool)
	}
	if _, err := f.repo.CloseAccount(context.Background(), f.student, closure); err != nil {
		t.Fatalf("CloseAccount: %v", err)
	}
	var closed time.Time
	if err := f.Pool.QueryRow(context.Background(), `SELECT deleted_at FROM users WHERE id = $1::uuid`, f.student).Scan(&closed); err != nil {
		t.Fatal(err)
	}
	return closed
}

func (f *closureFixture) signIn(t *testing.T, authTime time.Time, cancelDeletion bool) (auth.Session, string, bool, error) {
	t.Helper()
	session := auth.Session{ID: uuid.NewString(), LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)}
	userID, restored, err := f.repo.StartSession(context.Background(), auth.SignIn{
		FirebaseUID: f.uid(t), AuthTime: authTime, Session: session, CancelDeletion: cancelDeletion,
	})
	return session, userID, restored, err
}

func (f *closureFixture) sessions(t *testing.T) int {
	t.Helper()
	var count int
	if err := f.Pool.QueryRow(context.Background(), `SELECT count(*) FROM user_sessions WHERE user_id = $1::uuid`, f.student).Scan(&count); err != nil {
		t.Fatal(err)
	}
	return count
}

func TestStartSession_ByAccountState(t *testing.T) {
	later := func(closed time.Time) time.Time { return closed.Add(time.Second) }
	earlier := func(closed time.Time) time.Time { return closed.Add(-time.Second) }
	for _, tc := range []struct {
		name     string
		close    func(*closureFixture, *testing.T) time.Time
		authTime func(time.Time) time.Time
		want     error
		pending  bool
		restored bool
		state    string
	}{
		{name: "open account", close: func(*closureFixture, *testing.T) time.Time { return time.Now() }, authTime: earlier,
			state: `deleted_at IS NULL`},
		{name: "deactivated, new sign-in", close: deactivate, authTime: later, restored: true,
			state: `deleted_at IS NULL AND erase_after IS NULL AND NOT keep_name`},
		{name: "deactivated, sign-in from before the closure", close: deactivate, authTime: earlier, want: auth.ErrAccountDeleted,
			state: `deleted_at IS NOT NULL`},
		{name: "waiting for erasure, new sign-in", close: requestDeletion, authTime: later, pending: true,
			state: `deleted_at IS NOT NULL AND erase_after > NOW()`},
		{name: "waiting for erasure, sign-in from before the closure", close: requestDeletion, authTime: earlier, want: auth.ErrAccountDeleted,
			state: `deleted_at IS NOT NULL AND erase_after > NOW()`},
		{name: "erasure date passed", close: deletionDue, authTime: later, want: auth.ErrAccountDeleted,
			state: `deleted_at IS NOT NULL AND erase_after IS NOT NULL`},
		{name: "erased", close: erased, authTime: later, want: auth.ErrAccountDeleted,
			state: `erased_at IS NOT NULL AND deleted_at IS NOT NULL`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			closed := tc.close(f, t)
			session, userID, restored, err := f.signIn(t, tc.authTime(closed), false)

			var pending *auth.PendingDeletionError
			switch {
			case tc.pending:
				if !errors.As(err, &pending) || !f.holds(t, `erase_after = '`+pending.EraseAfter.Format(time.RFC3339Nano)+`'::timestamptz`, f.student) {
					t.Fatalf("StartSession = %v, want the erasure date", err)
				}
			case !errors.Is(err, tc.want):
				t.Fatalf("StartSession = %v, want %v", err, tc.want)
			}
			if !f.holds(t, tc.state, f.student) {
				t.Errorf("state after sign-in does not match %q", tc.state)
			}
			if restored != tc.restored {
				t.Errorf("restored = %t, want %t", restored, tc.restored)
			}
			granted := err == nil
			if got := f.sessions(t); got != map[bool]int{true: 1, false: 0}[granted] {
				t.Errorf("sessions = %d after sign-in (granted %t)", got, granted)
			}
			if granted {
				if userID != f.student {
					t.Errorf("session user = %s, want %s", userID, f.student)
				}
				if _, err := f.repo.GetByIDAndUserID(context.Background(), session.ID, f.student); err != nil {
					t.Errorf("the new session is missing: %v", err)
				}
			}
		})
	}
}

func deactivate(f *closureFixture, t *testing.T) time.Time {
	return f.closedAt(t, auth.ClosureDeactivation)
}

func requestDeletion(f *closureFixture, t *testing.T) time.Time {
	return f.closedAt(t, auth.ClosureDeletion)
}

func deletionDue(f *closureFixture, t *testing.T) time.Time {
	closed := f.closedAt(t, auth.ClosureDeletion)
	f.Exec(`UPDATE users SET erase_after = NOW() WHERE id = $1::uuid`, f.student)
	return closed
}

func erased(f *closureFixture, t *testing.T) time.Time {
	closed := f.closedAt(t, auth.ClosureDeletion)
	f.Exec(`UPDATE users SET erased_at = NOW() WHERE id = $1::uuid`, f.student)
	return closed
}

func TestStartSession_UnknownIdentity(t *testing.T) {
	f := newClosureFixture(t)
	_, _, err := f.repo.StartSession(context.Background(), auth.SignIn{
		FirebaseUID: "nobody", AuthTime: time.Now(),
		Session: auth.Session{ID: uuid.NewString(), LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)},
	})
	if !errors.Is(err, auth.ErrAccountNotRegistered) {
		t.Fatalf("StartSession = %v, want %v", err, auth.ErrAccountNotRegistered)
	}
}

// CQ9: a return on day 29 brings back everything closing kept, and none of
// the archives, sessions, or device tokens. Closing changes none of this data
// (TestCloseAccount_EndsAccessAndErasesNothing), so the state while closed is
// the state to restore.
func TestCancelDeletion_OnDay29RestoresTheAccount(t *testing.T) {
	ctx := context.Background()
	f := newClosureFixture(t)
	f.Exec(`UPDATE profiles SET full_name = 'Maryam Ali', phone = '+201000000000', timezone = 'Africa/Cairo' WHERE user_id = $1::uuid`, f.student)
	f.Exec(`INSERT INTO messages (circle_id, sender_id, message_type, content, idempotency_key) VALUES ($1::uuid, $2::uuid, 'text', 'Salam', 'return-message')`, f.circle, f.student)
	session := f.Session(f.circle, time.Now().Add(-48*time.Hour))
	f.Exec(`INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason) VALUES ($1::uuid, $2::uuid, $3::uuid, 'Ill')`, f.circle, f.student, session)
	left, archived := f.Circle("Left while closed", f.teacher), f.Circle("Archived while closed", f.teacher)
	f.Join(left, f.student, "student")
	f.Join(archived, f.student, "student")
	f.device(t)
	if err := f.repo.UpsertDeviceToken(ctx, auth.DeviceToken{UserID: f.student, SessionID: testsupport.DeviceSession(t, f.Pool, f.student), Token: "return-token", Platform: "android"}); err != nil {
		t.Fatal(err)
	}

	f.closedAt(t, auth.ClosureDeletion)
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '29 days', erase_after = NOW() + INTERVAL '1 day', keep_name = true WHERE id = $1::uuid`, f.student)
	f.Leave(left, f.student)
	f.Exec(`UPDATE circles SET is_archived = true WHERE id = $1::uuid`, archived)
	whileClosed := f.snapshot(t, f.student)
	_, userID, restored, err := f.signIn(t, time.Now(), true)
	if err != nil || !restored || userID != f.student {
		t.Fatalf("StartSession = %s, %t, %v; want a restore", userID, restored, err)
	}

	if !f.holds(t, `deleted_at IS NULL AND erase_after IS NULL AND erased_at IS NULL AND NOT keep_name`, f.student) {
		t.Error("the account is not open again, or still remembers the name answer")
	}
	if after := f.snapshot(t, f.student); after != whileClosed {
		t.Errorf("restoring changed the person's data\nbefore: %s\nafter: %s", whileClosed, after)
	}
	if f.holds(t, `EXISTS (SELECT 1 FROM circle_members WHERE circle_id = '`+left+`' AND user_id = users.id)`, f.student) {
		t.Error("the membership left while closed came back")
	}
	if !f.holds(t, `(SELECT is_archived FROM circles WHERE id = '`+archived+`')`, f.student) {
		t.Error("the archived circle became active")
	}
	if f.sessions(t) != 1 || f.holds(t, `EXISTS (SELECT 1 FROM device_tokens WHERE user_id = users.id)`, f.student) {
		t.Error("an old session or device token came back")
	}
	if _, err := f.repo.GetUserProfileByUserID(ctx, f.student); err != nil {
		t.Errorf("profile after restore: %v", err)
	}
}

// CQ10 and the cases where nothing waits for erasure.
func TestCancelDeletion_Refusals(t *testing.T) {
	for _, tc := range []struct {
		name     string
		close    func(*closureFixture, *testing.T) time.Time
		authTime time.Duration
		want     error
	}{
		{"open account", func(*closureFixture, *testing.T) time.Time { return time.Now() }, -time.Second, auth.ErrNotPendingDeletion},
		{"deactivated", deactivate, time.Second, auth.ErrNotPendingDeletion},
		{"sign-in from before the closure", requestDeletion, -time.Second, auth.ErrAccountDeleted},
		{"at the erasure date", deletionDue, time.Second, auth.ErrAccountDeleted},
		{"after the erasure date", func(f *closureFixture, t *testing.T) time.Time {
			closed := f.closedAt(t, auth.ClosureDeletion)
			f.Exec(`UPDATE users SET erase_after = NOW() - INTERVAL '1 hour' WHERE id = $1::uuid`, f.student)
			return closed
		}, time.Second, auth.ErrAccountDeleted},
		{"erased", erased, time.Second, auth.ErrAccountDeleted},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			closed := tc.close(f, t)
			f.Exec(`CREATE TABLE before_return AS SELECT * FROM users WHERE id = '` + f.student + `'`)
			if _, _, _, err := f.signIn(t, closed.Add(tc.authTime), true); !errors.Is(err, tc.want) || errors.Is(err, auth.ErrAccountNotRegistered) {
				t.Fatalf("StartSession = %v, want %v", err, tc.want)
			}
			if !f.holds(t, `(SELECT to_jsonb(b) FROM before_return b) = to_jsonb(users)`, f.student) || f.sessions(t) != 0 {
				t.Error("a refused return changed the account or started a session")
			}
		})
	}
}

// Registration never opens a closed account. A new sign-in to an account
// waiting for erasure learns the date, as it does at sign-in.
func TestClosedAccountAnswer(t *testing.T) {
	for _, tc := range []struct {
		name     string
		close    func(*closureFixture, *testing.T) time.Time
		authTime time.Duration
		pending  bool
	}{
		{"deactivated", deactivate, time.Second, false},
		{"waiting for erasure, new sign-in", requestDeletion, time.Second, true},
		{"waiting for erasure, sign-in from before the closure", requestDeletion, -time.Second, false},
		{"erasure date passed", deletionDue, time.Second, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			closed := tc.close(f, t)
			err := f.repo.ClosedAccountAnswer(context.Background(), f.uid(t), closed.Add(tc.authTime))
			var pending *auth.PendingDeletionError
			if errors.As(err, &pending) != tc.pending || (!tc.pending && !errors.Is(err, auth.ErrAccountDeleted)) {
				t.Fatalf("ClosedAccountAnswer = %v, want pending %t", err, tc.pending)
			}
			if _, _, err := f.repo.UpsertUserByFirebaseUID(context.Background(), f.uid(t), "new@example.com"); !errors.Is(err, auth.ErrAccountDeleted) {
				t.Errorf("registration = %v, want %v", err, auth.ErrAccountDeleted)
			}
			if f.holds(t, `deleted_at IS NULL`, f.student) {
				t.Error("registration opened the account")
			}
		})
	}
}
