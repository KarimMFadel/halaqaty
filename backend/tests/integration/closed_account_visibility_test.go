//go:build integration

package integration

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/google/uuid"
)

// closeStudent ends the student's account through the real closing transaction.
func (a *excuseAPI) closeStudent() {
	a.t.Helper()
	if _, err := auth.NewSessionRepository(a.Pool).CloseAccount(context.Background(), a.student, auth.AccountClosure{Kind: auth.ClosureDeletion}); err != nil {
		a.t.Fatalf("close account: %v", err)
	}
}

// New rosters and queue rounds are covered by TestClosedStudent_TakesNoPartInLaterSessions,
// and schedule reminders by the reminder tests in internal/scheduling.
func TestClosedAccount_IsAbsentFromMembersAndSearch(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	circles := rbac.NewService(rbac.NewRepository(a.Pool), nil)
	visible := func() (inMembers, inSearch bool, members int) {
		t.Helper()
		list, err := circles.ListMembers(ctx, a.teacher, a.circle)
		if err != nil {
			t.Fatal(err)
		}
		for _, member := range list {
			inMembers = inMembers || member.UserID == a.student
		}
		found, err := circles.SearchUsers(ctx, "Maryam")
		if err != nil {
			t.Fatal(err)
		}
		return inMembers, len(found) > 0, len(list)
	}
	if inMembers, inSearch, members := visible(); !inMembers || !inSearch || members != 4 {
		t.Fatalf("before closing: members=%t search=%t count=%d", inMembers, inSearch, members)
	}

	a.closeStudent()

	if inMembers, inSearch, members := visible(); inMembers || inSearch || members != 3 {
		t.Fatalf("after closing: members=%t search=%t count=%d, want absent and the other three", inMembers, inSearch, members)
	}
}

func TestClosedAccount_FreesItsPlaceInAFullCircle(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	a.Exec(`UPDATE circles SET max_capacity = 2 WHERE id = $1::uuid`, a.circle)
	circles := rbac.NewService(rbac.NewRepository(a.Pool), nil)
	newcomer, late := a.User("Newcomer"), a.User("Late")
	completeTestProfile(t, a.Pool, newcomer)
	completeTestProfile(t, a.Pool, late)
	if err := circles.AddStudentMember(ctx, a.circle, newcomer); !errors.Is(err, rbac.ErrCircleFull) {
		t.Fatalf("joining a full circle = %v, want %v", err, rbac.ErrCircleFull)
	}

	a.closeStudent()

	if err := circles.AddStudentMember(ctx, a.circle, newcomer); err != nil {
		t.Fatalf("joining after a student closed their account: %v", err)
	}
	if err := circles.AddStudentMember(ctx, a.circle, late); !errors.Is(err, rbac.ErrCircleFull) {
		t.Fatalf("joining again = %v, want %v", err, rbac.ErrCircleFull)
	}
}

func TestClosedAccount_ReceivesNoNotifications(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	groups := chat.NewRepository(a.Pool)
	ended := a.endedSession()
	request := a.submit(sessionTarget(ended))
	a.closeStudent()

	recipients, err := groups.ListNotificationRecipients(ctx, uuid.MustParse(a.circle), uuid.MustParse(a.teacher), time.Now().Add(time.Minute))
	if err != nil {
		t.Fatal(err)
	}
	if len(recipients) != 2 {
		t.Fatalf("group message recipients = %v, want the supervisor and the classmate", recipients)
	}
	for _, recipient := range recipients {
		if recipient.String() == a.student {
			t.Fatal("the closed account is a group message recipient")
		}
	}
	before := a.count(`SELECT count(*) FROM notifications WHERE user_id = $1::uuid`, a.student)
	a.startAdHoc()
	a.decide(a.read(a.teacher, request.ID), "approved")
	if after := a.count(`SELECT count(*) FROM notifications WHERE user_id = $1::uuid`, a.student); after != before {
		t.Fatalf("the closed account got %d new notifications", after-before)
	}
	eligible, err := a.excuses.NotificationEligible(ctx, notifications.DispatchIntent{Type: notifications.EventExcuseDecided, UserID: uuid.MustParse(a.student),
		SourceRef: notifications.SourceRef{Type: notifications.SourceExcuseRequest, ID: uuid.MustParse(request.ID)}})
	if err != nil || eligible {
		t.Fatalf("push to the closed account: eligible=%t err=%v", eligible, err)
	}
}

