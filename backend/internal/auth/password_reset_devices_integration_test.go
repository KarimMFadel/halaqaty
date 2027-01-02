//go:build integration

package auth_test

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// deviceAt signs the student in on one more device at a past time.
func (f *closureFixture) deviceAt(t *testing.T, signedIn time.Time) string {
	t.Helper()
	session := f.device(t)
	f.Exec(`UPDATE user_sessions SET created_at = $2 WHERE session_id = $1::uuid`, session, signedIn)
	return session
}

func (f *closureFixture) pushTokenAt(userID, token string, registered time.Time) {
	f.Exec(`INSERT INTO device_tokens (user_id, token, platform, created_at) VALUES ($1::uuid, $2, 'android', $3)`, userID, token, registered)
}

func (f *closureFixture) pushTokens(t *testing.T, userID string) []string {
	t.Helper()
	rows, err := f.Pool.Query(context.Background(), `SELECT token FROM device_tokens WHERE user_id = $1::uuid ORDER BY token`, userID)
	if err != nil {
		t.Fatal(err)
	}
	tokens, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatal(err)
	}
	return tokens
}

func (f *closureFixture) signedIn(t *testing.T, sessionID string) bool {
	t.Helper()
	session, err := f.repo.GetByID(context.Background(), sessionID)
	if err != nil {
		t.Fatalf("read session: %v", err)
	}
	return !session.IsRevoked()
}

// signInValidAfter signs the student in with a fresh credential, as Firebase
// reports the given revocation time.
func (f *closureFixture) signInValidAfter(t *testing.T, validAfter time.Time, cancelDeletion bool) string {
	t.Helper()
	return f.signInAt(t, time.Now().Add(time.Second), validAfter, cancelDeletion)
}

func (f *closureFixture) signInAt(t *testing.T, authTime, validAfter time.Time, cancelDeletion bool) string {
	t.Helper()
	session := auth.Session{ID: uuid.NewString(), LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)}
	if _, _, err := f.repo.StartSession(context.Background(), auth.SignIn{
		FirebaseUID: f.uid(t), AuthTime: authTime, TokensValidAfter: validAfter,
		Session: session, CancelDeletion: cancelDeletion,
	}); err != nil {
		t.Fatalf("StartSession: %v", err)
	}
	return session.ID
}

func (f *closureFixture) register(t *testing.T, sessionID, token string) error {
	t.Helper()
	return f.repo.UpsertDeviceToken(context.Background(), auth.DeviceToken{UserID: f.student, SessionID: sessionID, Token: token, Platform: "android"})
}

func TestStartSession_AfterPasswordReset_SignsOutTheOlderDevices(t *testing.T) {
	f := newClosureFixture(t)
	reset := time.Now().Add(-30 * time.Minute)
	oldPhone, oldTablet := f.deviceAt(t, reset.Add(-time.Hour)), f.deviceAt(t, reset.Add(-time.Second))
	f.pushTokenAt(f.student, "old-phone", reset.Add(-time.Hour))
	f.pushTokenAt(f.student, "old-tablet-in-its-last-hour", reset.Add(time.Minute))
	teacherPhone := testsupport.DeviceSession(t, f.Pool, f.teacher)
	f.Exec(`UPDATE user_sessions SET created_at = $2 WHERE session_id = $1::uuid`, teacherPhone, reset.Add(-time.Hour))
	f.pushTokenAt(f.teacher, "teacher-phone", reset.Add(-time.Hour))

	first := f.signInValidAfter(t, reset, false)

	if f.signedIn(t, oldPhone) || f.signedIn(t, oldTablet) {
		t.Error("a device from before the reset is still signed in")
	}
	if tokens := f.pushTokens(t, f.student); len(tokens) != 0 {
		t.Errorf("push tokens after the reset = %v, want none", tokens)
	}
	if !f.signedIn(t, first) {
		t.Error("the new sign-in was signed out")
	}
	if !f.signedIn(t, teacherPhone) || len(f.pushTokens(t, f.teacher)) != 1 {
		t.Error("another person was signed out")
	}
	if err := f.register(t, oldTablet, "old-tablet"); !errors.Is(err, auth.ErrSessionNotActive) {
		t.Errorf("push registration of a signed-out device = %v, want %v", err, auth.ErrSessionNotActive)
	}

	if err := f.register(t, first, "new-phone"); err != nil {
		t.Fatalf("push registration of the new device: %v", err)
	}
	second := f.signInValidAfter(t, reset, false)
	if !f.signedIn(t, first) || !f.signedIn(t, second) || !slices.Equal(f.pushTokens(t, f.student), []string{"new-phone"}) {
		t.Error("a second device after the reset signed the first one out")
	}
}

