package sessions

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// sentEvent is one live event as the service handed it to delivery.
type sentEvent struct {
	topicID, eventID string
	event            map[string]any
}

func (e sentEvent) kind() string { return e.event["type"].(string) }
func (e sentEvent) payload() map[string]any {
	return e.event["payload"].(map[string]any)
}

// recordLiveEvents captures session-topic and circle-topic events; delivery
// fails on purpose, which must never undo the committed change.
func recordLiveEvents(svc *Service) (session, circle *[]sentEvent) {
	session, circle = &[]sentEvent{}, &[]sentEvent{}
	svc.SetSessionEventNotifier(func(_ context.Context, sessionID, eventID string, event map[string]any) error {
		*session = append(*session, sentEvent{sessionID, eventID, event})
		return errors.New("nobody connected")
	})
	svc.SetCircleEventNotifier(func(_ context.Context, circleID, eventID string, event map[string]any) error {
		*circle = append(*circle, sentEvent{circleID, eventID, event})
		return errors.New("nobody connected")
	})
	return session, circle
}

func eventsOfKind(events []sentEvent, kind string) []sentEvent {
	var out []sentEvent
	for _, e := range events {
		if e.kind() == kind {
			out = append(out, e)
		}
	}
	return out
}

func startUS1Session(t *testing.T) (*Service, *fakeStore, *fakeGateway, Session) {
	t.Helper()
	svc, store, gateway, roles := newUS1Service()
	seedUS1Roles(roles)
	created, err := svc.CreateAdHocSession(context.Background(), us1Teacher, us1CircleID)
	if err != nil {
		t.Fatal(err)
	}
	return svc, store, gateway, created
}

// T112: a session going live is announced once to its circle, without any
// media credential; each start of the same session reuses one event ID so the
// hub delivers it once.
func TestLiveEvents_StartIsAnnouncedToTheCircle(t *testing.T) {
	svc, _, _, created := startUS1Session(t)
	session, circle := recordLiveEvents(svc)

	if _, _, err := svc.StartSession(context.Background(), us1Teacher, created.ID); err != nil {
		t.Fatalf("a failed announcement must not fail the start: %v", err)
	}
	if _, _, err := svc.StartSession(context.Background(), us1Super, created.ID); err != nil {
		t.Fatal(err)
	}

	if len(*circle) != 2 || (*circle)[0].eventID != (*circle)[1].eventID {
		t.Fatalf("circle events = %+v, want the same start event twice", *circle)
	}
	started := (*circle)[0]
	if started.topicID != us1CircleID || started.kind() != sessionEventStarted {
		t.Fatalf("start event = %+v", started)
	}
	want := map[string]any{"session_id": created.ID, "circle_id": us1CircleID}
	if !reflect.DeepEqual(started.payload(), want) {
		t.Fatalf("start payload = %v, want %v", started.payload(), want)
	}
	if joined := eventsOfKind(*session, sessionEventParticipantJoined); len(joined) != 2 {
		t.Fatalf("joined events = %d, want one per manager who opened the room", len(joined))
	}
}

// T112: joining, muting and removal reach everyone in the session.
func TestLiveEvents_JoinMuteAndRemoveAreAnnounced(t *testing.T) {
	svc, _, _, created := startUS1Session(t)
	if _, _, err := svc.StartSession(context.Background(), us1Teacher, created.ID); err != nil {
		t.Fatal(err)
	}
	session, _ := recordLiveEvents(svc)

	if _, _, err := svc.JoinSession(context.Background(), us1Student, created.ID); err != nil {
		t.Fatalf("a failed announcement must not fail the join: %v", err)
	}
	if err := svc.MuteParticipant(context.Background(), us1Teacher, created.ID, us1Student); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.RemoveParticipant(context.Background(), us1Teacher, created.ID, us1Student); err != nil {
		t.Fatal(err)
	}

	kinds := make([]string, 0, len(*session))
	for _, e := range *session {
		kinds = append(kinds, e.kind())
		if e.topicID != created.ID || e.eventID == "" || e.event["event_id"] != e.eventID {
			t.Errorf("event envelope = %+v", e)
		}
		if _, err := time.Parse(time.RFC3339, e.event["timestamp"].(string)); err != nil {
			t.Errorf("event timestamp: %v", err)
		}
	}
	wantKinds := []string{sessionEventParticipantJoined, sessionEventParticipantMuted, sessionEventParticipantRemoved}
	if !reflect.DeepEqual(kinds, wantKinds) {
		t.Fatalf("events = %v, want %v", kinds, wantKinds)
	}
	if got := (*session)[0].payload(); got["user_id"] != us1Student || got["display_name"] != "Member" || got["session_id"] != created.ID {
		t.Errorf("joined payload = %v", got)
	}
	for _, e := range (*session)[1:] {
		want := map[string]any{"session_id": created.ID, "user_id": us1Student, "changed_by": us1Teacher}
		if !reflect.DeepEqual(e.payload(), want) {
			t.Errorf("%s payload = %v, want %v", e.kind(), e.payload(), want)
		}
	}
}

