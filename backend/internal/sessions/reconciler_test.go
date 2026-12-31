package sessions

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"
)

type recoveryStoreStub struct {
	candidates map[SessionStatus][]Session
	attempts   []string
	// notFinal names the ended sessions whose attendance is not final.
	notFinal map[string]bool
	endedErr error
}

func (s *recoveryStoreStub) ListEndedSessions(_ context.Context, since *time.Time) ([]EndedSession, error) {
	if s.endedErr != nil {
		return nil, s.endedErr
	}
	return listEndedStub(s.candidates[SessionStatusEnded], s.notFinal, since), nil
}

func (s *recoveryStoreStub) GetSession(_ context.Context, id string) (Session, error) {
	return findStub(s.candidates, id)
}

// listEndedStub selects as listEndedSessionsQuery does.
func listEndedStub(ended []Session, notFinal map[string]bool, since *time.Time) []EndedSession {
	var found []EndedSession
	for _, sess := range ended {
		recent := since == nil || (sess.ActualEnd != nil && !sess.ActualEnd.Before(*since))
		if recent || notFinal[sess.ID] {
			found = append(found, EndedSession{ID: sess.ID, EndedLately: recent, AttendancePending: notFinal[sess.ID]})
		}
	}
	return found
}

func findStub(candidates map[SessionStatus][]Session, id string) (Session, error) {
	for _, items := range candidates {
		for _, sess := range items {
			if sess.ID == id {
				return sess, nil
			}
		}
	}
	return Session{}, ErrSessionNotFound
}

func (s *recoveryStoreStub) ListRecoveryCandidates(_ context.Context, status SessionStatus, limit int) ([]Session, error) {
	items := s.candidates[status]
	if len(items) > limit {
		items = items[:limit]
	}
	return items, nil
}

func (s *recoveryStoreStub) TrySessionLock(ctx context.Context, id string, fn func(context.Context) error) (bool, error) {
	s.attempts = append(s.attempts, id)
	return true, fn(ctx)
}

type recoveryGatewayStub struct {
	ensured   []MediaRoomRef
	closed    []MediaRoomRef
	connected []string
	listErr   error
	closeErr  error
}

func (g *recoveryGatewayStub) ListParticipants(context.Context, MediaRoomRef) ([]string, error) {
	return g.connected, g.listErr
}

type recoveryAttendanceStub struct {
	finalized []string
	fail      map[string]bool
}

func (s *recoveryAttendanceStub) Finalize(_ context.Context, sessionID string) error {
	s.finalized = append(s.finalized, sessionID)
	if s.fail[sessionID] {
		return errors.New("finalize failed")
	}
	return nil
}

// pagedRecoveryStoreStub adds keyset pagination to the base store double so a
// sweep can walk past a first page whose candidates never complete.
type pagedRecoveryStoreStub struct {
	recoveryStoreStub
	all []Session
}

func (s *pagedRecoveryStoreStub) ListRecoveryCandidatesAfterID(_ context.Context, status SessionStatus, afterID string, limit int) ([]Session, error) {
	items := make([]Session, 0, limit)
	for _, sess := range s.all {
		if sess.Status != status || sess.ID <= afterID {
			continue
		}
		items = append(items, sess)
		if len(items) == limit {
			break
		}
	}
	return items, nil
}

func (s *pagedRecoveryStoreStub) GetSession(_ context.Context, id string) (Session, error) {
	return findStub(map[SessionStatus][]Session{"": s.all}, id)
}

func (g *recoveryGatewayStub) EnsureRoom(_ context.Context, ref MediaRoomRef, _ MediaMode) error {
	g.ensured = append(g.ensured, ref)
	return nil
}
func (g *recoveryGatewayStub) CloseRoom(_ context.Context, ref MediaRoomRef) error {
	g.closed = append(g.closed, ref)
	return g.closeErr
}
func (g *recoveryGatewayStub) IssueConnection(context.Context, MediaRoomRef, string, MediaGrants) (MediaConnection, error) {
	return MediaConnection{}, errors.New("unused")
}
func (g *recoveryGatewayStub) MuteParticipant(context.Context, MediaRoomRef, string) error {
	return nil
}
func (g *recoveryGatewayStub) MuteAll(context.Context, MediaRoomRef) error { return nil }
func (g *recoveryGatewayStub) RemoveParticipant(context.Context, MediaRoomRef, string) error {
	return nil
}

