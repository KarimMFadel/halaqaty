//go:build integration

package sessions

import (
	"context"
	"errors"
	"slices"
	"sync"
	"testing"
	"time"
)

type presenceFixture struct {
	repo                                   *Repository
	teacher, supervisor, student, student2 string
	session                                Session
}

// newPresenceFixture starts a session with a teacher, a supervisor and two
// students joined long enough ago to be past the connection grace.
func newPresenceFixture(t *testing.T) presenceFixture {
	t.Helper()
	repo := newSessionRepository(t)
	f := presenceFixture{
		repo:    repo,
		teacher: seedRepoUser(t, repo, "teacher"), supervisor: seedRepoUser(t, repo, "supervisor"),
		student: seedRepoUser(t, repo, "student"), student2: seedRepoUser(t, repo, "student2"),
	}
	circle := seedRepoCircle(t, repo, f.teacher)
	for userID, role := range map[string]string{f.supervisor: "supervisor", f.student: "student", f.student2: "student"} {
		f.exec(t, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, $3)`, circle, userID, role)
	}
	f.exec(t, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, 'teacher') ON CONFLICT DO NOTHING`, circle, f.teacher)
	f.session = startRepoSession(t, repo, circle, f.teacher)
	for _, userID := range []string{f.teacher, f.supervisor, f.student, f.student2} {
		f.join(t, userID)
	}
	f.age(t, 10*time.Minute)
	return f
}

func (f presenceFixture) exec(t *testing.T, sql string, args ...any) {
	t.Helper()
	if _, err := f.repo.pool.Exec(context.Background(), sql, args...); err != nil {
		t.Fatalf("exec: %v", err)
	}
}

func (f presenceFixture) join(t *testing.T, userID string) {
	t.Helper()
	if _, _, err := f.repo.JoinSessionWithConnection(context.Background(), f.session.ID, userID, MediaGrants{},
		func(context.Context, MediaRoomRef, MediaGrants) (MediaConnection, error) {
			return MediaConnection{}, nil
		}); err != nil {
		t.Fatalf("join: %v", err)
	}
}

// age moves everything recorded so far into the past.
func (f presenceFixture) age(t *testing.T, by time.Duration) {
	t.Helper()
	f.exec(t, `UPDATE sessions SET actual_start = actual_start - make_interval(secs => $2) WHERE id = $1::uuid`, f.session.ID, by.Seconds())
	f.exec(t, `UPDATE session_participant_presence
		SET first_joined_at = first_joined_at - make_interval(secs => $2),
		    last_joined_at = last_joined_at - make_interval(secs => $2),
		    last_left_at = last_left_at - make_interval(secs => $2)
		WHERE session_id = $1::uuid`, f.session.ID, by.Seconds())
}

// reconcile applies a provider answer observed now.
func (f presenceFixture) reconcile(t *testing.T, connected ...string) {
	t.Helper()
	f.reconcileAt(t, f.now(t), connected...)
}

func (f presenceFixture) reconcileAt(t *testing.T, at time.Time, connected ...string) {
	t.Helper()
	if _, err := f.repo.ReconcilePresence(context.Background(), f.session.ID, connected, at); err != nil {
		t.Fatalf("reconcile: %v", err)
	}
}

