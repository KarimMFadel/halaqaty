//go:build integration

package integration

import (
	"context"
	"fmt"
	"slices"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	"github.com/google/uuid"
)

// message stores a message and the unread notice that it made for the reader.
// Recipient is empty for a message to the circle's group.
func (h *homeProgress) message(sender, circle, recipient, reader string, sent time.Time) string {
	h.t.Helper()
	id := uuid.NewString()
	h.Exec(`INSERT INTO messages (id, circle_id, dm_recipient_id, sender_id, idempotency_key, message_type, content, sent_at)
		VALUES ($1::uuid, NULLIF($2, '')::uuid, NULLIF($3, '')::uuid, $4::uuid, $1, 'text', 'text', $5)`, id, circle, recipient, sender, sent)
	kind := notifications.EventGroupMessage
	if recipient != "" {
		kind = notifications.EventPrivateMessage
	}
	h.notice(reader, kind, notifications.SourceMessage, id, sent)
	return id
}

func (h *homeProgress) notice(user string, kind notifications.EventType, source notifications.SourceRefType, id string, at time.Time) string {
	h.t.Helper()
	notice := uuid.NewString()
	h.Exec(`INSERT INTO notifications (id, user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, created_at, push_expires_at)
		VALUES ($1::uuid, $2::uuid, $3, $1, $4, $5::uuid, 'title', 'body', $6, $6)`, notice, user, kind, source, id, at)
	return notice
}

// planned stores a one-off session in two days.
func (h *homeProgress) planned(circle string, cancelled bool) string {
	h.t.Helper()
	session := uuid.NewString()
	h.Exec(`INSERT INTO sessions (id, circle_id, created_by, status, scheduled_at) SELECT $1::uuid, id, teacher_id, 'scheduled', $3 FROM circles WHERE id = $2::uuid`, session, circle, h.daysAgo(-2))
	h.Exec(`INSERT INTO planned_session_details (session_id, title, start_local_time, end_local_time, duration_minutes, planned_end_at, planning_timezone, cancelled_at, version)
		VALUES ($1::uuid, 'One', '10:00', '11:00', 60, $2, 'UTC', CASE WHEN $3 THEN NOW() END, 1)`, session, h.daysAgo(-2).Add(time.Hour), cancelled)
	return session
}

func (h *homeProgress) conversations(user string) []string {
	h.t.Helper()
	found, err := chat.NewRepository(h.Pool).ListUnreadConversations(context.Background(), user, 10)
	if err != nil {
		h.t.Fatal(err)
	}
	described := []string{}
	for _, c := range found {
		if c.CircleID != nil {
			described = append(described, fmt.Sprintf("group %s %d %s", *c.CircleID, c.Count, c.LatestMessageID))
			continue
		}
		described = append(described, fmt.Sprintf("%s %s %d", *c.SenderName, *c.SenderID, c.Count))
	}
	return described
}

func TestHomeSources_ConversationsAreWhatThePersonMayStillSee(t *testing.T) {
	h := newHomeProgress(t)
	second := h.joined(h.circle, "Second", 300)
	h.Exec(`UPDATE circle_members SET joined_at = $2 WHERE user_id = $1::uuid`, h.teacher, h.daysAgo(300))
	group := func(sender string, days int) string {
		return h.message(sender, h.circle, "", h.student, h.daysAgo(days))
	}
	group(h.teacher, 31)
	group(h.teacher, 5)
	latest := group(second, 3)
	h.Exec(`INSERT INTO message_reads (message_id, user_id) VALUES ($1::uuid, $2::uuid)`, group(second, 2), h.student)
	h.Exec(`UPDATE messages SET deleted_at = NOW() WHERE id = $1::uuid`, group(second, 1))
	h.Exec(`UPDATE notifications SET is_read = TRUE, read_at = NOW() WHERE source_ref_id = $1::uuid`, group(second, 1))
	for range 2 {
		h.message(h.teacher, "", h.student, h.student, h.daysAgo(4))
	}
	inGroup, direct := fmt.Sprintf("group %s 2 %s", h.circle, latest), fmt.Sprintf("Teacher %s 2", h.teacher)
	expect := func(when string, want ...string) {
		t.Helper()
		if got := h.conversations(h.student); !slices.Equal(got, want) {
			t.Errorf("%s: %v, want %v", when, got, want)
		}
	}
	expect("unread", inGroup, direct)
	if got := h.conversations(second); len(got) != 0 {
		t.Errorf("another member sees %v", got)
	}

	h.Exec(`INSERT INTO user_blocks (blocker_user_id, blocked_user_id) VALUES ($1::uuid, $2::uuid)`, h.student, h.teacher)
	expect("after blocking the teacher", fmt.Sprintf("group %s 1 %s", h.circle, latest))
	h.Exec(`DELETE FROM user_blocks`)
	h.Exec(`UPDATE circle_members SET joined_at = $2 WHERE user_id = $1::uuid`, h.student, h.daysAgo(4))
	expect("sent before joining", fmt.Sprintf("group %s 1 %s", h.circle, latest), direct)
	h.Exec(`UPDATE circle_members SET joined_at = $2 WHERE user_id = $1::uuid`, h.student, h.daysAgo(300))
	h.Exec(`UPDATE circles SET is_archived = TRUE`)
	expect("archived circle")
	h.Exec(`UPDATE circles SET is_archived = FALSE`)
	h.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, h.teacher)
	expect("sender with a closed account", inGroup)
	h.Exec(`UPDATE users SET erase_after = NOW(), erased_at = NOW() WHERE id = $1::uuid`, h.teacher)
	expect("erased sender", inGroup)
	h.Leave(h.circle, h.student)
	expect("left circle")
}