func TestStableMediaRoomRefIsDeterministicOpaqueAndKeyed(t *testing.T) {
	first, err := StableMediaRoomRef("123e4567-e89b-12d3-a456-426614174000", []byte("server-only-key"))
	if err != nil {
		t.Fatal(err)
	}
	second, err := StableMediaRoomRef("123e4567-e89b-12d3-a456-426614174000", []byte("server-only-key"))
	if err != nil || first != second {
		t.Fatalf("stable refs differ: %q %q (%v)", first, second, err)
	}
	if strings.Contains(string(first), "123e4567-e89b-12d3-a456-426614174000") {
		t.Fatalf("room ref must not contain session ID: %q", first)
	}
	other, err := StableMediaRoomRef("123e4567-e89b-12d3-a456-426614174001", []byte("server-only-key"))
	if err != nil || first == other {
		t.Fatalf("different sessions must have different refs: %q %q", first, other)
	}
}

func TestReconcilerSweepProcessesBoundedLifecycleCandidates(t *testing.T) {
	store := &recoveryStoreStub{candidates: map[SessionStatus][]Session{
		SessionStatusScheduled: {{ID: "scheduled-1", Status: SessionStatusScheduled}},
		SessionStatusActive:    {{ID: "active-1", Status: SessionStatusActive, MediaRoomRef: "persisted-active", MediaMode: MediaModeAudioOnly}},
		SessionStatusEnded:     {{ID: "ended-1", Status: SessionStatusEnded, MediaRoomRef: "persisted-ended"}},
	}}
	gateway := &recoveryGatewayStub{}
	reconciler, err := NewReconciler(store, gateway, []byte("server-only-key"))
	if err != nil {
		t.Fatal(err)
	}
	if err := reconciler.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if len(store.attempts) != 3 {
		t.Fatalf("locked candidates = %d, want 3", len(store.attempts))
	}
	if len(gateway.ensured) != 1 || gateway.ensured[0] != "persisted-active" {
		t.Fatalf("ensured rooms = %v", gateway.ensured)
	}
	if len(gateway.closed) != 2 || gateway.closed[1] != "persisted-ended" {
		t.Fatalf("closed rooms = %v", gateway.closed)
	}
}

func TestReconcilerSweepRetriesEndedAttendanceFinalization(t *testing.T) {
	store := &recoveryStoreStub{notFinal: map[string]bool{"ended-recovery": true}, candidates: map[SessionStatus][]Session{
		SessionStatusEnded: {{ID: "ended-recovery", Status: SessionStatusEnded}},
	}}
	attendance := &recoveryAttendanceStub{}
	reconciler, err := NewReconciler(store, &recoveryGatewayStub{}, []byte("server-only-key"))
	if err != nil {
		t.Fatal(err)
	}
	reconciler.SetAttendanceFinalizer(attendance)
	if err := reconciler.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if len(attendance.finalized) != 1 || attendance.finalized[0] != "ended-recovery" {
		t.Fatalf("finalized sessions = %v, want [ended-recovery]", attendance.finalized)
	}
}

func TestReconcilerSweepPaginatesPastUnfinishedFirstPage(t *testing.T) {
	const total = RecoveryCandidateLimit + 5
	store := &pagedRecoveryStoreStub{}
	for i := range total {
		store.all = append(store.all, Session{ID: fmt.Sprintf("scheduled-%03d", i), Status: SessionStatusScheduled})
	}
	gateway := &recoveryGatewayStub{closeErr: errors.New("provider unavailable")}
	reconciler, err := NewReconciler(store, gateway, []byte("server-only-key"))
	if err != nil {
		t.Fatal(err)
	}
	if err := reconciler.Sweep(context.Background()); err == nil {
		t.Fatal("a first page that never completes must surface the failures")
	}
	if len(store.attempts) != total {
		t.Fatalf("tried %d candidates, want all %d: later pages must be reached", len(store.attempts), total)
	}
}