// Muting everyone announces each person who was present.
func TestLiveEvents_MuteAllAnnouncesEveryonePresent(t *testing.T) {
	svc, _, _, created := startUS1Session(t)
	if _, _, err := svc.StartSession(context.Background(), us1Teacher, created.ID); err != nil {
		t.Fatal(err)
	}
	if _, _, err := svc.JoinSession(context.Background(), us1Student, created.ID); err != nil {
		t.Fatal(err)
	}
	session, _ := recordLiveEvents(svc)

	if err := svc.MuteAll(context.Background(), us1Super, created.ID); err != nil {
		t.Fatal(err)
	}
	muted := map[string]any{}
	for _, e := range eventsOfKind(*session, sessionEventParticipantMuted) {
		muted[e.payload()["user_id"].(string)] = e.payload()["changed_by"]
	}
	want := map[string]any{us1Teacher: us1Super, us1Student: us1Super}
	if !reflect.DeepEqual(muted, want) {
		t.Fatalf("muted = %v, want %v", muted, want)
	}
}

// T112: presence repair announces who came back and who dropped off; leaving
// announces the person who left.
func TestLiveEvents_PresenceChangesAreAnnounced(t *testing.T) {
	svc, store, _, sess := newPresenceService(t)
	session, _ := recordLiveEvents(svc)
	store.restored = []string{us1Student}
	store.departed = []string{us1Super}

	if err := svc.SettleActiveSession(context.Background(), sess); err != nil {
		t.Fatal(err)
	}
	store.restored, store.departed = nil, nil
	store.departure = Departure{Left: true}
	if _, err := svc.LeaveSession(context.Background(), us1Teacher, sess.ID, false); err != nil {
		t.Fatal(err)
	}

	type change struct{ kind, user string }
	var got []change
	for _, e := range *session {
		got = append(got, change{e.kind(), e.payload()["user_id"].(string)})
	}
	want := []change{
		{sessionEventParticipantJoined, us1Student},
		{sessionEventParticipantLeft, us1Super},
		{sessionEventParticipantLeft, us1Teacher},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("events = %v, want %v", got, want)
	}
	if left := (*session)[2].payload(); len(left) != 2 || left["session_id"] != sess.ID {
		t.Fatalf("left payload = %v, want only session_id and user_id", left)
	}
}

// T114: a mute is refused unless the session is live and the target is in it.
func TestMute_RefusedUnlessLiveAndTargetPresent(t *testing.T) {
	svc, store, gateway, created := startUS1Session(t)
	if err := svc.MuteParticipant(context.Background(), us1Teacher, created.ID, us1Student); !errors.Is(err, ErrSessionNotStartable) {
		t.Fatalf("mute before start = %v, want ErrSessionNotStartable", err)
	}
	if err := svc.MuteAll(context.Background(), us1Teacher, created.ID); !errors.Is(err, ErrSessionNotStartable) {
		t.Fatalf("mute-all before start = %v, want ErrSessionNotStartable", err)
	}
	if _, _, err := svc.StartSession(context.Background(), us1Teacher, created.ID); err != nil {
		t.Fatal(err)
	}
	if err := svc.MuteParticipant(context.Background(), us1Teacher, created.ID, us1Student); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("mute of someone never in the session = %v, want ErrSessionNotFound", err)
	}
	if _, _, err := svc.JoinSession(context.Background(), us1Student, created.ID); err != nil {
		t.Fatal(err)
	}
	store.markLeft(created.ID, us1Student)
	if err := svc.MuteParticipant(context.Background(), us1Teacher, created.ID, us1Student); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("mute of someone who left = %v, want ErrSessionNotFound", err)
	}
	if _, err := svc.EndSession(context.Background(), us1Teacher, created.ID, EndReasonManual); err != nil {
		t.Fatal(err)
	}
	if err := svc.MuteParticipant(context.Background(), us1Teacher, created.ID, us1Teacher); !errors.Is(err, ErrSessionAlreadyEnded) {
		t.Fatalf("mute after end = %v, want ErrSessionAlreadyEnded", err)
	}
	if err := svc.MuteAll(context.Background(), us1Teacher, created.ID); !errors.Is(err, ErrSessionAlreadyEnded) {
		t.Fatalf("mute-all after end = %v, want ErrSessionAlreadyEnded", err)
	}

	gateway.mu.Lock()
	defer gateway.mu.Unlock()
	if len(gateway.muted) != 0 || gateway.muteAll != 0 {
		t.Fatalf("a refused mute reached the media provider: muted=%v all=%d", gateway.muted, gateway.muteAll)
	}
}