func TestClosedAccount_PrivateChatIsReadOnly(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	repo := chat.NewRepository(a.Pool)
	direct := chat.NewDirectService(repo, nil)
	teacher, student := uuid.MustParse(a.teacher), uuid.MustParse(a.student)
	kept, err := direct.SendText(ctx, teacher, student, "Read Al-Mulk", "before-1")
	if err != nil {
		t.Fatal(err)
	}
	removed, err := direct.SendText(ctx, teacher, student, "Wrong chat", "before-2")
	if err != nil {
		t.Fatal(err)
	}

	a.closeStudent()

	if _, err := direct.SendText(ctx, teacher, student, "Are you there?", "after-1"); !errors.Is(err, chat.ErrDMNotEligible) {
		t.Errorf("text to a closed account = %v, want %v", err, chat.ErrDMNotEligible)
	}
	if _, err := direct.ReplyText(ctx, teacher, student, kept.ID, "Reminder", "after-2"); !errors.Is(err, chat.ErrDMNotEligible) {
		t.Errorf("reply to a closed account = %v, want %v", err, chat.ErrDMNotEligible)
	}
	if err := direct.DeleteOwnMessage(ctx, teacher, student, removed.ID); err != nil {
		t.Errorf("deleting an own message: %v", err)
	}
	history, err := direct.History(ctx, teacher, student, nil, 50)
	if err != nil {
		t.Fatalf("the other person lost the conversation: %v", err)
	}
	if len(history) == 0 || !strings.Contains(history[len(history)-1].Content, "Al-Mulk") {
		t.Errorf("history = %+v, want the earlier message", history)
	}
	if _, err := direct.History(ctx, student, teacher, nil, 50); !errors.Is(err, chat.ErrDMNotEligible) {
		t.Errorf("history for the closed account = %v, want %v", err, chat.ErrDMNotEligible)
	}
}

// A send that has passed its first check must still wait for a closure in
// progress, of either person, and then be refused.
func TestClosedAccount_MessageWaitsForAClosureInProgress(t *testing.T) {
	ctx := context.Background()
	for name, tc := range map[string]struct {
		send func(a *excuseAPI) error
		want error
	}{
		"private, recipient closes": {func(a *excuseAPI) error {
			_, err := chat.NewDirectService(chat.NewRepository(a.Pool), nil).SendText(ctx, uuid.MustParse(a.teacher), uuid.MustParse(a.student), "Salam", "racing")
			return err
		}, chat.ErrDMNotEligible},
		"private, sender closes": {func(a *excuseAPI) error {
			_, err := chat.NewDirectService(chat.NewRepository(a.Pool), nil).SendText(ctx, uuid.MustParse(a.student), uuid.MustParse(a.teacher), "Salam", "racing")
			return err
		}, chat.ErrDMNotEligible},
		"group, sender closes": {func(a *excuseAPI) error {
			_, err := chat.NewGroupService(chat.NewRepository(a.Pool), rbac.NewRepository(a.Pool), nil, nil).SendText(ctx, uuid.MustParse(a.student), uuid.MustParse(a.circle), "Salam", "racing")
			return err
		}, chat.ErrCircleNotVisible},
	} {
		t.Run(name, func(t *testing.T) {
			a := newExcuseAPI(t)
			closing, backend := lockRow(t, a.Pool, `SELECT pg_backend_pid() FROM users WHERE id=$1::uuid FOR UPDATE`, a.student)
			sent := make(chan error, 1)
			go func() { sent <- tc.send(a) }()
			a.waiterOn(backend)
			if _, err := closing.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id=$1::uuid`, a.student); err != nil {
				t.Fatal(err)
			}
			if err := closing.Commit(ctx); err != nil {
				t.Fatal(err)
			}
			if err := <-sent; !errors.Is(err, tc.want) {
				t.Errorf("message during a closure = %v, want %v", err, tc.want)
			}
			if got := a.count(`SELECT count(*) FROM messages`); got != 0 {
				t.Errorf("%d messages were stored", got)
			}
		})
	}
}

func TestClosedAccount_HistoryKeepsTheDisplayName(t *testing.T) {
	a := newExcuseAPI(t)
	session := a.endedSession()
	a.closeStudent()
	list := a.get(a.teacher, "/sessions/"+session+"/attendance").Body.String()
	if !strings.Contains(list, "Maryam") {
		t.Fatalf("the attendance history lost the display name: %s", list)
	}
}
