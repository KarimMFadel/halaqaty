package sessions

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"
)

// presenceFakeStore adds the departure and automatic-ending port to fakeStore
// and records what the service asks of it.
type presenceFakeStore struct {
	*fakeStore
	room struct {
		sessionID string
		present   bool
		err       error
	}
	reconciled    [][]string
	reconcileErr  error
	restored      []string
	departed      []string
	barred        []string
	expiredReason EndReason
	checkedIdle   []bool
	askedLast     []bool
	departure     Departure
	departErr     error
}

func (p *presenceFakeStore) DatabaseTime(context.Context) (time.Time, error) {
	return time.Now(), nil
}

func (p *presenceFakeStore) FindRoomPresence(context.Context, MediaRoomRef, string) (string, bool, error) {
	return p.room.sessionID, p.room.present, p.room.err
}

func (p *presenceFakeStore) ReconcilePresence(_ context.Context, _ string, connected []string, _ time.Time) (PresenceChanges, error) {
	p.reconciled = append(p.reconciled, connected)
	return PresenceChanges{Restored: p.restored, Departed: p.departed}, p.reconcileErr
}

func (p *presenceFakeStore) BarredParticipants(context.Context, string, []string) ([]string, error) {
	return p.barred, nil
}

func (p *presenceFakeStore) EndExpiredSession(_ context.Context, sessionID string, checkIdle bool) (Session, bool, error) {
	p.checkedIdle = append(p.checkedIdle, checkIdle)
	if p.expiredReason == "" || (p.expiredReason == EndReasonIdleTimeout && !checkIdle) {
		return Session{}, false, nil
	}
	ended, err := p.EndSession(context.Background(), sessionID, p.expiredReason)
	if errors.Is(err, ErrSessionAlreadyEnded) {
		return Session{}, false, nil
	}
	return ended, err == nil, err
}

func (p *presenceFakeStore) DepartSession(_ context.Context, _, _ string, askIfLastManager bool) (Departure, error) {
	p.askedLast = append(p.askedLast, askIfLastManager)
	return p.departure, p.departErr
}

// EndSession and the rest of the moderation port; only EndSession is used.
func (p *presenceFakeStore) EndSession(_ context.Context, sessionID string, reason EndReason) (Session, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	s := p.sessions[sessionID]
	if s.Status != SessionStatusActive {
		return Session{}, ErrSessionAlreadyEnded
	}
	endedAt := s.ActualStart.Add(time.Hour)
	s.Status, s.EndReason, s.ActualEnd = SessionStatusEnded, reason, &endedAt
	return *s, nil
}
func (p *presenceFakeStore) SetLock(context.Context, string, bool) (Session, error) {
	return Session{}, nil
}
func (p *presenceFakeStore) ReconnectPresence(context.Context, string, string) (Session, error) {
	return Session{}, nil
}
func (p *presenceFakeStore) RemoveParticipant(context.Context, string, string) (Session, error) {
	return Session{}, nil
}
func (p *presenceFakeStore) SetHandRaised(context.Context, string, string) error  { return nil }
func (p *presenceFakeStore) SetHandLowered(context.Context, string, string) error { return nil }

// ListSessionParticipants shows the people a repair restores as present.
func (p *presenceFakeStore) ListSessionParticipants(_ context.Context, sessionID string) ([]ParticipantPresence, error) {
	rows := make([]ParticipantPresence, 0, len(p.restored))
	for _, userID := range p.restored {
		rows = append(rows, ParticipantPresence{SessionID: sessionID, UserID: userID, DisplayName: "Member", IsCurrentlyPresent: true})
	}
	return rows, nil
}

// endingRecorder records the steps of an ending in the order they happen.
type endingRecorder struct {
	fakeGateway
	steps   []string
	events  []map[string]any
	ctxErr  error
	joined  []string
	removed []string
}