// T113: every mute and removal leaves an audit record with who, whom and
// where, and nothing else.
func TestModerationAudit_MuteAndRemovalAreRecorded(t *testing.T) {
	svc, _, _, created := startUS1Session(t)
	var logs bytes.Buffer
	svc.SetAuditLogger(logging.NewAuditLogger(slog.New(slog.NewJSONHandler(&logs, nil))))
	if _, _, err := svc.StartSession(context.Background(), us1Teacher, created.ID); err != nil {
		t.Fatal(err)
	}
	if _, _, err := svc.JoinSession(context.Background(), us1Student, created.ID); err != nil {
		t.Fatal(err)
	}
	if err := svc.MuteAll(context.Background(), us1Super, created.ID); err != nil {
		t.Fatal(err)
	}
	if err := svc.MuteParticipant(context.Background(), us1Teacher, created.ID, us1Student); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.RemoveParticipant(context.Background(), us1Teacher, created.ID, us1Student); err != nil {
		t.Fatal(err)
	}
	if err := svc.MuteParticipant(context.Background(), us1Teacher, created.ID, us1Student); err == nil {
		t.Fatal("a removed person cannot be muted")
	}

	type record struct {
		Action, Actor, Target, Circle, Session string
	}
	var got []record
	for _, line := range strings.Split(strings.TrimSpace(logs.String()), "\n") {
		var entry map[string]any
		if err := json.Unmarshal([]byte(line), &entry); err != nil {
			t.Fatalf("audit line %q: %v", line, err)
		}
		if entry["msg"] != "audit_event" {
			continue
		}
		if entry["metadata"] != nil {
			t.Errorf("audit metadata = %v, want none", entry["metadata"])
		}
		got = append(got, record{
			entry["action"].(string), entry["actor_user_id"].(string), entry["target_user_id"].(string),
			entry["circle_id"].(string), entry["session_id"].(string),
		})
	}
	want := []record{
		{logging.ActionLiveSessionMuteAll, us1Super, "", us1CircleID, created.ID},
		{logging.ActionLiveSessionMute, us1Teacher, us1Student, us1CircleID, created.ID},
		{logging.ActionLiveSessionRemove, us1Teacher, us1Student, us1CircleID, created.ID},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("audit = %+v, want %+v", got, want)
	}
}

// startObserver fails its first OnSessionStarted calls.
type startObserver struct {
	recordingObserver
	failures int
}

func (o *startObserver) OnSessionStarted(ctx context.Context, sessionID string) error {
	if err := o.recordingObserver.OnSessionStarted(ctx, sessionID); err != nil {
		return err
	}
	if len(o.started) <= o.failures {
		return errors.New("queue database busy")
	}
	return nil
}

// T115: opening the queue at the start is retried, and a failure that
// persists is logged with the session instead of disappearing.
func TestBoundedQueueObserver_StartIsRetriedAndAFailureIsLogged(t *testing.T) {
	var logs bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&logs, nil)))
	defer slog.SetDefault(previous)

	recovers := &startObserver{failures: queueStartAttempts - 1}
	_ = NewBoundedQueueObserver(recovers, time.Second).OnSessionStarted(context.Background(), "session-1")
	if len(recovers.started) != queueStartAttempts {
		t.Fatalf("attempts = %d, want %d", len(recovers.started), queueStartAttempts)
	}
	if logs.Len() != 0 {
		t.Fatalf("a start that recovered must not be logged as failed: %s", logs.String())
	}

	fails := &startObserver{failures: queueStartAttempts}
	_ = NewBoundedQueueObserver(fails, time.Second).OnSessionStarted(context.Background(), "session-2")
	if len(fails.started) != queueStartAttempts {
		t.Fatalf("attempts = %d, want %d", len(fails.started), queueStartAttempts)
	}
	if got := logs.String(); !strings.Contains(got, `"session_id":"session-2"`) || !strings.Contains(got, "queue database busy") || !strings.Contains(got, `"level":"ERROR"`) {
		t.Fatalf("log = %q, want an error with the session and the cause", got)
	}
}

// T115: a planned session started inside the scheduling transaction runs the
// same after-start steps once that transaction commits.
func TestSessionStartCommitted_OpensTheQueueAndAnnouncesTheStart(t *testing.T) {
	svc, _, _, created := startUS1Session(t)
	if _, _, err := svc.StartSession(context.Background(), us1Teacher, created.ID); err != nil {
		t.Fatal(err)
	}
	observer := &recordingObserver{}
	svc.SetQueueObserver(observer)
	session, circle := recordLiveEvents(svc)

	sess, err := svc.store.GetSession(context.Background(), created.ID)
	if err != nil {
		t.Fatal(err)
	}
	svc.SessionStartCommitted(context.Background(), sess, us1Teacher)

	if !reflect.DeepEqual(observer.started, []string{created.ID}) {
		t.Fatalf("queue starts = %v", observer.started)
	}
	if len(*circle) != 1 || (*circle)[0].kind() != sessionEventStarted {
		t.Fatalf("circle events = %+v", *circle)
	}
	if joined := eventsOfKind(*session, sessionEventParticipantJoined); len(joined) != 1 || joined[0].payload()["user_id"] != us1Teacher {
		t.Fatalf("joined = %+v, want the starter", joined)
	}
	var nilService *Service
	nilService.SessionStartCommitted(context.Background(), sess, us1Teacher)
}
