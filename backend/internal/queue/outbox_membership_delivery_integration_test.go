//go:build integration

package queue

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http/httptest"
	"slices"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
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
	devices                      map[string]string // backend session of each user's connection
	connectDevice                func(t *testing.T, userID, backendSessionID string) *websocket.Conn
}

func newMembershipDeliveryFixture(t *testing.T, policy GradeVisibility) *membershipDeliveryFixture {
	t.Helper()
	repo := newQueueRepository(t)
	f := &membershipDeliveryFixture{repo: repo, conns: map[string]*websocket.Conn{}, devices: map[string]string{}}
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
	f.connectDevice = func(t *testing.T, userID, backendSessionID string) *websocket.Conn {
		t.Helper()
		conn := outboxRealtimeConnectDevice(t, server, tickets, userID, f.sessionID, backendSessionID)
		t.Cleanup(func() { _ = conn.Close() })
		return conn
	}
	for _, userID := range []string{f.teacherID, f.gradedID, f.otherID} {
		f.devices[userID] = qInsertBackendSession(t, repo, userID)
		f.conns[userID] = f.connectDevice(t, userID, f.devices[userID])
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

// archive applies the same state change as DELETE /circles/{id}.
func (f *membershipDeliveryFixture) archive(t *testing.T, circleID string) {
	t.Helper()
	f.setArchived(t, circleID, true)
}

func (f *membershipDeliveryFixture) setArchived(t *testing.T, circleID string, archived bool) {
	t.Helper()
	tag, err := f.repo.pool.Exec(context.Background(),
		`UPDATE circles SET is_archived = $2, updated_at = NOW() WHERE id = $1::uuid`, circleID, archived)
	if err != nil || tag.RowsAffected() != 1 {
		t.Fatalf("set circle archived: rows=%d err=%v", tag.RowsAffected(), err)
	}
}

// logOut revokes the device session exactly as DELETE /auth/session does.
func (f *membershipDeliveryFixture) logOut(t *testing.T, userID string) {
	t.Helper()
	if err := auth.NewSessionRepository(f.repo.pool).Revoke(context.Background(), f.devices[userID], time.Now().UTC()); err != nil {
		t.Fatalf("log out: %v", err)
	}
}

// enableHandCommands wires the hub to the real session hand commands.
func (f *membershipDeliveryFixture) enableHandCommands(t *testing.T) {
	t.Helper()
	service, err := sessions.NewServiceWithRoomKey(sessions.NewSessionRepository(f.repo.pool), nil, studentRoleReader{}, []byte("delivery-room-key-0123456789012345"))
	if err != nil {
		t.Fatalf("create session service: %v", err)
	}
	f.hub.SetSessionCommandHandler(service.HandleRealtimeCommand, f.projector.AuthorizeSessionRecipients)
}

func (f *membershipDeliveryFixture) raiseHand(t *testing.T, userID string) {
	t.Helper()
	if err := f.conns[userID].WriteJSON(map[string]any{"type": "cmd.raise_hand", "payload": map[string]any{"session_id": f.sessionID}}); err != nil {
		t.Fatalf("raise hand: %v", err)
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
func (f *membershipDeliveryFixture) teachAnotherCircle(t *testing.T, userID string) string {
	t.Helper()
	var circleID string
	if err := f.repo.pool.QueryRow(context.Background(), `
		INSERT INTO circles (name, teacher_id, invite_code)
		VALUES ('Other Circle', $1::uuid, 'HLQ-QREPO2') RETURNING id::text`, userID).Scan(&circleID); err != nil {
		t.Fatalf("seed other circle: %v", err)
	}
	qSeedMember(t, f.repo, circleID, userID, "teacher", time.Now().UTC())
	return circleID
}

func (f *membershipDeliveryFixture) deleteUser(t *testing.T, userID string) {
	t.Helper()
	tag, err := f.repo.pool.Exec(context.Background(), `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, userID)
	if err != nil || tag.RowsAffected() != 1 {
		t.Fatalf("delete user: rows=%d err=%v", tag.RowsAffected(), err)
	}
}

// receivedTypes returns the event types queued for userID, in order.
func (f *membershipDeliveryFixture) receivedTypes(t *testing.T, userID string) []string {
	t.Helper()
	return f.receivedOn(t, userID, f.conns[userID])
}

// receivedOn returns the event types queued on one connection of userID. A
// marker sent last on the same FIFO connection bounds the read without a timeout.
func (f *membershipDeliveryFixture) receivedOn(t *testing.T, userID string, conn *websocket.Conn) []string {
	t.Helper()
	const marker = "test.marker"
	if err := f.hub.BroadcastAuthorized(context.Background(), f.topic, realtime.AuthorizedDelivery{
		Payload: map[string]any{"type": marker},
		Authorize: func(_ context.Context, connection realtime.ConnectionIdentity) (bool, error) {
			return connection.UserID == userID, nil
		},
	}); err != nil {
		t.Fatalf("send marker: %v", err)
	}
	var types []string
	for {
		eventType, _ := outboxRealtimeRead(t, conn)["type"].(string)
		if eventType == marker {
			return types
		}
		types = append(types, eventType)
	}
}

// receivedBeforePong returns the event types userID received before the reply to
// a ping sent now. The hub handles one connection's messages in order, so every
// earlier command of that user has been fully processed when it returns.
func (f *membershipDeliveryFixture) receivedBeforePong(t *testing.T, userID string) []string {
	t.Helper()
	if err := f.conns[userID].WriteJSON(map[string]any{"type": "ping"}); err != nil {
		t.Fatalf("ping: %v", err)
	}
	var types []string
	for {
		eventType, _ := outboxRealtimeRead(t, f.conns[userID])["type"].(string)
		if eventType == "pong" {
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

// gradeIntent completes the graded student's turn and returns the push intent the
// dispatcher would claim for it.
func (f *membershipDeliveryFixture) gradeIntent(t *testing.T) notifications.DispatchIntent {
	t.Helper()
	ctx := context.Background()
	turns := NewTurnService(f.repo)
	advanced, err := turns.Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatalf("advance: %v", err)
	}
	if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1, f.teacherID); err != nil {
		t.Fatalf("start: %v", err)
	}
	grade := GradeGood
	if _, err := turns.Complete(ctx, *advanced.SelectedEntryID, 2, f.teacherID, &grade, nil, nil); err != nil {
		t.Fatalf("complete: %v", err)
	}
	progressID, err := f.repo.ProgressIDForEntry(ctx, *advanced.SelectedEntryID)
	if err != nil {
		t.Fatal(err)
	}
	return notifications.DispatchIntent{
		UserID: uuid.MustParse(f.gradedID), Type: notifications.EventGradePosted,
		SourceRef: notifications.SourceRef{Type: notifications.SourceRecitation, ID: progressID},
	}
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
			if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1, f.teacherID); err != nil {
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

// A device that logged out, or whose backend session expired or no longer
// exists, must stop receiving queue events while its socket is still open. The
// same user's other device keeps receiving them.
func TestRealtimeOutboxProjector_QueueEventsRequireActiveBackendSession(t *testing.T) {
	for _, tc := range []struct{ name, change string }{
		{"logged out", `UPDATE user_sessions SET revoked_at = NOW() WHERE session_id = $1::uuid`},
		{"expired", `UPDATE user_sessions SET expires_at = NOW() - INTERVAL '1 second' WHERE session_id = $1::uuid`},
		{"deleted", `DELETE FROM user_sessions WHERE session_id = $1::uuid`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx := context.Background()
			f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
			otherDevice := f.connectDevice(t, f.gradedID, qInsertBackendSession(t, f.repo, f.gradedID))
			event := f.gradeEvent(t)
			tag, err := f.repo.pool.Exec(ctx, tc.change, f.devices[f.gradedID])
			if err != nil || tag.RowsAffected() != 1 {
				t.Fatalf("change backend session: rows=%d err=%v", tag.RowsAffected(), err)
			}
			if err := f.projector.ProjectAndDeliver(ctx, event); err != nil {
				t.Fatalf("deliver: %v", err)
			}
			f.assertReceived(t, map[string][]string{f.teacherID: {event.EventType}, f.gradedID: nil})
			if got := f.receivedOn(t, f.gradedID, otherDevice); len(got) != 1 || got[0] != event.EventType {
				t.Fatalf("active device received %v, want %s", got, event.EventType)
			}
		})
	}
}

// A connection whose ticket names another user's backend session, or none, has
// no active session of its own and receives nothing.
func TestRealtimeOutboxProjector_QueueEventsRequireOwnBackendSession(t *testing.T) {
	f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
	foreign := f.connectDevice(t, f.gradedID, f.devices[f.teacherID])
	missing := f.connectDevice(t, f.gradedID, "")
	if err := f.projector.ProjectAndDeliver(context.Background(), f.gradeEvent(t)); err != nil {
		t.Fatalf("deliver: %v", err)
	}
	for name, conn := range map[string]*websocket.Conn{"foreign": foreign, "missing": missing} {
		if got := f.receivedOn(t, f.gradedID, conn); len(got) != 0 {
			t.Fatalf("%s backend session received %v, want nothing", name, got)
		}
	}
}

// A grade visibility change that commits while a delivery is waiting to read
// its audience must decide that delivery; an earlier policy read must not.
func TestRealtimeOutboxProjector_GradeUsesVisibilityCurrentAtDelivery(t *testing.T) {
	f := newMembershipDeliveryFixture(t, GradeVisibilityAllParticipants)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	event := f.gradeEvent(t)
	tx, err := f.repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	// The audience read needs circle_members; the policy read does not.
	if _, err := tx.Exec(ctx, `LOCK TABLE circle_members IN ACCESS EXCLUSIVE MODE`); err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Exec(ctx, `UPDATE sessions SET queue_grade_visibility = $2 WHERE id = $1::uuid`,
		f.sessionID, string(GradeVisibilityManagersAndStudent)); err != nil {
		t.Fatal(err)
	}
	delivered := make(chan error, 1)
	go func() { delivered <- f.projector.ProjectAndDeliver(ctx, event) }()
	for waiting := false; !waiting; time.Sleep(10 * time.Millisecond) {
		if err := f.repo.pool.QueryRow(ctx,
			`SELECT EXISTS (SELECT 1 FROM pg_locks WHERE NOT granted AND relation = 'circle_members'::regclass)`).Scan(&waiting); err != nil {
			t.Fatalf("wait for the audience read: %v", err)
		}
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-delivered; err != nil {
		t.Fatalf("deliver: %v", err)
	}
	f.assertReceived(t, map[string][]string{f.teacherID: {event.EventType}, f.gradedID: {event.EventType}, f.otherID: nil})
}

// queue.state is sent on subscribe; its own check must also refuse a student
// removed from the session, and keep serving one who only disconnected.
func TestRealtimeOutboxProjector_QueueStateRefusesStudentRemovedFromSession(t *testing.T) {
	ctx := context.Background()
	f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
	f.removeFromSession(t, f.gradedID)
	f.disconnect(t, f.otherID)
	if state, err := f.projector.QueueState(ctx, f.gradedID, f.sessionID); err == nil {
		t.Fatalf("removed student got queue state %v, want an error", state)
	}
	if state, err := f.projector.QueueState(ctx, f.otherID, f.sessionID); err != nil || state == nil {
		t.Fatalf("disconnected student queue state = %v, err=%v", state, err)
	}
}

// Hand events use the same audience as queue events: current members who were
// not removed from the session, on devices that are still signed in.
func TestHandEventsRequireCurrentAccess(t *testing.T) {
	const raised = "session.hand_raised"
	for _, tc := range []struct {
		name   string
		change func(*testing.T, *membershipDeliveryFixture)
		graded []string
	}{
		{"removed from the circle", func(t *testing.T, f *membershipDeliveryFixture) { f.removeMember(t, f.gradedID) }, nil},
		{"removed from the session", func(t *testing.T, f *membershipDeliveryFixture) { f.removeFromSession(t, f.gradedID) }, nil},
		{"logged out", func(t *testing.T, f *membershipDeliveryFixture) { f.logOut(t, f.gradedID) }, nil},
		{"disconnected only", func(t *testing.T, f *membershipDeliveryFixture) { f.disconnect(t, f.gradedID) }, []string{raised}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
			f.enableHandCommands(t)
			tc.change(t, f)
			f.raiseHand(t, f.otherID)
			// Read the sender first: it proves the command was processed.
			if got := outboxRealtimeRead(t, f.conns[f.otherID])["type"]; got != raised {
				t.Fatalf("sender received %v, want %s", got, raised)
			}
			f.assertReceived(t, map[string][]string{f.teacherID: {raised}, f.gradedID: tc.graded, f.otherID: nil})
		})
	}
}

// Archiving a circle stops its live queue and hand events on sockets that are
// already open, for managers and students alike. Archiving another circle of the
// same members changes nothing.
func TestLiveEventsStopWhenCircleIsArchived(t *testing.T) {
	const raised = "session.hand_raised"
	for _, tc := range []struct {
		name     string
		archive  func(*testing.T, *membershipDeliveryFixture) string
		wantLive bool
	}{
		{"this circle", func(_ *testing.T, f *membershipDeliveryFixture) string { return f.circleID }, false},
		{"another circle", func(t *testing.T, f *membershipDeliveryFixture) string {
			otherCircle := f.teachAnotherCircle(t, f.teacherID)
			for _, userID := range []string{f.gradedID, f.otherID} {
				qSeedMember(t, f.repo, otherCircle, userID, "student", time.Now().UTC())
			}
			return otherCircle
		}, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx := context.Background()
			f := newMembershipDeliveryFixture(t, GradeVisibilityAllParticipants)
			f.enableHandCommands(t)
			if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
				t.Fatalf("advance: %v", err)
			}
			events, err := f.repo.ClaimDueOutboxEvents(ctx, 10)
			if err != nil || len(events) != 1 {
				t.Fatalf("claim outbox events: got %d, err=%v, want 1", len(events), err)
			}
			f.archive(t, tc.archive(t, f))

			if err := f.projector.ProjectAndDeliver(ctx, events[0]); err != nil {
				t.Fatalf("deliver: %v", err)
			}
			f.raiseHand(t, f.otherID)
			gotSender := f.receivedBeforePong(t, f.otherID)
			var wantSender, wantOthers []string
			if tc.wantLive {
				wantSender = []string{realtime.EventQueueAdvanced, realtime.EventQueueNextSoon, raised}
				wantOthers = []string{realtime.EventQueueAdvanced, raised}
			}
			if !slices.Equal(gotSender, wantSender) {
				t.Fatalf("sender received %v, want %v", gotSender, wantSender)
			}
			f.assertReceived(t, map[string][]string{f.teacherID: wantOthers, f.gradedID: wantOthers})
		})
	}
}

// A failed access lookup is reported to the sender instead of silently dropping
// the event, and repeating the command delivers it once.
func TestHandEventAccessLookupFailureCanBeRetried(t *testing.T) {
	const raised = "session.hand_raised"
	f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
	f.enableHandCommands(t)
	rename := func(from, to string) {
		t.Helper()
		if _, err := f.repo.pool.Exec(context.Background(), "ALTER TABLE "+from+" RENAME TO "+to); err != nil {
			t.Fatal(err)
		}
	}
	rename("user_sessions", "user_sessions_unavailable")
	f.raiseHand(t, f.otherID)
	if got := outboxRealtimeRead(t, f.conns[f.otherID])["type"]; got != "error" {
		t.Fatalf("sender received %v, want error", got)
	}
	f.assertReceived(t, map[string][]string{f.teacherID: nil, f.gradedID: nil, f.otherID: nil})

	rename("user_sessions_unavailable", "user_sessions")
	f.raiseHand(t, f.otherID)
	if got := outboxRealtimeRead(t, f.conns[f.otherID])["type"]; got != raised {
		t.Fatalf("sender received %v, want %s", got, raised)
	}
	f.assertReceived(t, map[string][]string{f.teacherID: {raised}, f.gradedID: {raised}, f.otherID: nil})
}

// The push recheck for "your turn" and "next soon" must refuse a student removed
// from the session, but not one who lost the connection or was removed from
// another session. Archiving the circle refuses everyone.
func TestPromptOccurrenceEligibleRequiresCurrentAccess(t *testing.T) {
	ctx := context.Background()
	f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
	turns := NewTurnService(f.repo)
	advanced, err := turns.Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatalf("advance: %v", err)
	}
	if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1, f.teacherID); err != nil {
		t.Fatalf("start: %v", err)
	}
	assertEligible := func(step, userID, kind string, want bool) {
		t.Helper()
		var id string
		if err := f.repo.pool.QueryRow(ctx, `SELECT projected_event_id::text FROM queue_prompt_occurrence_index
			WHERE recipient_id = $1::uuid AND prompt_type = $2 AND invalidated_at IS NULL`, userID, kind).Scan(&id); err != nil {
			t.Fatalf("%s: find %s: %v", step, kind, err)
		}
		if got, err := f.repo.PromptOccurrenceEligible(ctx, id, userID, f.sessionID, kind); err != nil || got != want {
			t.Fatalf("%s: %s eligible = %v, err=%v, want %v", step, kind, got, err, want)
		}
	}
	prompts := map[string]string{f.gradedID: realtime.EventQueueYourTurn, f.otherID: realtime.EventQueueNextSoon}
	for userID, kind := range prompts {
		f.disconnect(t, userID)
		f.removedFromEarlierSession(t, userID)
		assertEligible("disconnected and removed from another session", userID, kind, true)
	}
	f.setArchived(t, f.circleID, true)
	for userID, kind := range prompts {
		assertEligible("archived circle", userID, kind, false)
	}
	f.setArchived(t, f.circleID, false)
	for userID, kind := range prompts {
		f.removeFromSession(t, userID)
		assertEligible("removed from this session", userID, kind, false)
	}
}

// The grade push recheck follows the same access rule as live grade events, and
// only ever allows the graded student.
func TestGradeNotificationEligibleRequiresCurrentAccess(t *testing.T) {
	for _, tc := range []struct {
		name   string
		change func(*testing.T, *membershipDeliveryFixture)
		want   bool
	}{
		{"removed from the circle", func(t *testing.T, f *membershipDeliveryFixture) { f.removeMember(t, f.gradedID) }, false},
		{"removed from the session", func(t *testing.T, f *membershipDeliveryFixture) { f.removeFromSession(t, f.gradedID) }, false},
		{"removed from the circle, member of another", func(t *testing.T, f *membershipDeliveryFixture) {
			f.teachAnotherCircle(t, f.gradedID)
			f.removeMember(t, f.gradedID)
		}, false},
		{"deleted account", func(t *testing.T, f *membershipDeliveryFixture) { f.deleteUser(t, f.gradedID) }, false},
		{"archived circle", func(t *testing.T, f *membershipDeliveryFixture) { f.archive(t, f.circleID) }, false},
		{"disconnected, removed from another session, session ended", func(t *testing.T, f *membershipDeliveryFixture) {
			f.disconnect(t, f.gradedID)
			f.removedFromEarlierSession(t, f.gradedID)
			if _, err := f.repo.pool.Exec(context.Background(), `UPDATE sessions SET status = 'ended', actual_end = NOW() WHERE id = $1::uuid`, f.sessionID); err != nil {
				t.Fatalf("end session: %v", err)
			}
		}, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
			intent := f.gradeIntent(t)
			tc.change(t, f)
			got, err := f.repo.GradeNotificationEligible(context.Background(), intent)
			if err != nil || got != tc.want {
				t.Fatalf("eligible = %v, err=%v, want %v", got, err, tc.want)
			}
		})
	}

	t.Run("another recipient or source", func(t *testing.T) {
		f := newMembershipDeliveryFixture(t, GradeVisibilityAllParticipants)
		intent := f.gradeIntent(t)
		other := intent
		other.UserID = uuid.MustParse(f.otherID)
		wrongSource := intent
		wrongSource.SourceRef.Type = notifications.SourceSession
		for _, denied := range []notifications.DispatchIntent{other, wrongSource} {
			if got, err := f.repo.GradeNotificationEligible(context.Background(), denied); err != nil || got {
				t.Fatalf("eligible = %v, err=%v, want false", got, err)
			}
		}
	})

	t.Run("failed lookup is an error", func(t *testing.T) {
		f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
		intent := f.gradeIntent(t)
		canceled, cancel := context.WithCancel(context.Background())
		cancel()
		if got, err := f.repo.GradeNotificationEligible(canceled, intent); err == nil || got {
			t.Fatalf("eligible = %v, err=%v, want an error", got, err)
		}
	})
}

// A declined opt-out changes no entry, so its own event tells the student and
// the managers, and nobody else.
func TestRealtimeOutboxProjector_DeclinedOptOutReachesStudentAndManagers(t *testing.T) {
	f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
	ctx := context.Background()
	service := NewOptOutService(f.repo)
	if _, err := f.repo.pool.Exec(ctx, `UPDATE sessions SET queue_opt_out_policy = 'approval_required' WHERE id = $1::uuid`, f.sessionID); err != nil {
		t.Fatalf("set opt-out policy: %v", err)
	}
	requested, err := service.Request(ctx, f.sessionID, f.gradedID)
	if err != nil {
		t.Fatalf("request opt-out: %v", err)
	}
	if _, err := service.Decide(ctx, requested.Request.ID, f.teacherID, OptOutRequestStatusDeclined, requested.Entry.Version); err != nil {
		t.Fatalf("decline opt-out: %v", err)
	}
	events, err := f.repo.ClaimDueOutboxEvents(ctx, 10)
	if err != nil {
		t.Fatalf("claim outbox events: %v", err)
	}
	for _, event := range events {
		if err := f.projector.ProjectAndDeliver(ctx, event); err != nil {
			t.Fatalf("deliver %s: %v", event.EventType, err)
		}
	}
	f.assertReceived(t, map[string][]string{
		f.teacherID: {realtime.EventQueueOptOutRequested, realtime.EventQueueOptOutDeclined},
		f.gradedID:  {realtime.EventQueueOptOutDeclined},
		f.otherID:   nil,
	})
}

// FR-056: an event about an old turn must not identify a student who was erased
// since. A kept name keeps the ID (FR-055).
func TestRealtimeOutboxProjector_ErasedStudentIsNull(t *testing.T) {
	for _, keepName := range []bool{false, true} {
		t.Run(fmt.Sprintf("name kept %t", keepName), func(t *testing.T) {
			f := newMembershipDeliveryFixture(t, GradeVisibilityManagersAndStudent)
			event := f.gradeEvent(t)
			state, err := f.repo.LoadQueueState(context.Background(), f.round.ID, Viewer{IsManager: true})
			if err != nil {
				t.Fatal(err)
			}
			if _, err := f.repo.pool.Exec(context.Background(), `
				UPDATE users SET deleted_at = NOW(), erase_after = NOW(), erased_at = NOW(), keep_name = $2 WHERE id = $1::uuid`, f.gradedID, keepName); err != nil {
				t.Fatal(err)
			}
			want := any(nil)
			if keepName {
				want = f.gradedID
			}
			for _, eventType := range []string{realtime.EventQueueEntryUpdated, realtime.EventQueueGradeSubmitted, realtime.EventQueueOptOutRequested, realtime.EventQueueOptOutDeclined} {
				event.EventType = eventType
				payload, err := f.projector.eventPayload(context.Background(), event, state, map[string]any{"student_id": f.gradedID})
				if err != nil {
					t.Fatalf("%s: %v", eventType, err)
				}
				if got, present := payload["student_id"]; !present || got != want {
					t.Errorf("%s: student_id = %v (present %t), want %v", eventType, got, present, want)
				}
			}
		})
	}
}