// Firebase's clock is ahead of the database clock here, so by the database clock
// the new sign-ins happen before the reset.
func TestStartSession_DatabaseClockBehindFirebase_KeepsTheNewDevice(t *testing.T) {
	f := newClosureFixture(t)
	reset := time.Now().Add(time.Hour).Truncate(time.Second)
	first := f.signInAt(t, reset, reset, false)
	if err := f.register(t, first, "first"); err != nil {
		t.Fatalf("push registration: %v", err)
	}

	second := f.signInAt(t, reset.Add(time.Minute), reset, false)

	if !f.signedIn(t, first) || !f.signedIn(t, second) {
		t.Error("the second device signed out the first one")
	}
	if got := f.pushTokens(t, f.student); !slices.Equal(got, []string{"first"}) {
		t.Errorf("push tokens = %v, want the first device's", got)
	}
}

// Firebase checked the old-password sign-in just before the reset, and it was
// stored just after.
func TestStartSession_OldPasswordSignInInFlightAtTheReset(t *testing.T) {
	for _, tc := range []struct {
		name      string
		loggedOut bool
	}{{"still signed in", false}, {"logged out before the next sign-in", true}} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			reset := time.Now().Add(-10 * time.Second)
			inFlight := f.signInAt(t, reset.Add(-2*time.Second), reset.Add(-24*time.Hour), false)
			if err := f.register(t, inFlight, "in-flight"); err != nil {
				t.Fatalf("push registration: %v", err)
			}
			if tc.loggedOut {
				if err := f.repo.Revoke(context.Background(), inFlight, time.Now()); err != nil {
					t.Fatal(err)
				}
			}

			f.signInAt(t, time.Now(), reset, false)

			if f.signedIn(t, inFlight) {
				t.Error("the old-password session survived the reset")
			}
			if got := f.pushTokens(t, f.student); len(got) != 0 {
				t.Errorf("push tokens = %v, want none", got)
			}
		})
	}
}

func TestStartSession_MissingAuthTimeCountsFromNow(t *testing.T) {
	f := newClosureFixture(t)
	session := f.signInAt(t, time.Time{}, time.Now().Add(-time.Hour), false)

	f.signInValidAfter(t, time.Now().Add(-time.Minute), false)
	if !f.signedIn(t, session) {
		t.Error("a reset from before the sign-in ended it")
	}
	f.signInValidAfter(t, time.Now().Add(time.Minute), false)
	if f.signedIn(t, session) {
		t.Error("a reset after the sign-in did not end it")
	}
}

func TestStartSession_WhatEndsPushTokens(t *testing.T) {
	reset := time.Now().Add(-30 * time.Minute)
	before, after := reset.Add(-time.Minute), reset.Add(time.Minute)
	for _, tc := range []struct {
		name      string
		device    time.Time
		loggedOut bool
		wantIn    bool
		want      []string
	}{
		{name: "no reset since the devices signed in", device: after, wantIn: true, want: []string{"after"}},
		{name: "a device from before the reset takes every token with it", device: before},
		{name: "a device that had logged out before leaves newer tokens", device: before, loggedOut: true, want: []string{"after"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			device := f.deviceAt(t, tc.device)
			if tc.loggedOut {
				if err := f.repo.Revoke(context.Background(), device, before); err != nil {
					t.Fatal(err)
				}
			}
			f.pushTokenAt(f.student, "before", before)
			f.pushTokenAt(f.student, "after", after)

			f.signInValidAfter(t, reset, false)

			if got := f.signedIn(t, device); got != tc.wantIn {
				t.Errorf("older device signed in = %t, want %t", got, tc.wantIn)
			}
			if got := f.pushTokens(t, f.student); !slices.Equal(got, tc.want) {
				t.Errorf("push tokens = %v, want %v", got, tc.want)
			}
		})
	}
}

// Closing already ends every device, so a restore after a reset leaves only the
// restoring device, and a second device does not end it.
func TestStartSession_RestoreAfterPasswordReset(t *testing.T) {
	for _, tc := range []struct {
		name string
		kind auth.ClosureKind
	}{{"deactivated", auth.ClosureDeactivation}, {"waiting for erasure", auth.ClosureDeletion}} {
		t.Run(tc.name, func(t *testing.T) {
			f := newClosureFixture(t)
			f.deviceAt(t, time.Now().Add(-time.Hour))
			reset := f.closedAt(t, tc.kind)

			restoring := f.signInValidAfter(t, reset, tc.kind == auth.ClosureDeletion)
			if err := f.register(t, restoring, "restoring"); err != nil {
				t.Fatalf("push registration after the restore: %v", err)
			}
			second := f.signInValidAfter(t, reset, false)

			if !f.signedIn(t, restoring) || !f.signedIn(t, second) || f.sessions(t) != 2 {
				t.Error("the restore did not leave exactly the two new devices signed in")
			}
			if !slices.Equal(f.pushTokens(t, f.student), []string{"restoring"}) {
				t.Error("the restoring device lost its notifications")
			}
		})
	}
}