func (g *endingRecorder) CloseRoom(ctx context.Context, _ MediaRoomRef) error {
	g.steps = append(g.steps, "close room")
	g.ctxErr = ctx.Err()
	return errors.New("provider unavailable")
}
func (g *endingRecorder) OnSessionStarted(context.Context, string) error { return nil }
func (g *endingRecorder) OnParticipantJoined(_ context.Context, _, userID string) error {
	g.joined = append(g.joined, userID)
	return nil
}
func (g *endingRecorder) RemoveParticipant(_ context.Context, _ MediaRoomRef, userID string) error {
	g.removed = append(g.removed, userID)
	return errors.New("already disconnected")
}
func (g *endingRecorder) OnSessionEnded(context.Context, string) error {
	g.steps = append(g.steps, "queue")
	return nil
}

const presenceSessionID = "11111111-1111-4111-8111-111111111111"

func newPresenceService(t *testing.T) (*Service, *presenceFakeStore, *endingRecorder, Session) {
	t.Helper()
	store := &presenceFakeStore{fakeStore: newFakeStore()}
	gateway := &endingRecorder{}
	roles := &fakeRoles{roles: map[string]map[string]string{}}
	seedUS1Roles(roles)
	svc := NewService(store, gateway, roles)
	startedAt := time.Now().Add(-time.Hour)
	sess := Session{ID: presenceSessionID, CircleID: us1CircleID, Status: SessionStatusActive, MediaRoomRef: "room-1", ActualStart: &startedAt}
	store.seedActive(sess)
	store.room.sessionID = sess.ID
	svc.SetQueueObserver(gateway)
	svc.SetSessionEventNotifier(func(_ context.Context, _, _ string, payload map[string]any) error {
		gateway.steps = append(gateway.steps, "event")
		gateway.events = append(gateway.events, payload)
		return errors.New("nobody connected")
	})
	return svc, store, gateway, sess
}

func TestApplyMediaEvent_SettlesFromConnectedPeopleOnlyWhenPresenceMayDiffer(t *testing.T) {
	cases := []struct {
		name    string
		event   MediaWebhookEventType
		present bool
		wantAsk bool
	}{
		{"left while present", EventParticipantLeft, true, true},
		{"duplicate left", EventParticipantLeft, false, false},
		{"joined while absent", EventParticipantJoined, false, true},
		{"duplicate joined", EventParticipantJoined, true, false},
		{"room finished", EventRoomFinished, false, true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			svc, store, gateway, _ := newPresenceService(t)
			store.room.present = tc.present
			gateway.connected = []string{us1Teacher}
			if err := svc.ApplyMediaEvent(context.Background(), MediaWebhookEvent{Type: tc.event, RoomRef: "room-1", Identity: us1Student}); err != nil {
				t.Fatal(err)
			}
			if asked := len(store.reconciled) == 1; asked != tc.wantAsk {
				t.Fatalf("reconciled = %v, want %v", asked, tc.wantAsk)
			}
			if tc.wantAsk && !reflect.DeepEqual(store.reconciled[0], []string{us1Teacher}) {
				t.Fatalf("reconciled with %v, want the connected people", store.reconciled[0])
			}
		})
	}
}

func TestApplyMediaEvent_UnknownRoomIsIgnoredAndFailuresAreReported(t *testing.T) {
	svc, store, gateway, _ := newPresenceService(t)
	store.room.err = ErrSessionNotFound
	event := MediaWebhookEvent{Type: EventParticipantLeft, RoomRef: "other", Identity: us1Student}
	if err := svc.ApplyMediaEvent(context.Background(), event); err != nil {
		t.Fatalf("unknown room: %v", err)
	}
	store.room.err, store.room.present = nil, true
	gateway.listErr = errors.New("provider down")
	if err := svc.ApplyMediaEvent(context.Background(), event); !errors.Is(err, gateway.listErr) {
		t.Fatalf("error = %v, want the provider failure", err)
	}
	if len(store.reconciled) != 0 {
		t.Fatal("presence must not change without a provider answer")
	}
}

