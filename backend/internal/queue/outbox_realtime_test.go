//go:build integration

package queue

import (
	"context"
	"encoding/json"
	"errors"
	"net"
	"net/http/httptest"
	"reflect"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

func TestRealtimeOutboxProjector_DeliversVersionedRedactedEventsToAuthorizedRecipients(t *testing.T) {
	ctx := context.Background()
	repo := newQueueRepository(t)
	teacherID := qSeedUser(t, repo, "realtime-teacher")
	selectedStudentID := qSeedUser(t, repo, "realtime-selected")
	nextStudentID := qSeedUser(t, repo, "realtime-next")
	circleID := qSeedCircle(t, repo, teacherID)
	for _, member := range []struct{ id, role string }{
		{teacherID, "teacher"},
		{selectedStudentID, "student"},
		{nextStudentID, "student"},
	} {
		qSeedMember(t, repo, circleID, member.id, member.role, time.Now().UTC())
	}
	sessionID := qInsertSession(t, repo, circleID, teacherID, "managers_and_student")
	round := qCreateRound(t, repo, sessionID, teacherID, "active", []string{selectedStudentID, nextStudentID})

	tickets := realtime.NewTicketService(outboxRealtimeTicketReader{circleID: circleID})
	hub := realtime.NewHub(tickets, outboxRealtimeAuthorizer{allowed: map[string]bool{
		teacherID: true, selectedStudentID: true, nextStudentID: true,
	}})
	projector := NewRealtimeOutboxProjector(repo, hub)
	hub.RegisterSessionEventProvider(projector.QueueState)
	server := httptest.NewServer(hub)
	defer server.Close()

	teacher := outboxRealtimeConnect(t, repo, server, tickets, teacherID, sessionID)
	defer func() { _ = teacher.Close() }()
	selected := outboxRealtimeConnect(t, repo, server, tickets, selectedStudentID, sessionID)
	defer func() { _ = selected.Close() }()
	next := outboxRealtimeConnect(t, repo, server, tickets, nextStudentID, sessionID)
	defer func() { _ = next.Close() }()

	turns := NewTurnService(repo)
	advanced, err := turns.Advance(ctx, round.ID, round.Version)
	if err != nil {
		t.Fatalf("advance: %v", err)
	}
	if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1, teacherID); err != nil {
		t.Fatalf("start: %v", err)
	}
	events, err := repo.ClaimDueOutboxEvents(ctx, 10)
	if err != nil {
		t.Fatalf("claim committed outbox events: %v", err)
	}
	if len(events) != 2 || events[0].RoundVersion != 2 || events[1].RoundVersion != 3 {
		t.Fatalf("claimed event versions = %#v, want [2 3]", events)
	}
	state, err := repo.LoadQueueState(ctx, round.ID, Viewer{IsManager: true})
	if err != nil {
		t.Fatal(err)
	}
	var nextEntryID string
	for _, entry := range state.Entries {
		if entry.StudentID == nextStudentID {
			nextEntryID = entry.ID
			if _, err := turns.Skip(ctx, entry.ID, entry.Version, teacherID); err != nil {
				t.Fatal(err)
			}
		}
	}
	dispatcher := NewOutboxDispatcher(repo, projector, nil, nil, nil, nil)
	for _, event := range events {
		if err := dispatcher.Dispatch(ctx, event); err != nil {
			t.Fatalf("dispatch %s: %v", event.EventType, err)
		}
	}

	teacherEvents := []map[string]any{outboxRealtimeRead(t, teacher), outboxRealtimeRead(t, teacher)}
	selectedEvents := []map[string]any{outboxRealtimeRead(t, selected), outboxRealtimeRead(t, selected), outboxRealtimeRead(t, selected)}
	nextEvents := []map[string]any{outboxRealtimeRead(t, next), outboxRealtimeRead(t, next), outboxRealtimeRead(t, next)}

	outboxRealtimeAssertEvent(t, teacherEvents[0], "queue.advanced", events[0].EventID, 2)
	outboxRealtimeAssertEvent(t, teacherEvents[1], "queue.entry_updated", events[1].EventID, 3)
	outboxRealtimeAssertEvent(t, selectedEvents[0], "queue.advanced", events[0].EventID, 2)
	outboxRealtimeAssertEvent(t, selectedEvents[1], "queue.entry_updated", events[1].EventID, 3)
	outboxRealtimeAssertEvent(t, selectedEvents[2], "queue.your_turn", "", 3)
	outboxRealtimeAssertEvent(t, nextEvents[0], "queue.advanced", events[0].EventID, 2)
	outboxRealtimeAssertEvent(t, nextEvents[1], "queue.next_soon", "", 2)
	outboxRealtimeAssertEvent(t, nextEvents[2], "queue.entry_updated", events[1].EventID, 3)
	if nextEvents[1]["occurred_at"] != events[0].SourceEventAt.UTC().Format(time.RFC3339Nano) || nextEvents[1]["payload"].(map[string]any)["position"] != float64(2) {
		t.Fatalf("replay changed captured time or position: %v", nextEvents[1])
	}
	surahNames, err := repo.SurahNames(ctx, 1)
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		got             map[string]any
		parent          OutboxEvent
		kind, recipient string
		payload         map[string]any
	}{
		{nextEvents[1], events[0], "queue.next_soon", nextStudentID, map[string]any{"session_id": sessionID, "round_id": round.ID, "queue_entry_id": nextEntryID, "position": float64(2), "version": float64(2)}},
		{selectedEvents[2], events[1], "queue.your_turn", selectedStudentID, map[string]any{"session_id": sessionID, "round_id": round.ID, "queue_entry_id": *advanced.SelectedEntryID, "round_type": "revision", "surah_id": float64(1), "surah_name": surahNames.Transliterated, "from_ayah": float64(1), "to_ayah": float64(7), "version": float64(3)}},
	} {
		id := uuid.NewSHA1(uuid.NameSpaceURL, []byte(tc.parent.EventID+"|"+tc.kind+"|"+tc.recipient)).String()
		want := map[string]any{"type": tc.kind, "event_id": id, "occurred_at": tc.parent.SourceEventAt.UTC().Format(time.RFC3339Nano), "payload": tc.payload}
		if !reflect.DeepEqual(tc.got, want) {
			t.Fatalf("%s envelope = %#v, want %#v", tc.kind, tc.got, want)
		}
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE recitation_queue SET from_ayah=2 WHERE id=$1::uuid`, round.ID); err != nil {
		t.Fatal(err)
	}
	topic, err := realtime.NewSessionTopic(sessionID)
	if err != nil {
		t.Fatal(err)
	}
	replayHub := realtime.NewHub(tickets, outboxRealtimeAuthorizer{allowed: map[string]bool{teacherID: true, selectedStudentID: true, nextStudentID: true}})
	replayProjector := NewRealtimeOutboxProjector(repo, replayHub)
	replayHub.RegisterSessionEventProvider(replayProjector.QueueState)
	replayServer := httptest.NewServer(replayHub)
	defer replayServer.Close()
	replayTeacher := outboxRealtimeConnect(t, repo, replayServer, tickets, teacherID, sessionID)
	defer func() { _ = replayTeacher.Close() }()
	replaySelected := outboxRealtimeConnect(t, repo, replayServer, tickets, selectedStudentID, sessionID)
	defer func() { _ = replaySelected.Close() }()
	replayNext := outboxRealtimeConnect(t, repo, replayServer, tickets, nextStudentID, sessionID)
	defer func() { _ = replayNext.Close() }()
	for _, event := range events {
		if err := replayProjector.deliverCapturedPrompts(ctx, topic, event); err != nil {
			t.Fatal(err)
		}
	}
	if got := outboxRealtimeRead(t, replayNext); !reflect.DeepEqual(got, nextEvents[1]) {
		t.Fatalf("next replay = %#v, want %#v", got, nextEvents[1])
	}
	if got := outboxRealtimeRead(t, replaySelected); !reflect.DeepEqual(got, selectedEvents[2]) {
		t.Fatalf("turn replay = %#v, want %#v", got, selectedEvents[2])
	}
	for _, conn := range []*websocket.Conn{replayTeacher, replaySelected, replayNext} {
		if err := conn.SetReadDeadline(time.Now().Add(100 * time.Millisecond)); err != nil {
			t.Fatal(err)
		}
		if _, _, err := conn.ReadMessage(); err == nil {
			t.Fatal("prompt replay reached another recipient")
		} else if timeout, ok := err.(net.Error); !ok || !timeout.Timeout() {
			t.Fatalf("waiting for unexpected prompt: %v", err)
		}
	}
	legacy := OutboxEvent{EventID: "33333333-3333-4333-8333-333333333333", SessionID: sessionID, RoundID: round.ID, EventType: realtime.EventQueueAdvanced, RoundVersion: 3, EventMetadata: json.RawMessage(`{}`)}
	if err := projector.ProjectAndDeliver(ctx, legacy); err != nil {
		t.Fatal(err)
	}
	outboxRealtimeAssertEvent(t, outboxRealtimeRead(t, next), realtime.EventQueueAdvanced, legacy.EventID, 3)
	if err := next.SetReadDeadline(time.Now().Add(100 * time.Millisecond)); err != nil {
		t.Fatal(err)
	}
	if _, _, err := next.ReadMessage(); err == nil {
		t.Fatal("legacy event inferred a targeted prompt")
	}

	updatedPayload, ok := teacherEvents[1]["payload"].(map[string]any)
	if !ok || updatedPayload["student_id"] != selectedStudentID || updatedPayload["position"] != float64(1) || updatedPayload["entry_version"] != float64(2) {
		t.Fatalf("entry update must be server-built from committed state: %v", teacherEvents[1])
	}
	for _, event := range append(append([]map[string]any{}, teacherEvents...), append(selectedEvents, nextEvents...)...) {
		outboxRealtimeAssertNoSensitiveFields(t, event)
	}
}

func TestRealtimeOutboxProjector_QueueStateUsesWebSocketEntryIdentifiers(t *testing.T) {
	ctx := context.Background()
	repo := newQueueRepository(t)
	teacherID := qSeedUser(t, repo, "queue-state-teacher")
	studentID := qSeedUser(t, repo, "queue-state-student")
	circleID := qSeedCircle(t, repo, teacherID)
	qSeedMember(t, repo, circleID, teacherID, "teacher", time.Now().UTC())
	qSeedMember(t, repo, circleID, studentID, "student", time.Now().UTC())
	sessionID := qInsertSession(t, repo, circleID, teacherID, "managers_and_student")
	qCreateRound(t, repo, sessionID, teacherID, "active", []string{studentID})

	event, err := NewRealtimeOutboxProjector(repo, nil).QueueState(ctx, teacherID, sessionID)
	if err != nil {
		t.Fatalf("project queue state: %v", err)
	}
	payload, ok := event["payload"].(map[string]any)
	if !ok {
		t.Fatalf("queue state payload = %#v, want object", event["payload"])
	}
	entries, ok := payload["entries"].([]map[string]any)
	if !ok || len(entries) != 1 {
		t.Fatalf("queue state entries = %#v, want one entry", payload["entries"])
	}
	entryID, ok := entries[0]["queue_entry_id"].(string)
	if !ok || entryID == "" {
		t.Fatalf("queue state entry = %#v, want queue_entry_id", entries[0])
	}
	if _, present := entries[0]["id"]; present {
		t.Fatalf("queue state entry = %#v, REST id must not leak into WebSocket shape", entries[0])
	}
}

func TestRealtimeOutboxProjector_QueueStateReloadsVisibleFieldsAtSendTime(t *testing.T) {
	ctx := context.Background()
	repo := newQueueRepository(t)
	teacherID := qSeedUser(t, repo, "projection-teacher")
	studentID := qSeedUserWithDisplayName(t, repo, "projection-student", "Before")
	circleID := qSeedCircle(t, repo, teacherID)
	qSeedMember(t, repo, circleID, teacherID, "teacher", time.Now().UTC())
	qSeedMember(t, repo, circleID, studentID, "student", time.Now().UTC())
	sessionID := qInsertSession(t, repo, circleID, teacherID, "managers_and_student")
	round := qCreateRound(t, repo, sessionID, teacherID, "active", []string{studentID})
	projector := NewRealtimeOutboxProjector(repo, nil)

	before, err := projector.QueueState(ctx, studentID, sessionID)
	if err != nil {
		t.Fatalf("project initial queue state: %v", err)
	}
	beforeEntry := outboxRealtimeClientEntry(t, before)
	if beforeEntry["student_name"] != "Before" || beforeEntry["grade"] != nil || beforeEntry["grade_notes"] != nil {
		t.Fatalf("initial projection = %#v", beforeEntry)
	}

	if _, err := repo.pool.Exec(ctx, `
		UPDATE recitation_queue_entries
		SET status = 'completed', grade = 'excellent', teacher_notes = 'Latest note', version = version + 1
		WHERE queue_id = $1::uuid AND student_id = $2::uuid
	`, round.ID, studentID); err != nil {
		t.Fatalf("update committed queue details: %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE profiles SET display_name = 'After' WHERE user_id = $1::uuid`, studentID); err != nil {
		t.Fatalf("update committed display name: %v", err)
	}

	after, err := projector.QueueState(ctx, studentID, sessionID)
	if err != nil {
		t.Fatalf("project refreshed queue state: %v", err)
	}
	afterEntry := outboxRealtimeClientEntry(t, after)
	if afterEntry["student_name"] != "After" || afterEntry["grade"] != string(GradeExcellent) || afterEntry["grade_notes"] != "Latest note" {
		t.Fatalf("send-time projection did not reload committed visibility fields: %#v", afterEntry)
	}
}