func (f presenceFixture) now(t *testing.T) time.Time {
	t.Helper()
	now, err := f.repo.DatabaseTime(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	return now
}

func (f presenceFixture) assertPresent(t *testing.T, want ...string) {
	t.Helper()
	rows, err := f.repo.ListSessionParticipants(context.Background(), f.session.ID)
	if err != nil {
		t.Fatal(err)
	}
	got := map[string]bool{}
	for _, row := range rows {
		if row.IsCurrentlyPresent {
			got[row.UserID] = true
		}
	}
	if len(got) != len(want) {
		t.Fatalf("present = %v, want %v", got, want)
	}
	for _, userID := range want {
		if !got[userID] {
			t.Fatalf("present = %v, want %v", got, want)
		}
	}
	sess, err := f.repo.GetSession(context.Background(), f.session.ID)
	if err != nil || sess.ParticipantCount != len(want) {
		t.Fatalf("participant_count = %d (%v), want %d", sess.ParticipantCount, err, len(want))
	}
}

func TestReconcilePresence_FollowsTheProvider(t *testing.T) {
	f := newPresenceFixture(t)
	f.reconcile(t, f.teacher, f.student)
	f.assertPresent(t, f.teacher, f.student)
	// A repeated answer changes nothing.
	f.reconcile(t, f.teacher, f.student)
	f.assertPresent(t, f.teacher, f.student)
	// Someone who reconnected without a webhook is restored.
	f.reconcile(t, f.teacher, f.student, f.supervisor, "not-a-user")
	f.assertPresent(t, f.teacher, f.student, f.supervisor)
	// Restoring gives no new grace: they can be recorded as left right away.
	f.reconcile(t, f.teacher)
	f.assertPresent(t, f.teacher)
}

func TestReconcilePresence_NewerFactsWinOverAnOldAnswer(t *testing.T) {
	f := newPresenceFixture(t)
	ctx := context.Background()
	observedAt := f.now(t)
	// The student rejoins and the supervisor leaves after the provider answered.
	f.join(t, f.student)
	if _, err := f.repo.DepartSession(ctx, f.session.ID, f.supervisor, false); err != nil {
		t.Fatal(err)
	}
	f.reconcileAt(t, observedAt, f.teacher, f.supervisor, f.student2)
	f.assertPresent(t, f.teacher, f.student, f.student2)

	// A student who left and quickly rejoined survives the late "left".
	if _, err := f.repo.DepartSession(ctx, f.session.ID, f.student2, false); err != nil {
		t.Fatal(err)
	}
	f.join(t, f.student2)
	f.reconcile(t, f.teacher)
	f.assertPresent(t, f.teacher, f.student, f.student2)
}

func TestReconcilePresence_NeverRestoresRemovedOrExceedsCapacity(t *testing.T) {
	f := newPresenceFixture(t)
	if _, err := f.repo.RemoveParticipant(context.Background(), f.session.ID, f.student); err != nil {
		t.Fatal(err)
	}
	f.reconcile(t, f.teacher, f.student)
	f.assertPresent(t, f.teacher)

	f.exec(t, `WITH fillers AS (
			INSERT INTO users (firebase_uid, email)
			SELECT 'filler-' || n, 'filler-' || n || '@example.com' FROM generate_series(1, 49) n RETURNING id
		)
		INSERT INTO session_participant_presence (session_id, user_id, first_joined_at, last_joined_at, is_currently_present)
		SELECT $1::uuid, id, NOW(), NOW(), TRUE FROM fillers`, f.session.ID)
	f.reconcile(t, f.teacher, f.supervisor)
	sess, err := f.repo.GetSession(context.Background(), f.session.ID)
	if err != nil {
		t.Fatal(err)
	}
	if sess.ParticipantCount > maxParticipants {
		t.Fatalf("participant_count = %d, above capacity", sess.ParticipantCount)
	}
}

func TestReconcilePresence_NeverRestoresSomeoneWhoLeftTheCircle(t *testing.T) {
	f := newPresenceFixture(t)
	f.reconcile(t, f.teacher)
	f.exec(t, `DELETE FROM circle_members WHERE user_id = $1::uuid`, f.student)
	f.reconcile(t, f.teacher, f.student, f.student2)
	f.assertPresent(t, f.teacher, f.student2)
}

func TestBarredParticipants_ClosedAccountsRemovedPeopleAndFormerMembers(t *testing.T) {
	f := newPresenceFixture(t)
	if _, err := f.repo.RemoveParticipant(context.Background(), f.session.ID, f.student); err != nil {
		t.Fatal(err)
	}
	f.exec(t, `UPDATE users SET deleted_at = NOW(), email = NULL WHERE id = $1::uuid`, f.student2)
	formerMember, returned := seedRepoUser(t, f.repo, "former"), seedRepoUser(t, f.repo, "returned")
	for _, userID := range []string{formerMember, returned} {
		f.exec(t, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, 'student')`, f.session.CircleID, userID)
		f.join(t, userID)
		f.exec(t, `DELETE FROM circle_members WHERE user_id = $1::uuid`, userID)
	}
	f.exec(t, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, 'student')`, f.session.CircleID, returned)
	connected := []string{f.teacher, f.supervisor, f.student, f.student2, formerMember, returned, "not-a-user"}
	barred, err := f.repo.BarredParticipants(context.Background(), f.session.ID, connected)
	if err != nil {
		t.Fatal(err)
	}
	slices.Sort(barred)
	want := []string{f.student, f.student2, formerMember}
	slices.Sort(want)
	if !slices.Equal(barred, want) {
		t.Fatalf("barred = %v, want the removed student, the closed account, and the former member %v", barred, want)
	}
	if barred, err = f.repo.BarredParticipants(context.Background(), f.session.ID, []string{f.teacher}); err != nil || len(barred) != 0 {
		t.Fatalf("barred = %v (%v), want only people who are connected", barred, err)
	}
}

func TestFindRoomPresence(t *testing.T) {
	f := newPresenceFixture(t)
	ctx := context.Background()
	id, present, err := f.repo.FindRoomPresence(ctx, f.session.MediaRoomRef, f.student)
	if err != nil || id != f.session.ID || !present {
		t.Fatalf("got %q %v %v", id, present, err)
	}
	if _, present, err := f.repo.FindRoomPresence(ctx, f.session.MediaRoomRef, "not-a-uuid"); err != nil || present {
		t.Fatalf("unknown identity: present=%v err=%v", present, err)
	}
	if _, err := f.repo.EndSession(ctx, f.session.ID, EndReasonManual); err != nil {
		t.Fatal(err)
	}
	if _, _, err := f.repo.FindRoomPresence(ctx, f.session.MediaRoomRef, f.student); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("ended room: %v, want ErrSessionNotFound", err)
	}
}