func TestHomeSources_UnreadNotices(t *testing.T) {
	h := newHomeProgress(t)
	add := func(kind notifications.EventType, days int) string {
		return h.notice(h.student, kind, notifications.SourceCircle, h.circle, h.daysAgo(days))
	}
	older, newer := add(notifications.EventCircleReopened, 29), add(notifications.EventCircleJoinResolved, 2)
	add(notifications.EventCircleArchived, 31)
	add(notifications.EventSessionReminder, 1)
	h.Exec(`UPDATE notifications SET is_read = TRUE, read_at = NOW() WHERE id = $1::uuid`, add(notifications.EventCircleInvitation, 1))
	h.notice(h.teacher, notifications.EventCircleReopened, notifications.SourceCircle, h.circle, h.daysAgo(1))

	repo := notifications.NewRepository(h.Pool)
	unread := func(limit int) []string {
		t.Helper()
		notices, err := repo.ListUnread(context.Background(), h.student, []notifications.EventType{notifications.EventSessionReminder}, limit)
		if err != nil {
			t.Fatal(err)
		}
		ids := []string{}
		for _, notice := range notices {
			ids = append(ids, notice.ID.String())
		}
		return ids
	}
	if got := unread(5); !slices.Equal(got, []string{newer, older}) {
		t.Errorf("unread = %v, want the two of 30 days, newest first", got)
	}
	if got := unread(1); !slices.Equal(got, []string{newer}) {
		t.Errorf("limited = %v, want the newest", got)
	}
}

func TestHomeSources_JoinRequestsAndMemberships(t *testing.T) {
	h := newHomeProgress(t)
	ask := func(circle, person, state string) {
		h.Exec(`INSERT INTO circle_join_requests (circle_id, requester_user_id, source, state, resolved_at)
			VALUES ($1::uuid, $2::uuid, 'link', $3::text, CASE WHEN $3::text = 'pending' THEN NULL ELSE NOW() END)`, circle, person, state)
	}
	supervised, archived, foreign := h.Circle("Archive", h.User("Owner")), h.Circle("Old", h.teacher), h.Circle("Foreign", h.User("Owner"))
	h.Join(supervised, h.teacher, "supervisor")
	learned := h.Circle("Learned", h.User("Owner"))
	h.Join(learned, h.teacher, "student")
	closed := h.User("Closed")
	for _, circle := range []string{h.circle, supervised, archived, foreign, learned} {
		ask(circle, h.User("Asks"), "pending")
	}
	ask(h.circle, h.User("Asks"), "pending")
	ask(h.circle, h.User("Declined"), "declined")
	ask(h.circle, closed, "pending")
	h.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, closed)
	h.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, archived)

	repo := rbac.NewRepository(h.Pool)
	counts, err := repo.CountStaffJoinRequests(context.Background(), h.teacher)
	if err != nil {
		t.Fatal(err)
	}
	if len(counts) != 2 || counts[h.circle] != 2 || counts[supervised] != 1 {
		t.Errorf("counts = %v, want 2 and 1 in the two active circles they manage", counts)
	}
	memberships, err := repo.ListActiveMemberships(context.Background(), h.teacher)
	if err != nil {
		t.Fatal(err)
	}
	want := []rbac.ActiveMembership{{CircleID: supervised, CircleName: "Archive", Role: "supervisor"}, {CircleID: h.circle, CircleName: "Circle", Role: "teacher"}, {CircleID: learned, CircleName: "Learned", Role: "student"}}
	if !slices.Equal(memberships, want) {
		t.Errorf("memberships = %+v, want %+v", memberships, want)
	}
	h.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, h.teacher)
	if memberships, err := repo.ListActiveMemberships(context.Background(), h.teacher); err != nil || len(memberships) != 0 {
		t.Errorf("closed account's memberships = %+v, %v", memberships, err)
	}
}