func outboxRealtimeClientEntry(t *testing.T, event map[string]any) map[string]any {
	t.Helper()
	raw, err := json.Marshal(event)
	if err != nil {
		t.Fatalf("encode queue state: %v", err)
	}
	var clientEvent map[string]any
	if err := json.Unmarshal(raw, &clientEvent); err != nil {
		t.Fatalf("decode queue state: %v", err)
	}
	payload, ok := clientEvent["payload"].(map[string]any)
	if !ok {
		t.Fatalf("queue state payload = %#v, want object", clientEvent["payload"])
	}
	entries, ok := payload["entries"].([]any)
	if !ok || len(entries) != 1 {
		t.Fatalf("queue state entries = %#v, want one entry", payload["entries"])
	}
	entry, ok := entries[0].(map[string]any)
	if !ok {
		t.Fatalf("queue state entry = %#v, want object", entries[0])
	}
	return entry
}

func TestPolicyUpdate_CommitsQueuePolicyChangedOutboxEventForActiveRound(t *testing.T) {
	ctx := context.Background()
	repo := newQueueRepository(t)
	teacherID := qSeedUser(t, repo, "realtime-policy-teacher")
	circleID := qSeedCircle(t, repo, teacherID)
	qSeedMember(t, repo, circleID, teacherID, "teacher", time.Now().UTC())
	sessionID := qInsertSession(t, repo, circleID, teacherID, "managers_and_student")
	round := qCreateRound(t, repo, sessionID, teacherID, "active", nil)
	if _, err := repo.pool.Exec(ctx, `UPDATE sessions SET status = 'active' WHERE id = $1::uuid`, sessionID); err != nil {
		t.Fatalf("activate session: %v", err)
	}
	policyCtx, err := repo.SessionPolicy(ctx, sessionID)
	if err != nil {
		t.Fatalf("load policy: %v", err)
	}
	policy := policyCtx.Policy
	policy.OptOut = OptOutPolicyAutoApprove
	if _, err := NewPolicyService(repo).Update(ctx, sessionID, teacherID, policy.Version, policy); err != nil {
		t.Fatalf("update policy: %v", err)
	}
	events, err := repo.ClaimDueOutboxEvents(ctx, 10)
	if err != nil {
		t.Fatalf("claim policy outbox: %v", err)
	}
	if len(events) != 1 || events[0].EventType != "queue.policy_changed" || events[0].RoundID != round.ID || events[0].RoundVersion != policy.Version+1 {
		t.Fatalf("policy outbox event = %#v, want committed queue.policy_changed for active round", events)
	}
}