func TestReconcilerSweepContinuesBeyondPageCapAndWraps(t *testing.T) {
	const total = maxRecoveryPages*RecoveryCandidateLimit + 1
	store := &pagedRecoveryStoreStub{}
	for i := 0; i < total; i++ {
		store.all = append(store.all, Session{ID: fmt.Sprintf("scheduled-%05d", i), Status: SessionStatusScheduled})
	}
	reconciler, err := NewReconciler(store, &recoveryGatewayStub{}, []byte("key"))
	if err != nil {
		t.Fatal(err)
	}
	if err := reconciler.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if err := reconciler.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if len(store.attempts) != total {
		t.Fatalf("processed %d candidates after two sweeps, want %d", len(store.attempts), total)
	}
	if err := reconciler.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if store.attempts[total] != "scheduled-00000" {
		t.Fatalf("did not wrap: %s", store.attempts[total])
	}
}

type failingPageStore struct {
	pagedRecoveryStoreStub
	fail bool
}

func (s *failingPageStore) ListRecoveryCandidatesAfterID(ctx context.Context, status SessionStatus, afterID string, limit int) ([]Session, error) {
	if s.fail && status == SessionStatusScheduled && afterID != "" {
		s.fail = false
		return nil, errors.New("page unavailable")
	}
	return s.pagedRecoveryStoreStub.ListRecoveryCandidatesAfterID(ctx, status, afterID, limit)
}

func TestReconcilerSweepRetriesPageAfterQueryError(t *testing.T) {
	store := &failingPageStore{fail: true}
	for i := 0; i <= RecoveryCandidateLimit; i++ {
		store.all = append(store.all, Session{ID: fmt.Sprintf("scheduled-%03d", i), Status: SessionStatusScheduled})
	}
	r, err := NewReconciler(store, &recoveryGatewayStub{}, []byte("key"))
	if err != nil {
		t.Fatal(err)
	}
	if err := r.Sweep(context.Background()); err == nil {
		t.Fatal("expected page error")
	}
	if err := r.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if len(store.attempts) != RecoveryCandidateLimit+1 {
		t.Fatalf("processed %d candidates, want %d", len(store.attempts), RecoveryCandidateLimit+1)
	}
}

func TestReconcilerSweepCanceledContextDoesNoWork(t *testing.T) {
	store := &pagedRecoveryStoreStub{all: []Session{{ID: "scheduled-001", Status: SessionStatusScheduled}}}
	r, err := NewReconciler(store, &recoveryGatewayStub{}, []byte("key"))
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if !errors.Is(r.Sweep(ctx), context.Canceled) {
		t.Fatal("expected cancellation")
	}
	if len(store.attempts) != 0 {
		t.Fatalf("processed canceled sweep: %v", store.attempts)
	}
}