func TestHomeSources_ExcusesThatWaitForTheCaller(t *testing.T) {
	h := newHomeProgress(t)
	other := h.Circle("Other", h.User("Owner"))
	h.Join(other, h.teacher, "student")
	ask := func(circle, student, session string, minutes int) string {
		id := uuid.NewString()
		h.Exec(`INSERT INTO attendance_excuse_requests (id, circle_id, student_id, session_id, reason, submitted_at)
			VALUES ($1::uuid, $2::uuid, $3::uuid, $4::uuid, 'reason', $5)`, id, circle, student, session, h.now.Add(-time.Duration(minutes)*time.Minute))
		return id
	}
	future := ask(h.circle, h.student, h.planned(h.circle, false), 1)
	past := ask(h.circle, h.student, h.Session(h.circle, h.daysAgo(1)), 9)
	ask(h.circle, h.student, h.planned(h.circle, true), 1)
	ask(other, h.student, h.planned(other, false), 1)
	own := ask(other, h.teacher, h.planned(other, false), 1)
	decided := ask(h.circle, h.student, h.Session(h.circle, h.daysAgo(2)), 1)
	h.Exec(`INSERT INTO attendance_excuse_decisions (request_id, decision, decided_by, decided_at) VALUES ($1::uuid, 'rejected', $2::uuid, NOW())`, decided, h.teacher)
	h.Exec(`UPDATE attendance_excuse_requests SET status = 'rejected' WHERE id = $1::uuid`, decided)

	repo := attendance.NewExcuseRepository(h.Pool)
	waiting := func() []string {
		t.Helper()
		requests, err := repo.ListPendingReviews(context.Background(), h.teacher, []string{h.circle, other})
		if err != nil {
			t.Fatal(err)
		}
		ids := []string{}
		for _, request := range requests {
			ids = append(ids, request.ID)
		}
		return ids
	}
	if got := waiting(); !slices.Equal(got, []string{past, future}) {
		t.Fatalf("waiting = %v, want the past and the future session, oldest request first", got)
	}
	h.Exec(`UPDATE circle_members SET role = 'supervisor' WHERE circle_id = $1::uuid AND user_id = $2::uuid`, other, h.teacher)
	if got := waiting(); len(got) != 3 || slices.Contains(got, own) {
		t.Errorf("waiting = %v, want the other circle's request too, never the caller's own", got)
	}
	h.Exec(`UPDATE circles SET is_archived = TRUE`)
	if got := waiting(); len(got) != 0 {
		t.Errorf("archived circles show %v", got)
	}
}

func TestHomeSources_ActiveSessions(t *testing.T) {
	h := newHomeProgress(t)
	other := h.Circle("Other", h.teacher)
	start := func(circle string, minutes int) string {
		id := h.Session(circle, h.now.Add(-time.Duration(minutes)*time.Minute))
		h.Exec(`UPDATE sessions SET status = 'active', actual_end = NULL WHERE id = $1::uuid`, id)
		return id
	}
	h.Session(h.circle, h.daysAgo(1))
	later, earlier := start(h.circle, 5), start(other, 20)
	repo := sessions.NewSessionRepository(h.Pool)
	active := func(circles ...string) []string {
		t.Helper()
		found, err := repo.ListActive(context.Background(), circles)
		if err != nil {
			t.Fatal(err)
		}
		ids := []string{}
		for _, session := range found {
			ids = append(ids, session.ID)
		}
		return ids
	}
	if got := active(h.circle, other); !slices.Equal(got, []string{earlier, later}) {
		t.Errorf("active = %v, want both, earliest first", got)
	}
	if got := active(h.circle); !slices.Equal(got, []string{later}) {
		t.Errorf("active in one circle = %v", got)
	}
}