// The graded student always receives their own grade and note; another student
// receives them only under all_participants (ADR-018).
func TestRealtimeOutboxProjector_GradeSubmittedRecipients(t *testing.T) {
	for _, tc := range []struct {
		policy    GradeVisibility
		otherSees bool
	}{
		{GradeVisibilityManagersAndStudent, false},
		{GradeVisibilityAllParticipants, true},
	} {
		t.Run(string(tc.policy), func(t *testing.T) {
			ctx := context.Background()
			repo := newQueueRepository(t)
			teacherID := qSeedUser(t, repo, "grade-teacher")
			gradedID := qSeedUser(t, repo, "grade-graded")
			otherID := qSeedUser(t, repo, "grade-other")
			circleID := qSeedCircle(t, repo, teacherID)
			qSeedMember(t, repo, circleID, teacherID, "teacher", time.Now().UTC())
			qSeedMember(t, repo, circleID, gradedID, "student", time.Now().UTC())
			qSeedMember(t, repo, circleID, otherID, "student", time.Now().UTC())
			sessionID := qInsertSession(t, repo, circleID, teacherID, string(tc.policy))
			round := qCreateRound(t, repo, sessionID, teacherID, "active", []string{gradedID, otherID})
			qCompleteEntry(t, repo, round, teacherID, GradeGood, "well done")
			state, err := repo.LoadQueueState(ctx, round.ID, Viewer{IsManager: true})
			if err != nil {
				t.Fatalf("load queue state: %v", err)
			}
			entry := state.Entries[0]
			if entry.StudentID != gradedID {
				t.Fatalf("first entry student = %s, want graded student %s", entry.StudentID, gradedID)
			}

			tickets := realtime.NewTicketService(outboxRealtimeTicketReader{circleID: circleID})
			hub := realtime.NewHub(tickets, outboxRealtimeAuthorizer{allowed: map[string]bool{
				teacherID: true, gradedID: true, otherID: true,
			}})
			projector := NewRealtimeOutboxProjector(repo, hub)
			hub.RegisterSessionEventProvider(projector.QueueState)
			server := httptest.NewServer(hub)
			defer server.Close()
			teacher := outboxRealtimeConnect(t, repo, server, tickets, teacherID, sessionID)
			defer func() { _ = teacher.Close() }()
			graded := outboxRealtimeConnect(t, repo, server, tickets, gradedID, sessionID)
			defer func() { _ = graded.Close() }()
			other := outboxRealtimeConnect(t, repo, server, tickets, otherID, sessionID)
			defer func() { _ = other.Close() }()

			// Metadata names no student: the committed entry decides who was graded.
			event := OutboxEvent{
				EventID: uuid.NewString(), SessionID: sessionID, RoundID: round.ID, ResourceID: &entry.ID,
				EventType: realtime.EventQueueGradeSubmitted, RoundVersion: state.Round.Version, EventMetadata: json.RawMessage(`{}`),
			}
			if err := projector.ProjectAndDeliver(ctx, event); err != nil {
				t.Fatalf("deliver grade: %v", err)
			}

			recipients := []*websocket.Conn{teacher, graded}
			if tc.otherSees {
				recipients = append(recipients, other)
			}
			for _, conn := range recipients {
				got := outboxRealtimeRead(t, conn)
				payload, _ := got["payload"].(map[string]any)
				if got["type"] != realtime.EventQueueGradeSubmitted || payload["student_id"] != gradedID ||
					payload["grade"] != string(GradeGood) || payload["notes"] != "well done" {
					t.Fatalf("grade event = %v, want grade and note of the graded student", got)
				}
			}
			if tc.otherSees {
				return
			}
			if err := other.SetReadDeadline(time.Now().Add(100 * time.Millisecond)); err != nil {
				t.Fatal(err)
			}
			_, _, err = other.ReadMessage()
			var timeout net.Error
			if !errors.As(err, &timeout) || !timeout.Timeout() {
				t.Fatalf("other student read: got err=%v, want timeout (no grade event)", err)
			}
		})
	}
}