func TestSettleActiveSession_AutomaticEndingRunsEveryStep(t *testing.T) {
	for _, reason := range []EndReason{EndReasonIdleTimeout, EndReasonDurationLimit} {
		t.Run(string(reason), func(t *testing.T) {
			svc, store, gateway, sess := newPresenceService(t)
			store.expiredReason = reason
			if err := svc.SettleActiveSession(context.Background(), sess); err != nil {
				t.Fatal(err)
			}
			if want := []string{"event", "close room", "queue"}; !reflect.DeepEqual(gateway.steps, want) {
				t.Fatalf("steps = %v, want %v", gateway.steps, want)
			}
			payload := gateway.events[0]["payload"].(map[string]any)
			if gateway.events[0]["type"] != "session.ended" || payload["ended_by"] != nil ||
				payload["end_reason"] != reason || payload["duration_seconds"] != int64(3600) {
				t.Fatalf("event = %v", gateway.events[0])
			}
			// A second sweep over the same stale candidate must stay silent.
			if err := svc.SettleActiveSession(context.Background(), sess); err != nil {
				t.Fatalf("second ending = %v", err)
			}
			if len(gateway.steps) != 3 {
				t.Fatalf("steps repeated: %v", gateway.steps)
			}
		})
	}
}

func TestSettleActiveSession_ProviderOutageNeverLooksEmptyButKeepsDurationLimit(t *testing.T) {
	svc, store, gateway, sess := newPresenceService(t)
	gateway.listErr = errors.New("provider down")
	store.expiredReason = EndReasonIdleTimeout
	if err := svc.SettleActiveSession(context.Background(), sess); !errors.Is(err, gateway.listErr) {
		t.Fatalf("error = %v, want the provider failure", err)
	}
	if store.sessions[sess.ID].Status != SessionStatusActive {
		t.Fatal("an unreachable provider must not end a session as idle")
	}
	store.expiredReason = EndReasonDurationLimit
	_ = svc.SettleActiveSession(context.Background(), sess)
	if store.sessions[sess.ID].EndReason != EndReasonDurationLimit {
		t.Fatal("the duration limit must not depend on the provider")
	}
}

func TestEndSession_AnnouncesManagerAndSurvivesCallerDisconnect(t *testing.T) {
	svc, _, gateway, sess := newPresenceService(t)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := svc.EndSession(ctx, us1Teacher, sess.ID, EndReasonManual); err != nil {
		t.Fatal(err)
	}
	if payload := gateway.events[0]["payload"].(map[string]any); payload["ended_by"] != us1Teacher {
		t.Fatalf("ended_by = %v, want the manager", payload["ended_by"])
	}
	if gateway.ctxErr != nil {
		t.Fatalf("closing the room used the caller's cancelled context: %v", gateway.ctxErr)
	}
}

func TestSyncPresence_RestoredPersonRejoinsTheQueueRound(t *testing.T) {
	svc, store, gateway, sess := newPresenceService(t)
	store.restored = []string{us1Student}
	if err := svc.SettleActiveSession(context.Background(), sess); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(gateway.joined, []string{us1Student}) {
		t.Fatalf("queue joins = %v, want the restored student", gateway.joined)
	}
}

// A media credential outlives a closed account or a removal, so someone can
// connect with it again.
func TestApplyMediaEvent_DisconnectsWhoMayNoLongerBeThere(t *testing.T) {
	svc, store, gateway, sess := newPresenceService(t)
	store.barred = []string{us1Student}
	var logs bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&logs, nil)))
	defer slog.SetDefault(previous)
	err := svc.ApplyMediaEvent(context.Background(), MediaWebhookEvent{Type: EventParticipantJoined, RoomRef: sess.MediaRoomRef, Identity: us1Student})
	if err != nil {
		t.Fatalf("a provider failure must not fail the sync: %v", err)
	}
	if !reflect.DeepEqual(gateway.removed, []string{us1Student}) {
		t.Fatalf("disconnected = %v, want the barred student", gateway.removed)
	}
	if got := logs.String(); !strings.Contains(got, sess.ID) || !strings.Contains(got, us1Student) || strings.Contains(got, "already disconnected") {
		t.Fatalf("log = %q, want the session and person IDs without the provider's text", got)
	}
}