func TestReconcilerSweepStopsClosingARoomNobodyCanReopen(t *testing.T) {
	ended := time.Date(2026, 12, 21, 12, 0, 0, 0, time.UTC)
	newReconciler := func(t *testing.T, gateway *recoveryGatewayStub, attendance *recoveryAttendanceStub) *Reconciler {
		t.Helper()
		store := &recoveryStoreStub{notFinal: map[string]bool{"ended-1": true}, candidates: map[SessionStatus][]Session{
			SessionStatusEnded: {{ID: "ended-1", Status: SessionStatusEnded, ActualEnd: &ended, MediaRoomRef: "room"}},
		}}
		r, err := NewReconciler(store, gateway, []byte("key"))
		if err != nil {
			t.Fatal(err)
		}
		r.SetAttendanceFinalizer(attendance)
		return r
	}
	sweepAt := func(t *testing.T, r *Reconciler, now time.Time, wantErr bool) {
		t.Helper()
		r.clock = func() time.Time { return now }
		if err := r.Sweep(context.Background()); (err != nil) != wantErr {
			t.Fatalf("sweep error = %v, want error %t", err, wantErr)
		}
	}

	t.Run("keeps closing while an issued credential can reopen it", func(t *testing.T) {
		gateway := &recoveryGatewayStub{}
		r := newReconciler(t, gateway, &recoveryAttendanceStub{})
		sweepAt(t, r, ended.Add(time.Minute), false)
		sweepAt(t, r, ended.Add(MediaCredentialLifetime), false)
		if len(gateway.closed) != 2 {
			t.Fatalf("closed %d times, want 2", len(gateway.closed))
		}
	})

	t.Run("closes in every sweep of the whole window and once after it", func(t *testing.T) {
		gateway := &recoveryGatewayStub{}
		r := newReconciler(t, gateway, &recoveryAttendanceStub{})
		const interval = 30 * time.Second
		for at := interval; at <= roomReopenWindow+5*time.Minute; at += interval {
			sweepAt(t, r, ended.Add(at), false)
		}
		if want := int(roomReopenWindow/interval) + 1; len(gateway.closed) != want {
			t.Fatalf("closed %d times, want %d", len(gateway.closed), want)
		}
	})

	t.Run("closes once more after that and stops, unfinished attendance recovery continues", func(t *testing.T) {
		gateway, attendance := &recoveryGatewayStub{}, &recoveryAttendanceStub{}
		r := newReconciler(t, gateway, attendance)
		for i := range 3 {
			sweepAt(t, r, ended.Add(2*MediaCredentialLifetime+time.Duration(i)*time.Minute), false)
		}
		if len(gateway.closed) != 1 {
			t.Fatalf("closed %d times, want 1", len(gateway.closed))
		}
		if len(attendance.finalized) != 3 {
			t.Fatalf("finalized %d times, want 3", len(attendance.finalized))
		}
	})

	t.Run("retries a failed closing", func(t *testing.T) {
		gateway := &recoveryGatewayStub{closeErr: errors.New("provider unavailable")}
		r := newReconciler(t, gateway, &recoveryAttendanceStub{})
		late := ended.Add(2 * MediaCredentialLifetime)
		sweepAt(t, r, late, true)
		gateway.closeErr = nil
		sweepAt(t, r, late, false)
		if len(gateway.closed) != 2 {
			t.Fatalf("closed %d times, want 2", len(gateway.closed))
		}
	})
}

// endedReconciler builds a reconciler over count sessions that ended long ago,
// with final attendance, and a clock the test can move.
func endedReconciler(t *testing.T, count int) (*Reconciler, *recoveryStoreStub, *recoveryGatewayStub, *recoveryAttendanceStub, *time.Time) {
	t.Helper()
	now := time.Date(2026, 12, 31, 12, 0, 0, 0, time.UTC)
	old := now.Add(-30 * 24 * time.Hour)
	store := &recoveryStoreStub{notFinal: map[string]bool{}, candidates: map[SessionStatus][]Session{}}
	for i := range count {
		id := fmt.Sprintf("old-%03d", i)
		store.candidates[SessionStatusEnded] = append(store.candidates[SessionStatusEnded],
			Session{ID: id, Status: SessionStatusEnded, ActualEnd: &old, MediaRoomRef: MediaRoomRef("room-" + id)})
	}
	gateway, attendance := &recoveryGatewayStub{}, &recoveryAttendanceStub{}
	r, err := NewReconciler(store, gateway, []byte("key"))
	if err != nil {
		t.Fatal(err)
	}
	r.SetAttendanceFinalizer(attendance)
	r.clock = func() time.Time { return now }
	return r, store, gateway, attendance, &now
}

func TestReconcilerVisitsOldEndedSessionsOnceAfterAStart(t *testing.T) {
	r, store, gateway, attendance, now := endedReconciler(t, 60)
	for range 3 {
		if err := r.Sweep(context.Background()); err != nil {
			t.Fatal(err)
		}
		*now = now.Add(30 * time.Second)
	}
	if len(gateway.closed) != 60 || len(store.attempts) != 60 {
		t.Fatalf("closed %d rooms with %d locks in 3 sweeps, want 60 each", len(gateway.closed), len(store.attempts))
	}
	if len(attendance.finalized) != 0 {
		t.Fatalf("final attendance was written again: %v", attendance.finalized)
	}
}