type outboxRealtimeTicketReader struct{ circleID string }

func (r outboxRealtimeTicketReader) ListCircleIDs(context.Context, string) ([]string, error) {
	return []string{r.circleID}, nil
}

type outboxRealtimeAuthorizer struct{ allowed map[string]bool }

func (a outboxRealtimeAuthorizer) AuthorizeSessionTopic(_ context.Context, userID, _ string) error {
	if !a.allowed[userID] {
		return errors.New("session topic unauthorized")
	}
	return nil
}

// qInsertBackendSession seeds the active device session a production realtime
// ticket is always issued for.
func qInsertBackendSession(t *testing.T, repo *Repository, userID string) string {
	t.Helper()
	var id string
	if err := repo.pool.QueryRow(context.Background(), `
		INSERT INTO user_sessions (user_id, last_activity_at, expires_at)
		VALUES ($1::uuid, NOW(), NOW() + INTERVAL '1 hour') RETURNING session_id::text`, userID).Scan(&id); err != nil {
		t.Fatalf("seed backend session: %v", err)
	}
	return id
}

func outboxRealtimeConnect(t *testing.T, repo *Repository, server *httptest.Server, tickets *realtime.TicketService, userID, sessionID string) *websocket.Conn {
	t.Helper()
	return outboxRealtimeConnectDevice(t, server, tickets, userID, sessionID, qInsertBackendSession(t, repo, userID))
}

