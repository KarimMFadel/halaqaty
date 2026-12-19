//go:build integration

package queue

import (
	"context"
	"encoding/json"
	"errors"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// membershipDeliveryFixture holds one live session whose teacher, graded
// student, and other student are all subscribed to the session topic.
type membershipDeliveryFixture struct {
	repo                         *Repository
	hub                          *realtime.Hub
	projector                    *RealtimeOutboxProjector
	topic                        realtime.Topic
	circleID, sessionID          string
	teacherID, gradedID, otherID string
	round                        Round
	conns                        map[string]*websocket.Conn
}

func newMembershipDeliveryFixture(t *testing.T, policy GradeVisibility) *membershipDeliveryFixture {
	t.Helper()
	repo := newQueueRepository(t)
	f := &membershipDeliveryFixture{repo: repo, conns: map[string]*websocket.Conn{}}
	f.teacherID = qSeedUser(t, repo, "delivery-teacher")
	f.gradedID = qSeedUser(t, repo, "delivery-graded")
	f.otherID = qSeedUser(t, repo, "delivery-other")
	f.circleID = qSeedCircle(t, repo, f.teacherID)
	qSeedMember(t, repo, f.circleID, f.teacherID, "teacher", time.Now().UTC())
	qSeedMember(t, repo, f.circleID, f.gradedID, "student", time.Now().UTC())
	qSeedMember(t, repo, f.circleID, f.otherID, "student", time.Now().UTC())
	f.sessionID = qInsertSession(t, repo, f.circleID, f.teacherID, string(policy))
	f.round = qCreateRound(t, repo, f.sessionID, f.teacherID, "active", []string{f.gradedID, f.otherID})
	for _, userID := range []string{f.teacherID, f.gradedID, f.otherID} {
		qInsertPresence(t, repo, f.sessionID, userID, time.Now().UTC(), true)
	}
	if _, err := repo.pool.Exec(context.Background(),
		`UPDATE sessions SET status = 'active', participant_count = 3 WHERE id = $1::uuid`, f.sessionID); err != nil {
		t.Fatalf("activate session: %v", err)
	}
	var err error
	if f.topic, err = realtime.NewSessionTopic(f.sessionID); err != nil {
		t.Fatal(err)
	}

	tickets := realtime.NewTicketService(outboxRealtimeTicketReader{circleID: f.circleID})
	f.hub = realtime.NewHub(tickets, outboxRealtimeAuthorizer{allowed: map[string]bool{
		f.teacherID: true, f.gradedID: true, f.otherID: true,
	}})
	f.projector = NewRealtimeOutboxProjector(repo, f.hub)
	f.hub.RegisterSessionEventProvider(f.projector.QueueState)
	server := httptest.NewServer(f.hub)
	t.Cleanup(server.Close)
	for _, userID := range []string{f.teacherID, f.gradedID, f.otherID} {
		conn := outboxRealtimeConnect(t, server, tickets, userID, f.sessionID)
		t.Cleanup(func() { _ = conn.Close() })
		f.conns[userID] = conn
	}
	return f
}

// removeMember applies the same row deletion as DELETE
// /circles/{id}/members/{userId} while the member's socket stays subscribed.
func (f *membershipDeliveryFixture) removeMember(t *testing.T, userID string) {
	t.Helper()
	tag, err := f.repo.pool.Exec(context.Background(),
		`DELETE FROM circle_members WHERE circle_id = $1::uuid AND user_id = $2::uuid`, f.circleID, userID)
	if err != nil || tag.RowsAffected() != 1 {
		t.Fatalf("remove member: rows=%d err=%v", tag.RowsAffected(), err)
	}
}

// removeFromSession applies the real moderator removal. The user stays a circle
// member and keeps the open socket. It also asserts that the subscribe-time
// rule denies the same user, so delivery and subscription cannot drift apart.
func (f *membershipDeliveryFixture) removeFromSession(t *testing.T, userID string) {
	t.Helper()
	ctx := context.Background()
	store := sessions.NewSessionRepository(f.repo.pool)
	if _, err := store.RemoveParticipant(ctx, f.sessionID, userID); err != nil {
		t.Fatalf("remove participant: %v", err)
	}
	service, err := sessions.NewServiceWithRoomKey(store, nil, studentRoleReader{}, []byte("delivery-room-key-0123456789012345"))
	if err != nil {
		t.Fatalf("create session service: %v", err)
	}
	if err := service.AuthorizeSessionTopic(ctx, userID, f.sessionID); !errors.Is(err, sessions.ErrParticipantRemoved) {
		t.Fatalf("AuthorizeSessionTopic after removal = %v, want ErrParticipantRemoved", err)
	}
}

// disconnect records a lost connection: absent, but not removed.
func (f *membershipDeliveryFixture) disconnect(t *testing.T, userID string) {
	t.Helper()
	tag, err := f.repo.pool.Exec(context.Background(), `
		UPDATE session_participant_presence SET is_currently_present = FALSE, last_left_at = NOW()
		WHERE session_id = $1::uuid AND user_id = $2::uuid`, f.sessionID, userID)
	if err != nil || tag.RowsAffected() != 1 {
		t.Fatalf("disconnect: rows=%d err=%v", tag.RowsAffected(), err)
	}
}

// removedFromEarlierSession records a removal in a different session of the
// same circle, which must not affect this one.
func (f *membershipDeliveryFixture) removedFromEarlierSession(t *testing.T, userID string) {
	t.Helper()
	earlierID := qInsertSession(t, f.repo, f.circleID, f.teacherID, string(GradeVisibilityManagersAndStudent))
	qInsertPresence(t, f.repo, earlierID, userID, time.Now().UTC(), false)
	if _, err := sessions.NewSessionRepository(f.repo.pool).RemoveParticipant(context.Background(), earlierID, userID); err != nil {
		t.Fatalf("remove participant from earlier session: %v", err)
	}
}

type studentRoleReader struct{}

func (studentRoleReader) RoleInCircle(context.Context, string, string) (string, error) {
	return "student", nil
}

func (studentRoleReader) ActiveRoleInCircle(context.Context, string, string) (string, error) {
	return "student", nil
}

func (f *membershipDeliveryFixture) setRole(t *testing.T, userID, role string) {
	t.Helper()
	tag, err := f.repo.pool.Exec(context.Background(),
		`UPDATE circle_members SET role = $3 WHERE circle_id = $1::uuid AND user_id = $2::uuid`, f.circleID, userID, role)
	if err != nil || tag.RowsAffected() != 1 {
		t.Fatalf("set role: rows=%d err=%v", tag.RowsAffected(), err)
	}
}

// teachAnotherCircle gives userID a manager role that must not count in this
// session's circle.
func (f *membershipDeliveryFixture) teachAnotherCircle(t *testing.T, userID string) {
	t.Helper()
	var circleID string
	if err := f.repo.pool.QueryRow(context.Background(), `
		INSERT INTO circles (name, teacher_id, invite_code)
		VALUES ('Other Circle', $1::uuid, 'HLQ-QREPO2') RETURNING id::text`, userID).Scan(&circleID); err != nil {
		t.Fatalf("seed other circle: %v", err)
	}
	qSeedMember(t, f.repo, circleID, userID, "teacher", time.Now().UTC())
}

func (f *membershipDeliveryFixture) deleteUser(t *testing.T, userID string) {
	t.Helper()
	tag, err := f.repo.pool.Exec(context.Background(), `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, userID)
	if err != nil || tag.RowsAffected() != 1 {
		t.Fatalf("delete user: rows=%d err=%v", tag.RowsAffected(), err)
	}
}

// receivedTypes returns the event types queued for userID, in order. A marker
// sent last on the same FIFO connection bounds the read without a timeout.
func (f *membershipDeliveryFixture) receivedTypes(t *testing.T, userID string) []string {
	t.Helper()
	const marker = "test.marker"
	if err := f.hub.SendToUser(f.topic, userID, uuid.NewString(), map[string]any{"type": marker}); err != nil {
		t.Fatalf("send marker: %v", err)
	}
	var types []string
	for {
		eventType, _ := outboxRealtimeRead(t, f.conns[userID])["type"].(string)
		if eventType == marker {
			return types
		}
		types = append(types, eventType)
	}
}

func (f *membershipDeliveryFixture) assertReceived(t *testing.T, want map[string][]string) {
	t.Helper()
	for userID, wantTypes := range want {
		got := f.receivedTypes(t, userID)
		if len(got) != len(wantTypes) {
			t.Fatalf("user %s received %v, want %v", userID, got, wantTypes)
		}
		for i := range got {
			if got[i] != wantTypes[i] {
				t.Fatalf("user %s received %v, want %v", userID, got, wantTypes)
			}
		}
	}
}

func (f *membershipDeliveryFixture) gradeEvent(t *testing.T) OutboxEvent {
	t.Helper()
	qCompleteEntry(t, f.repo, f.round, f.teacherID, GradeGood, "private note")
	state, err := f.repo.LoadQueueState(context.Background(), f.round.ID, Viewer{IsManager: true})
	if err != nil {
		t.Fatalf("load queue state: %v", err)
	}
	for _, entry := range state.Entries {
		if entry.StudentID != f.gradedID {
			continue
		}
		metadata, err := json.Marshal(map[string]string{"student_id": f.gradedID})
		if err != nil {
			t.Fatal(err)
		}
		return OutboxEvent{
			EventID: uuid.NewString(), SessionID: f.sessionID, RoundID: f.round.ID, ResourceID: &entry.ID,
			EventType: realtime.EventQueueGradeSubmitted, RoundVersion: state.Round.Version, EventMetadata: metadata,
		}
	}
	t.Fatal("graded entry not found")
	return OutboxEvent{}
}

// Grades and notes must follow current circle membership, not the membership
// that existed when the socket subscribed. Delivering twice also proves
// redelivery stays deduplicated for the recipients who remain.
func TestRealtimeOutboxProjector_GradeSubmittedRequiresCurrentMembership(t *testing.T) {
	grade := []string{realtime.EventQueueGradeSubmitted}
	for _, tc := range []struct {
		name   string
		policy GradeVisibility
		change func(*testing.T, *membershipDeliveryFixture)
		want   func(*membershipDeliveryFixture) map[string][]string
	}{
		{
			name: "removed graded student under managers_and_student", policy: GradeVisibilityManagersAndStudent,
			change: func(t *testing.T, f *membershipDeliveryFixture) { f.removeMember(t, f.gradedID) },
			want: func(f *membershipDeliveryFixture) map[string][]string {
				return map[string][]string{f.teacherID: grade, f.gradedID: nil, f.otherID: nil}
			},
		},
		{
			name: "removed graded student who teaches another circle", policy: GradeVisibilityManagersAndStudent,
			change: func(t *testing.T, f *membershipDeliveryFixture) {
				f.teachAnotherCircle(t, f.gradedID)
				f.removeMember(t, f.gradedID)
			},
			want: func(f *membershipDeliveryFixture) map[string][]string {
				return map[string][]string{f.teacherID: grade, f.gradedID: nil, f.otherID: nil}
			},
		},
		{
			name: "removed other student under all_participants", policy: GradeVisibilityAllParticipants,
			change: func(t *testing.T, f *membershipDeliveryFixture) { f.removeMember(t, f.otherID) },
			want: func(f *membershipDeliveryFixture) map[string][]string {
				return map[string][]string{f.teacherID: grade, f.gradedID: grade, f.otherID: nil}
			},
		},
		{
			name: "graded student removed from the session but not the circle", policy: GradeVisibilityManagersAndStudent,
			change: func(t *testing.T, f *membershipDeliveryFixture) { f.removeFromSession(t, f.gradedID) },
			want: func(f *membershipDeliveryFixture) map[string][]string {
				return map[string][]string{f.teacherID: grade, f.gradedID: nil, f.otherID: nil}
			},
		},
		{
			name: "disconnected student and student removed from an earlier session", policy: GradeVisibilityAllParticipants,
			change: func(t *testing.T, f *membershipDeliveryFixture) {
				f.disconnect(t, f.gradedID)
				f.removedFromEarlierSession(t, f.otherID)
			},
			want: func(f *membershipDeliveryFixture) map[string][]string {
				return map[string][]string{f.teacherID: grade, f.gradedID: grade, f.otherID: grade}
			},
		},
		{
			name: "deleted graded student", policy: GradeVisibilityManagersAndStudent,
			change: func(t *testing.T, f *membershipDeliveryFixture) { f.deleteUser(t, f.gradedID) },
			want: func(f *membershipDeliveryFixture) map[string][]string {
				return map[string][]string{f.teacherID: grade, f.gradedID: nil, f.otherID: nil}
			},
		},
		{
			name: "demoted teacher and promoted supervisor", policy: GradeVisibilityManagersAndStudent,
			change: func(t *testing.T, f *membershipDeliveryFixture) {
				f.setRole(t, f.teacherID, "student")
				f.setRole(t, f.otherID, "supervisor")
			},
			want: func(f *membershipDeliveryFixture) map[string][]string {
				return map[string][]string{f.teacherID: nil, f.gradedID: grade, f.otherID: grade}
			},
		},
		{
			name: "no removal under managers_and_student", policy: GradeVisibilityManagersAndStudent,
			want: func(f *membershipDeliveryFixture) map[string][]string {
				return map[string][]string{f.teacherID: grade, f.gradedID: grade, f.otherID: nil}
			},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newMembershipDeliveryFixture(t, tc.policy)
			event := f.gradeEvent(t)
			if tc.change != nil {
				tc.change(t, f)
			}
			for attempt := 1; attempt <= 2; attempt++ {
				if err := f.projector.ProjectAndDeliver(context.Background(), event); err != nil {
					t.Fatalf("deliver attempt %d: %v", attempt, err)
				}
			}
			f.assertReceived(t, tc.want(f))
		})
	}
}

// The remaining session-topic events carry no grade, but a user removed from
// the circle or the session must not follow the queue either: neither the
// broadcasts nor their own captured prompt.
func TestRealtimeOutboxProjector_QueueEventsRequireCurrentMembership(t *testing.T) {
	for _, tc := range []struct {
		name   string
		change func(*testing.T, *membershipDeliveryFixture)
		graded []string
	}{
		{"removed from the circle", func(t *testing.T, f *membershipDeliveryFixture) { f.removeMember(t, f.gradedID) }, nil},
		{"removed from the session", func(t *testing.T, f *membershipDeliveryFixture) { f.removeFromSession(t, f.gradedID) }, nil},
		{
			"disconnected only", func(t *testing.T, f *membershipDeliveryFixture) { f.disconnect(t, f.gradedID) },
			[]string{realtime.EventQueueAdvanced, realtime.EventQueueEntryUpdated, realtime.EventQueueYourTurn},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx := context.Background()
			f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
			turns := NewTurnService(f.repo)
			advanced, err := turns.Advance(ctx, f.round.ID, f.round.Version)
			if err != nil {
				t.Fatalf("advance: %v", err)
			}
			if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1); err != nil {
				t.Fatalf("start: %v", err)
			}
			events, err := f.repo.ClaimDueOutboxEvents(ctx, 10)
			if err != nil || len(events) != 2 {
				t.Fatalf("claim outbox events: got %d, err=%v, want 2", len(events), err)
			}
			tc.change(t, f)
			for _, event := range events {
				if err := f.projector.ProjectAndDeliver(ctx, event); err != nil {
					t.Fatalf("deliver %s: %v", event.EventType, err)
				}
			}
			f.assertReceived(t, map[string][]string{
				f.teacherID: {realtime.EventQueueAdvanced, realtime.EventQueueEntryUpdated},
				f.gradedID:  tc.graded,
				f.otherID:   {realtime.EventQueueAdvanced, realtime.EventQueueNextSoon, realtime.EventQueueEntryUpdated},
			})
		})
	}
}

// Manager-only events follow current managers: a manager who was deleted or
// removed from the session is excluded even with an open socket, a current
// supervisor is included, students never are.
func TestRealtimeOutboxProjector_ManagerEventsRequireCurrentManager(t *testing.T) {
	deleted := func(t *testing.T, f *membershipDeliveryFixture) { f.deleteUser(t, f.teacherID) }
	removedFromSession := func(t *testing.T, f *membershipDeliveryFixture) { f.removeFromSession(t, f.teacherID) }
	for _, tc := range []struct {
		name, eventType, metadata string
		change                    func(*testing.T, *membershipDeliveryFixture)
	}{
		{"opt-out, deleted manager", realtime.EventQueueOptOutRequested, `{}`, deleted},
		{"preorder, deleted manager", realtime.EventQueueReordered, `{"order_kind":"preorder_students"}`, deleted},
		{"opt-out, manager removed from the session", realtime.EventQueueOptOutRequested, `{}`, removedFromSession},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
			f.setRole(t, f.otherID, "supervisor")
			tc.change(t, f)
			event := OutboxEvent{
				EventID: uuid.NewString(), SessionID: f.sessionID, RoundID: f.round.ID,
				EventType: tc.eventType, RoundVersion: f.round.Version, EventMetadata: json.RawMessage(tc.metadata),
			}
			if err := f.projector.ProjectAndDeliver(context.Background(), event); err != nil {
				t.Fatalf("deliver: %v", err)
			}
			f.assertReceived(t, map[string][]string{f.teacherID: nil, f.gradedID: nil, f.otherID: {tc.eventType}})
		})
	}
}

// A failed membership read must surface as an error so the outbox retries; if
// it were treated as a denial, the event would be marked delivered and lost.
func TestRealtimeOutboxProjector_MembershipReadFailureIsNotADenial(t *testing.T) {
	f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
	canceled, cancel := context.WithCancel(context.Background())
	cancel()
	authorize := f.projector.authorizeCurrentRecipients(f.sessionID, anyViewer)
	delivery := realtime.AuthorizedDelivery{EventID: uuid.NewString(), Payload: map[string]any{"type": "test.event"}, Authorize: authorize}
	if err := f.hub.BroadcastAuthorized(canceled, f.topic, delivery); err == nil {
		t.Fatal("membership read failure: got nil error, want retryable error")
	}
	f.assertReceived(t, map[string][]string{f.teacherID: nil, f.gradedID: nil, f.otherID: nil})

	if err := f.hub.BroadcastAuthorized(context.Background(), f.topic, delivery); err != nil {
		t.Fatalf("retry delivery: %v", err)
	}
	want := []string{"test.event"}
	f.assertReceived(t, map[string][]string{f.teacherID: want, f.gradedID: want, f.otherID: want})
}