func TestReconcilerRetriesEveryRoomLeftOpenByALongOutage(t *testing.T) {
	r, _, gateway, _, now := endedReconciler(t, 60)
	gateway.closeErr = errors.New("provider unavailable")
	for i := 1; i <= 5; i++ {
		if err := r.Sweep(context.Background()); err == nil {
			t.Fatal("the failed closings must be reported")
		}
		if len(gateway.closed) != i*RecoveryCandidateLimit {
			t.Fatalf("tried %d closings after %d sweeps, want one batch in each", len(gateway.closed), i)
		}
		*now = now.Add(24 * time.Hour)
	}
	gateway.closeErr, gateway.closed = nil, nil
	if err := r.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	closed := map[MediaRoomRef]bool{}
	for _, ref := range gateway.closed {
		closed[ref] = true
	}
	if len(closed) != 60 {
		t.Fatalf("closed %d rooms after the outage, want all 60", len(closed))
	}
}

// A session can end while its listing fails; it must be found afterwards,
// however long that lasted.
func TestReconcilerFindsSessionsThatEndedWhileListingFailed(t *testing.T) {
	r, store, gateway, _, now := endedReconciler(t, 0)
	if err := r.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	ended := now.Add(time.Minute)
	store.candidates[SessionStatusEnded] = []Session{{ID: "ended", Status: SessionStatusEnded, ActualEnd: &ended, MediaRoomRef: "room"}}
	store.endedErr = errors.New("database unavailable")
	*now = now.Add(2 * roomReopenWindow)
	if err := r.Sweep(context.Background()); !errors.Is(err, store.endedErr) {
		t.Fatalf("sweep = %v, want the listing failure", err)
	}
	store.endedErr = nil
	*now = now.Add(5 * roomReopenWindow)
	if err := r.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if len(gateway.closed) != 1 {
		t.Fatalf("closed = %v, want the room of the session that ended meanwhile", gateway.closed)
	}
}

func TestReconcilerClosesTheRoomWhenAttendanceFails(t *testing.T) {
	r, store, gateway, attendance, _ := endedReconciler(t, 1)
	store.notFinal["old-000"] = true
	attendance.fail = map[string]bool{"old-000": true}
	for range 2 {
		if err := r.Sweep(context.Background()); err == nil {
			t.Fatal("the attendance failure must be reported")
		}
	}
	if len(gateway.closed) != 1 || len(attendance.finalized) != 2 {
		t.Fatalf("closed %d, finalized %d; want the room closed once and attendance tried twice", len(gateway.closed), len(attendance.finalized))
	}
}

// An ending can commit, or carry a time, a little before a listing that did not
// see it.
func TestReconcilerFindsAnEndingThatCommittedLate(t *testing.T) {
	r, store, gateway, _, now := endedReconciler(t, 0)
	if err := r.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	ended := now.Add(-3 * time.Minute)
	store.candidates[SessionStatusEnded] = []Session{{ID: "late", Status: SessionStatusEnded, ActualEnd: &ended, MediaRoomRef: "room"}}
	*now = now.Add(30 * time.Second)
	if err := r.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if len(gateway.closed) != 1 {
		t.Fatalf("closed = %v, want the room of the late ending", gateway.closed)
	}
}

// busyRecoveryStore refuses every session lock while busy.
type busyRecoveryStore struct {
	*recoveryStoreStub
	busy bool
}

func (s *busyRecoveryStore) TrySessionLock(ctx context.Context, id string, fn func(context.Context) error) (bool, error) {
	if s.busy {
		return false, nil
	}
	return s.recoveryStoreStub.TrySessionLock(ctx, id, fn)
}

func TestReconcilerComesBackToABusyEndedSession(t *testing.T) {
	r, stub, gateway, attendance, now := endedReconciler(t, 1)
	stub.notFinal["old-000"] = true
	store := &busyRecoveryStore{recoveryStoreStub: stub, busy: true}
	r.store = store
	if err := r.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	store.busy = false
	// Only the reconciler's own list still knows the session.
	delete(stub.notFinal, "old-000")
	*now = now.Add(30 * time.Second)
	if err := r.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if len(gateway.closed) != 1 || len(attendance.finalized) != 1 {
		t.Fatalf("closed %v, finalized %v; want both done once it was free", gateway.closed, attendance.finalized)
	}
}