func outboxRealtimeConnectDevice(t *testing.T, server *httptest.Server, tickets *realtime.TicketService, userID, sessionID, backendSessionID string) *websocket.Conn {
	t.Helper()
	ticket, err := tickets.IssueForSession(context.Background(), userID, backendSessionID)
	if err != nil {
		t.Fatalf("issue ticket: %v", err)
	}
	conn, _, err := websocket.DefaultDialer.Dial("ws"+server.URL[len("http"):]+"?token="+ticket.Token, nil)
	if err != nil {
		t.Fatalf("dial hub: %v", err)
	}
	if err := conn.WriteJSON(map[string]any{"action": "subscribe", "topic": "session." + sessionID}); err != nil {
		t.Fatalf("subscribe: %v", err)
	}
	if event := outboxRealtimeRead(t, conn); event["type"] != "subscribed" {
		t.Fatalf("subscribe response = %v", event)
	}
	if event := outboxRealtimeRead(t, conn); event["type"] != "queue.state" {
		t.Fatalf("queue state = %v", event)
	}
	return conn
}

func outboxRealtimeRead(t *testing.T, conn *websocket.Conn) map[string]any {
	t.Helper()
	if err := conn.SetReadDeadline(time.Now().Add(2 * time.Second)); err != nil {
		t.Fatalf("set read deadline: %v", err)
	}
	_, raw, err := conn.ReadMessage()
	if err != nil {
		t.Fatalf("read realtime event: %v", err)
	}
	var event map[string]any
	if err := json.Unmarshal(raw, &event); err != nil {
		t.Fatalf("decode realtime event: %v", err)
	}
	return event
}