func TestStartSession_RefusedSignInSignsNobodyOut(t *testing.T) {
	f := newClosureFixture(t)
	device := f.deviceAt(t, time.Now().Add(-time.Hour))
	f.pushTokenAt(f.student, "phone", time.Now().Add(-time.Hour))
	_, _, err := f.repo.StartSession(context.Background(), auth.SignIn{
		FirebaseUID: f.uid(t), AuthTime: time.Now(), TokensValidAfter: time.Now(), CancelDeletion: true,
		Session: auth.Session{ID: uuid.NewString(), LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)},
	})
	if !errors.Is(err, auth.ErrNotPendingDeletion) {
		t.Fatalf("StartSession = %v, want %v", err, auth.ErrNotPendingDeletion)
	}
	if !f.signedIn(t, device) || len(f.pushTokens(t, f.student)) != 1 {
		t.Error("a refused sign-in signed the older device out")
	}
}

// The registration starts while the sign-in holds the account and has not yet
// revoked the old session, so its first view of that session is still active.
func TestUpsertDeviceToken_RacingTheSignInAfterAReset(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	f := newClosureFixture(t)
	reset := time.Now().Add(-30 * time.Minute)
	old := f.deviceAt(t, reset.Add(-time.Hour))

	gate, err := f.Pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.Background()) }()
	var gatePID int
	if err := gate.QueryRow(ctx, `SELECT pg_backend_pid() FROM user_sessions WHERE session_id = $1::uuid FOR UPDATE`, old).Scan(&gatePID); err != nil {
		t.Fatal(err)
	}
	uid := f.uid(t)
	signedIn := make(chan error, 1)
	go func() {
		_, _, err := f.repo.StartSession(ctx, auth.SignIn{
			FirebaseUID: uid, AuthTime: time.Now(), TokensValidAfter: reset,
			Session: auth.Session{ID: uuid.NewString(), LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)},
		})
		signedIn <- err
	}()
	signInPID := f.waiterOn(t, gatePID)
	registered := make(chan error, 1)
	go func() { registered <- f.register(t, old, "late") }()
	f.waiterOn(t, signInPID)

	if err := gate.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-signedIn; err != nil {
		t.Fatalf("StartSession: %v", err)
	}
	if err := <-registered; !errors.Is(err, auth.ErrSessionNotActive) {
		t.Errorf("late registration = %v, want %v", err, auth.ErrSessionNotActive)
	}
	if tokens := f.pushTokens(t, f.student); len(tokens) != 0 {
		t.Errorf("push tokens = %v, want none", tokens)
	}
}

// waiterOn waits until a backend is blocked by the given one and returns it.
func (f *closureFixture) waiterOn(t *testing.T, blocker int) int {
	t.Helper()
	for deadline := time.Now().Add(10 * time.Second); time.Now().Before(deadline); time.Sleep(10 * time.Millisecond) {
		var waiter int
		err := f.Pool.QueryRow(context.Background(), `SELECT pid FROM pg_stat_activity WHERE $1 = ANY(pg_blocking_pids(pid)) LIMIT 1`, blocker).Scan(&waiter)
		if err == nil {
			return waiter
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			t.Fatal(err)
		}
	}
	t.Fatalf("nothing waits for backend %d", blocker)
	return 0
}

// A sign-in that is being stored while the person signs out of every device
// must not survive it.
func TestEndAllDevices_WaitsForASignInAndEndsIt(t *testing.T) {
	ctx := context.Background()
	f := newClosureFixture(t)
	reset := time.Now().Add(-30 * time.Minute)
	old := f.deviceAt(t, reset.Add(-time.Hour))
	gate, err := f.Pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(context.Background()) }()
	var gatePID int
	if err := gate.QueryRow(ctx, `SELECT pg_backend_pid() FROM user_sessions WHERE session_id = $1::uuid FOR UPDATE`, old).Scan(&gatePID); err != nil {
		t.Fatal(err)
	}
	uid, signedIn, ended := f.uid(t), make(chan error, 1), make(chan error, 1)
	go func() {
		_, _, err := f.repo.StartSession(ctx, auth.SignIn{
			FirebaseUID: uid, AuthTime: time.Now(), TokensValidAfter: reset,
			Session: auth.Session{ID: uuid.NewString(), LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)},
		})
		signedIn <- err
	}()
	signInPID := f.waiterOn(t, gatePID)
	go func() { ended <- f.repo.EndAllDevices(ctx, f.student) }()
	f.waiterOn(t, signInPID)
	if err := gate.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	if err := errors.Join(<-signedIn, <-ended); err != nil {
		t.Fatal(err)
	}
	if f.holds(t, `EXISTS (SELECT 1 FROM user_sessions WHERE user_id = users.id AND revoked_at IS NULL)`, f.student) {
		t.Error("the sign-in that was being stored is still open")
	}
}