func TestLeaveSession_DisconnectsOnlyWhoLeft(t *testing.T) {
	svc, store, gateway, sess := newPresenceService(t)
	store.departure = Departure{OthersPresent: 2}
	if _, err := svc.LeaveSession(context.Background(), us1Teacher, sess.ID, true); err != nil {
		t.Fatal(err)
	}
	if len(gateway.removed) != 0 {
		t.Fatal("a manager who is still choosing must stay connected")
	}
	store.departure = Departure{Left: true}
	if _, err := svc.LeaveSession(context.Background(), us1Teacher, sess.ID, false); err != nil {
		t.Fatalf("a provider failure must not fail leaving: %v", err)
	}
	if !reflect.DeepEqual(gateway.removed, []string{us1Teacher}) {
		t.Fatalf("disconnected = %v, want the person who left", gateway.removed)
	}
	store.room.present = true
	if _, err := svc.LeaveSession(context.Background(), us1Teacher, sess.ID, false); err != nil {
		t.Fatal(err)
	}
	if len(gateway.removed) != 1 {
		t.Fatal("someone who already came back must stay connected")
	}
}

// Past sessions are revisited forever; one slow cleanup must not stop active
// sessions from being settled.
func TestReconciler_SlowCleanupDoesNotDelayActiveSessions(t *testing.T) {
	active := Session{ID: "s1", Status: SessionStatusActive, MediaRoomRef: "room-1"}
	ended := Session{ID: "s0", Status: SessionStatusEnded, MediaRoomRef: "room-0"}
	store := &rereadRecoveryStore{
		recoveryStoreStub: recoveryStoreStub{candidates: map[SessionStatus][]Session{SessionStatusActive: {active}, SessionStatusEnded: {ended}}},
		current:           map[string]Session{"s0": ended, "s1": active},
	}
	gateway := &stuckCleanupGateway{cleaning: make(chan struct{})}
	reconciler, err := NewReconciler(store, gateway, []byte("server-only-key"))
	if err != nil {
		t.Fatal(err)
	}
	settled := make(chan struct{})
	reconciler.SetActiveSessionSettler(settlerFunc(func() {
		<-gateway.cleaning
		close(settled)
	}))
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- reconciler.Run(ctx) }()
	select {
	case <-settled:
	case <-time.After(2 * time.Second):
		t.Fatal("active session waited for cleanup")
	}
	cancel()
	if err := <-done; !errors.Is(err, context.Canceled) {
		t.Fatalf("run = %v", err)
	}
}

type settlerFunc func()

func (f settlerFunc) SettleActiveSession(context.Context, Session) error { f(); return nil }

// stuckCleanupGateway hangs while closing a room until the caller gives up.
type stuckCleanupGateway struct {
	fakeGateway
	cleaning chan struct{}
}

func (g *stuckCleanupGateway) CloseRoom(ctx context.Context, _ MediaRoomRef) error {
	close(g.cleaning)
	<-ctx.Done()
	return ctx.Err()
}

func TestHandlerLeave(t *testing.T) {
	cases := []struct {
		name, body string
		departure  Departure
		err        error
		wantAsk    bool
		wantStatus int
		wantBody   string
	}{
		{"plain leave", "", Departure{Left: true}, nil, false, http.StatusOK, `{"left":true,"others_present":0}`},
		{"last manager is asked", `{"ask_if_last_manager":true}`, Departure{OthersPresent: 3}, nil, true, http.StatusOK, `{"left":false,"others_present":3}`},
		{"never joined", "", Departure{}, ErrSessionNotFound, false, http.StatusNotFound, ""},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			svc, store, _, sess := newPresenceService(t)
			store.departure, store.departErr = tc.departure, tc.err
			rec := httptest.NewRecorder()
			NewHandler(svc).leave(rec, httptest.NewRequest(http.MethodPost, "/leave", strings.NewReader(tc.body)), us1Teacher, sess.ID)
			if rec.Code != tc.wantStatus {
				t.Fatalf("status = %d, want %d: %s", rec.Code, tc.wantStatus, rec.Body)
			}
			if tc.wantBody != "" && strings.TrimSpace(rec.Body.String()) != tc.wantBody {
				t.Fatalf("body = %s, want %s", rec.Body, tc.wantBody)
			}
			if !reflect.DeepEqual(store.askedLast, []bool{tc.wantAsk}) {
				t.Fatalf("asked = %v, want %v", store.askedLast, tc.wantAsk)
			}
		})
	}
}