func TestEndExpiredSession_Limits(t *testing.T) {
	cases := []struct {
		name    string
		prepare func(*testing.T, presenceFixture)
		skip    bool
		want    EndReason
	}{
		{"people are inside", func(*testing.T, presenceFixture) {}, false, ""},
		{"just became empty", func(t *testing.T, f presenceFixture) { f.reconcile(t) }, false, ""},
		{"empty just under the limit", func(t *testing.T, f presenceFixture) {
			f.reconcile(t)
			f.age(t, IdleTimeout-10*time.Second)
		}, false, ""},
		{"empty for the limit", func(t *testing.T, f presenceFixture) {
			f.reconcile(t)
			f.age(t, IdleTimeout)
		}, false, EndReasonIdleTimeout},
		{"empty without a provider answer", func(t *testing.T, f presenceFixture) {
			f.reconcile(t)
			f.age(t, IdleTimeout)
		}, true, ""},
		{"full but four hours old", func(t *testing.T, f presenceFixture) { f.age(t, MaxDuration) }, true, EndReasonDurationLimit},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			f := newPresenceFixture(t)
			tc.prepare(t, f)
			ended, expired, err := f.repo.EndExpiredSession(context.Background(), f.session.ID, !tc.skip)
			if err != nil {
				t.Fatal(err)
			}
			if expired != (tc.want != "") || ended.EndReason != tc.want {
				t.Fatalf("expired = %v (%q), want %q", expired, ended.EndReason, tc.want)
			}
			if expired {
				if _, again, err := f.repo.EndExpiredSession(context.Background(), f.session.ID, true); err != nil || again {
					t.Fatalf("second ending = %v, %v", again, err)
				}
				if _, err := f.repo.JoinSession(context.Background(), f.session.ID, f.student); !errors.Is(err, ErrSessionAlreadyEnded) {
					t.Fatalf("rejoin after ending = %v", err)
				}
			}
		})
	}
}

func TestEndExpiredSession_NobodyEverConnected(t *testing.T) {
	repo := newSessionRepository(t)
	teacher := seedRepoUser(t, repo, "teacher")
	f := presenceFixture{repo: repo, session: startRepoSession(t, repo, seedRepoCircle(t, repo, teacher), teacher)}
	if _, expired, err := repo.EndExpiredSession(context.Background(), f.session.ID, true); err != nil || expired {
		t.Fatalf("new session expired = %v, %v", expired, err)
	}
	f.age(t, IdleTimeout)
	if ended, _, err := repo.EndExpiredSession(context.Background(), f.session.ID, true); err != nil || ended.EndReason != EndReasonIdleTimeout {
		t.Fatalf("ended = %q, %v", ended.EndReason, err)
	}
}