func outboxRealtimeAssertEvent(t *testing.T, event map[string]any, eventType, eventID string, version int64) {
	t.Helper()
	if got := event["type"]; got != eventType {
		t.Fatalf("event type = %v, want %q", got, eventType)
	}
	if eventID != "" && event["event_id"] != eventID {
		t.Fatalf("event id = %v, want %q", event["event_id"], eventID)
	}
	if eventID == "" && event["event_id"] == "" {
		t.Fatalf("targeted %s event must have a stable event_id: %v", eventType, event)
	}
	payload, ok := event["payload"].(map[string]any)
	if !ok || payload["version"] != float64(version) {
		t.Fatalf("event payload version = %v, want %d", event["payload"], version)
	}
	if _, ok := event["occurred_at"].(string); !ok {
		t.Fatalf("event occurred_at = %v, want UTC timestamp", event["occurred_at"])
	}
}

func outboxRealtimeAssertNoSensitiveFields(t *testing.T, event map[string]any) {
	t.Helper()
	var walk func(map[string]any)
	walk = func(values map[string]any) {
		for key, value := range values {
			switch key {
			case "grade", "notes", "grade_notes", "media", "credential", "room", "endpoint", "provider", "url":
				t.Fatalf("event leaked prohibited field %q: %v", key, event)
			}
			if child, ok := value.(map[string]any); ok {
				walk(child)
			}
		}
	}
	walk(event)
}