func TestHandlerEnd_PersonCannotClaimAnAutomaticReason(t *testing.T) {
	svc, store, _, sess := newPresenceService(t)
	rec := httptest.NewRecorder()
	NewHandler(svc).end(rec, httptest.NewRequest(http.MethodPost, "/end", strings.NewReader(`{"end_reason":"idle_timeout"}`)), us1Teacher, sess.ID)
	if rec.Code != http.StatusOK || store.sessions[sess.ID].EndReason != EndReasonManual {
		t.Fatalf("status = %d, reason = %q, want a manual ending", rec.Code, store.sessions[sess.ID].EndReason)
	}
}

func TestHandlerMediaWebhook_AppliesEventAndAsksForRedelivery(t *testing.T) {
	svc, store, _, _ := newPresenceService(t)
	store.room.present = true
	handler := NewHandler(svc)
	handler.SetWebhookVerifier(&stubWebhookVerifier{event: MediaWebhookEvent{Type: EventParticipantLeft, RoomRef: "room-1", Identity: us1Student}})
	deliver := func() int {
		rec := httptest.NewRecorder()
		handler.HandleMediaWebhook(rec, httptest.NewRequest(http.MethodPost, "/webhooks/livekit", strings.NewReader("{}")))
		return rec.Code
	}
	if code := deliver(); code != http.StatusNoContent || len(store.reconciled) != 1 {
		t.Fatalf("status = %d, reconciled = %d", code, len(store.reconciled))
	}
	store.reconcileErr = errors.New("database down")
	if code := deliver(); code != http.StatusInternalServerError {
		t.Fatalf("failed event status = %d, want 500", code)
	}
}

// endingSettler ends the session the way SettleActiveSession does.
type endingSettler struct {
	store *rereadRecoveryStore
	err   error
}

func (s *endingSettler) SettleActiveSession(_ context.Context, sess Session) error {
	if s.err != nil {
		return s.err
	}
	sess.Status = SessionStatusEnded
	s.store.current[sess.ID] = sess
	return nil
}

type rereadRecoveryStore struct {
	recoveryStoreStub
	current map[string]Session
}

func (s *rereadRecoveryStore) GetSession(_ context.Context, id string) (Session, error) {
	return s.current[id], nil
}

func TestReconciler_EndedSessionIsClosedNotRecreated(t *testing.T) {
	active := Session{ID: "s1", Status: SessionStatusActive, MediaRoomRef: "room-1", MediaMode: MediaModeAudioOnly}
	store := &rereadRecoveryStore{
		recoveryStoreStub: recoveryStoreStub{candidates: map[SessionStatus][]Session{SessionStatusActive: {active}}},
		current:           map[string]Session{"s1": active},
	}
	gateway := &recoveryGatewayStub{}
	reconciler, err := NewReconciler(store, gateway, []byte("server-only-key"))
	if err != nil {
		t.Fatal(err)
	}
	settler := &endingSettler{store: store, err: errors.New("provider down")}
	reconciler.SetActiveSessionSettler(settler)

	if err := reconciler.Sweep(context.Background()); !errors.Is(err, settler.err) {
		t.Fatalf("sweep error = %v, want the settle failure reported", err)
	}
	if len(gateway.ensured) != 1 {
		t.Fatal("a session that is still active keeps its room")
	}
	settler.err = nil
	if err := reconciler.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if len(gateway.ensured) != 1 || !reflect.DeepEqual(gateway.closed, []MediaRoomRef{"room-1"}) {
		t.Fatalf("ensured = %v, closed = %v, want the ended room closed only", gateway.ensured, gateway.closed)
	}
}