// A join and an idle ending at the same moment must leave either an ended
// session nobody is in, or an active session with the person in it.
func TestEndExpiredSession_RacesWithJoin(t *testing.T) {
	f := newPresenceFixture(t)
	ctx := context.Background()
	f.reconcile(t)
	f.age(t, IdleTimeout)
	var wg sync.WaitGroup
	var joinErr, endErr error
	var expired bool
	wg.Add(2)
	go func() {
		defer wg.Done()
		_, _, joinErr = f.repo.JoinSessionWithConnection(ctx, f.session.ID, f.student, MediaGrants{},
			func(context.Context, MediaRoomRef, MediaGrants) (MediaConnection, error) {
				return MediaConnection{}, nil
			})
	}()
	go func() {
		defer wg.Done()
		_, expired, endErr = f.repo.EndExpiredSession(ctx, f.session.ID, true)
	}()
	wg.Wait()
	if endErr != nil {
		t.Fatal(endErr)
	}
	if expired != errors.Is(joinErr, ErrSessionAlreadyEnded) {
		t.Fatalf("expired = %v but join = %v", expired, joinErr)
	}
	if expired {
		f.assertPresent(t)
	} else {
		f.assertPresent(t, f.student)
	}
}

func TestDepartSession_LastManagerIsAsked(t *testing.T) {
	f := newPresenceFixture(t)
	ctx := context.Background()
	depart := func(userID string, ask bool, want Departure) {
		t.Helper()
		got, err := f.repo.DepartSession(ctx, f.session.ID, userID, ask)
		if err != nil || got != want {
			t.Fatalf("depart = %+v (%v), want %+v", got, err, want)
		}
	}
	depart(f.supervisor, true, Departure{Left: true})
	depart(f.student2, true, Departure{Left: true})
	depart(f.teacher, true, Departure{Left: false, OthersPresent: 1})
	f.assertPresent(t, f.teacher, f.student)
	// Leaving only, or repeating it, is never refused.
	depart(f.teacher, false, Departure{Left: true})
	depart(f.teacher, false, Departure{Left: true})
	f.assertPresent(t, f.student)

	stranger := seedRepoUser(t, f.repo, "stranger")
	if _, err := f.repo.DepartSession(ctx, f.session.ID, stranger, true); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("stranger = %v, want ErrSessionNotFound", err)
	}
	if _, err := f.repo.EndSession(ctx, f.session.ID, EndReasonManual); err != nil {
		t.Fatal(err)
	}
	depart(f.teacher, true, Departure{Left: true})
}

func TestDepartSession_TwoManagersLeavingTogether(t *testing.T) {
	f := newPresenceFixture(t)
	results := make([]Departure, 2)
	errs := make([]error, 2)
	var wg sync.WaitGroup
	for i, userID := range []string{f.teacher, f.supervisor} {
		wg.Add(1)
		go func() {
			defer wg.Done()
			results[i], errs[i] = f.repo.DepartSession(context.Background(), f.session.ID, userID, true)
		}()
	}
	wg.Wait()
	if err := errors.Join(errs...); err != nil {
		t.Fatal(err)
	}
	if results[0].Left == results[1].Left {
		t.Fatalf("results = %+v, want exactly one manager asked", results)
	}
}

// A media credential outlives the sign-out, so a phone could come back with it.
func TestBarredParticipants_WhoSignedOutOfEveryDevice(t *testing.T) {
	f := newPresenceFixture(t)
	device := func(userID string, revoked bool) {
		f.exec(t, `INSERT INTO user_sessions (user_id, last_activity_at, expires_at, revoked_at) VALUES ($1::uuid, NOW(), NOW() + INTERVAL '1 day', CASE WHEN $2 THEN NOW() END)`, userID, revoked)
	}
	device(f.student, true)
	device(f.student, true)
	device(f.student2, true)
	device(f.student2, false)
	barred, err := f.repo.BarredParticipants(context.Background(), f.session.ID, []string{f.student, f.student2})
	if err != nil || !slices.Equal(barred, []string{f.student}) {
		t.Fatalf("barred = %v (%v), want only the person with no device left", barred, err)
	}
}

func TestConnectedSessions_FindsOnlyWhereThePersonIsNow(t *testing.T) {
	f := newPresenceFixture(t)
	ctx := context.Background()
	expect := func(when string, want []string) {
		t.Helper()
		if got, err := f.repo.ConnectedSessions(ctx, f.student); err != nil || !slices.Equal(got, want) {
			t.Fatalf("%s: sessions = %v (%v), want %v", when, got, err, want)
		}
	}
	expect("connected", []string{f.session.ID})
	if _, err := f.repo.DepartSession(ctx, f.session.ID, f.student, false); err != nil {
		t.Fatal(err)
	}
	expect("left", []string{})
}
