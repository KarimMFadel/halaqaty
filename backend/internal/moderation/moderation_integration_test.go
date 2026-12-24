//go:build integration

package moderation_test

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/moderation"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

const why = "Insulting messages in the circle chat"

// fixture is a circle with an owner, a teacher, and two students. app staff are
// staff and staff2.
type fixture struct {
	*testsupport.ProgressFixture
	t        *testing.T
	accounts *auth.SessionRepository
	safety   *chat.SafetyService
	service  *moderation.Service
	ended    *endedCircles

	staff, staff2, owner, teacher, student, reporter, circle string
}

type endedCircles struct {
	mu  sync.Mutex
	ids []string
}

func (e *endedCircles) EndCircleSession(_ context.Context, circleID string) error {
	e.mu.Lock()
	defer e.mu.Unlock()
	e.ids = append(e.ids, circleID)
	return nil
}

func newFixture(t *testing.T) *fixture {
	t.Helper()
	f := &fixture{ProgressFixture: testsupport.NewProgressFixture(t), t: t, ended: &endedCircles{}}
	chats := chat.NewRepository(f.Pool)
	f.accounts = auth.NewSessionRepository(f.Pool)
	f.accounts.EnableStaffClosure(notifications.ProjectAccountClosureNotice)
	f.accounts.EnableCircleTakeoverNotices(notifications.ProjectCircleTakeoverAvailable)
	f.accounts.SetChatErasure(chat.EraseMessagesAndUploads)
	f.accounts.SetClosedEmailKey(strings.Repeat("k", 32))
	f.safety = chat.NewSafetyService(chats, nil)
	f.safety.SetStaffNotice(notifications.ProjectReportReceived, nil)
	f.service = moderation.NewService(moderation.Config{
		Pool: f.Pool, Accounts: f.accounts, Messages: chat.NewModerationService(chats, nil), Sessions: f.ended,
		WarningNotice: notifications.ProjectAccountWarning, ReopenedNotice: notifications.ProjectCircleReopenedByStaff,
		Logger: slog.New(slog.DiscardHandler),
	})
	f.staff, f.staff2 = f.User("Staff"), f.User("Staff two")
	f.Exec(`UPDATE users SET is_staff = TRUE WHERE id = ANY($1::uuid[])`, []string{f.staff, f.staff2})
	f.owner, f.teacher = f.User("Owner"), f.User("Teacher")
	f.student, f.reporter = f.User("Student"), f.User("Reporter")
	f.circle = f.Circle("Home", f.owner)
	f.Join(f.circle, f.teacher, "teacher")
	f.Join(f.circle, f.student, "student")
	f.Join(f.circle, f.reporter, "student")
	f.Exec(`UPDATE circle_members SET joined_at = NOW() - INTERVAL '1 year'`)
	return f
}

func (f *fixture) text(sql string, args ...any) string {
	f.t.Helper()
	var value string
	if err := f.Pool.QueryRow(context.Background(), sql, args...).Scan(&value); err != nil {
		f.t.Fatalf("%v\n%s", err, sql)
	}
	return value
}

func (f *fixture) expect(want, sql string, args ...any) {
	f.t.Helper()
	if got := f.text(sql, args...); got != want {
		f.t.Fatalf("got %q, want %q\n%s", got, want, sql)
	}
}

func (f *fixture) message(sender string, sentAt time.Time) string {
	f.t.Helper()
	return f.text(`INSERT INTO messages (circle_id, sender_id, message_type, content, idempotency_key, sent_at)
		VALUES ($1::uuid, $2::uuid, 'text', 'bad words', $3, $4) RETURNING id::text`, f.circle, sender, uuid.NewString(), sentAt)
}

// report reports the message, or the person when messageID is empty.
func (f *fixture) report(reporter, reported, messageID string) uuid.UUID {
	f.t.Helper()
	var err error
	if messageID != "" {
		err = f.safety.ReportMessage(context.Background(), uuid.MustParse(reporter), uuid.MustParse(messageID), chat.ReportReasonHarassment, "please look")
	} else {
		err = f.safety.ReportPerson(context.Background(), uuid.MustParse(reporter), uuid.MustParse(reported), chat.ReportReasonHarassment, "")
	}
	if err != nil {
		f.t.Fatalf("report: %v", err)
	}
	return uuid.MustParse(f.text(`SELECT id::text FROM chat_reports WHERE reporter_user_id = $1::uuid AND reported_user_id = $2::uuid ORDER BY created_at DESC LIMIT 1`, reporter, reported))
}

func (f *fixture) decide(report uuid.UUID, decision moderation.Decision) (moderation.Report, error) {
	return f.service.Decide(context.Background(), uuid.MustParse(f.staff), report, decision)
}

func (f *fixture) mustDecide(report uuid.UUID, decision moderation.Decision) moderation.Report {
	f.t.Helper()
	result, err := f.decide(report, decision)
	if err != nil {
		f.t.Fatalf("decide %+v: %v", decision, err)
	}
	return result
}

func warn() moderation.Decision {
	return moderation.Decision{Decision: "warn", Reason: "harassment", Explanation: why}
}

func closeFor(reason string) moderation.Decision {
	return moderation.Decision{Decision: "close", Reason: reason, Explanation: why}
}

func (f *fixture) closeSeriously(person string) uuid.UUID {
	f.t.Helper()
	f.mustDecide(f.report(f.reporter, person, ""), closeFor("threats"))
	return uuid.MustParse(f.text(`SELECT id::text FROM account_actions WHERE user_id = $1::uuid AND kind = 'closure' AND reversed_at IS NULL`, person))
}

func (f *fixture) signIn(person string, confirm bool) error {
	_, _, err := f.accounts.StartSession(context.Background(), auth.SignIn{
		FirebaseUID: f.text(`SELECT firebase_uid FROM users WHERE id = $1::uuid`, person), AuthTime: time.Now().Add(time.Hour), CancelDeletion: confirm,
		Session: auth.Session{ID: uuid.NewString(), LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)},
	})
	return err
}

// FR-002, FR-003: every app staff member hears of a report, the review page has
// what they need, and staff never see a report about themself.
func TestReports_ReachStaffWithTheFacts(t *testing.T) {
	f := newFixture(t)
	ctx := context.Background()
	id := f.report(f.teacher, f.student, f.message(f.student, time.Now()))
	f.expect("2", `SELECT COUNT(*)::text FROM notifications WHERE type = 'report_received' AND source_ref_id = $1`, id)
	f.expect("0", `SELECT COUNT(*)::text FROM notifications WHERE title || body ILIKE '%student%'`)

	// The teacher removes the student afterwards; the role is still known.
	f.Leave(f.circle, f.student)
	report, err := f.service.OpenReport(ctx, uuid.MustParse(f.staff), id)
	if err != nil {
		t.Fatal(err)
	}
	if *report.ReporterRole != "teacher" || *report.Reporter.DisplayName != "Teacher" || *report.Reported.DisplayName != "Student" ||
		*report.Message.Content != "bad words" || *report.Note != "please look" || !report.CanWarn || report.CanCloseForRepeat {
		t.Fatalf("report = %+v", report)
	}

	f.Join(f.circle, f.staff, "student")
	about := f.report(f.reporter, f.staff, "")
	f.expect("1", `SELECT COUNT(*)::text FROM notifications WHERE type = 'report_received' AND source_ref_id = $1`, about)
	page, err := f.service.ListReports(ctx, uuid.MustParse(f.staff), false, nil, 10)
	if err != nil || len(page.Data) != 1 || page.Data[0].ID != id {
		t.Fatalf("list = %+v (%v), want only the report about the student", page, err)
	}
	if _, err := f.service.OpenReport(ctx, uuid.MustParse(f.staff), about); !errors.Is(err, moderation.ErrNotFound) {
		t.Fatalf("own report: %v", err)
	}
	if _, err := f.decide(about, moderation.Decision{Decision: "dismiss"}); !errors.Is(err, moderation.ErrNotFound) {
		t.Fatalf("own decision: %v", err)
	}
	if _, err := f.service.Decide(ctx, uuid.MustParse(f.staff2), about, closeFor("threats")); !errors.Is(err, auth.ErrStaffAccount) {
		t.Fatalf("closing app staff: %v", err)
	}
	if _, err := f.service.Decide(ctx, uuid.MustParse(f.staff2), about, warn()); !errors.Is(err, auth.ErrStaffAccount) {
		t.Fatalf("warning app staff: %v", err)
	}
}

// FR-004 to FR-006: one decision for each report, and the person sees the warning.
func TestWarning_IsRecordedAndShownToThePerson(t *testing.T) {
	f := newFixture(t)
	ctx := context.Background()
	owner := uuid.MustParse(f.owner)
	id := f.report(f.reporter, f.owner, f.message(f.owner, time.Now()))
	decision := warn()
	decision.RemoveMessage = true
	report := f.mustDecide(id, decision)
	if *report.Outcome != "warned" || len(report.History) != 1 || !report.History[0].Counts || !report.History[0].FromThisReport || !report.Message.Deleted {
		t.Fatalf("report = %+v", report)
	}
	f.expect("1", `SELECT COUNT(*)::text FROM chat_event_outbox WHERE event_type = 'chat.message_deleted'`)
	if _, err := f.decide(id, closeFor("threats")); !errors.Is(err, moderation.ErrReportReviewed) {
		t.Fatalf("second decision: %v", err)
	}
	warnings, err := f.service.ListWarnings(ctx, owner)
	if err != nil || len(warnings) != 1 || warnings[0].Explanation != why || warnings[0].OwnedCircles != 1 || warnings[0].AcknowledgedAt != nil {
		t.Fatalf("warnings = %+v (%v)", warnings, err)
	}
	if days := warnings[0].ExpiresAt.Sub(warnings[0].CreatedAt).Hours() / 24; days < 89.9 || days > 90.1 {
		t.Fatalf("the warning counts %.1f days, want 90", days)
	}
	f.expect("1", `SELECT COUNT(*)::text FROM notifications WHERE type = 'account_warning' AND user_id = $1::uuid`, f.owner)
	if err := f.service.AcknowledgeWarning(ctx, uuid.MustParse(f.student), warnings[0].ID); !errors.Is(err, moderation.ErrNotFound) {
		t.Fatalf("somebody else confirmed the warning: %v", err)
	}
	for range 2 {
		if err := f.service.AcknowledgeWarning(ctx, owner, warnings[0].ID); err != nil {
			t.Fatal(err)
		}
	}
	if warnings, _ = f.service.ListWarnings(ctx, owner); warnings[0].AcknowledgedAt == nil {
		t.Fatal("the confirmation was not stored")
	}
}

func TestDecide_RejectsInvalidInput(t *testing.T) {
	f := newFixture(t)
	id := f.report(f.reporter, f.student, "")
	for name, decision := range map[string]moderation.Decision{
		"unknown decision":    {Decision: "ban", Reason: "spam", Explanation: why},
		"unknown reason":      {Decision: "warn", Reason: "rude", Explanation: why},
		"no reason":           {Decision: "close", Explanation: why},
		"short explanation":   {Decision: "warn", Reason: "spam", Explanation: "   too bad   "},
		"long explanation":    {Decision: "warn", Reason: "spam", Explanation: strings.Repeat("ا", 501)},
		"null character":      {Decision: "warn", Reason: "spam", Explanation: why + "\x00"},
		"dismiss with reason": {Decision: "dismiss", Reason: "spam"},
	} {
		if _, err := f.decide(id, decision); !errors.Is(err, moderation.ErrInvalidDecision) {
			t.Errorf("%s: %v", name, err)
		}
	}
	f.expect("open", `SELECT status FROM chat_reports WHERE id = $1`, id)
}

// FR-007: only a breach after a warning that counts, or a serious reason, closes
// an account.
func TestClosure_NeedsARepeatOrASeriousReason(t *testing.T) {
	for _, tc := range []struct {
		name           string
		warnedDaysAgo  int
		reversed       bool
		messageDaysAgo int
		allowed        bool
	}{
		{"after the warning", 10, false, 1, true},
		{"before the warning", 10, false, 20, false},
		{"warning no longer counts", 100, false, 1, false},
		{"during the warning, reviewed later", 95, false, 10, true},
		{"warning withdrawn", 10, true, 1, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newFixture(t)
			f.mustDecide(f.report(f.reporter, f.student, ""), warn())
			f.Exec(`UPDATE account_actions SET created_at = NOW() - make_interval(days => $1), expires_at = NOW() - make_interval(days => $1) + INTERVAL '90 days'`, tc.warnedDaysAgo)
			if tc.reversed {
				action := uuid.MustParse(f.text(`SELECT id::text FROM account_actions`))
				if err := f.service.Reverse(context.Background(), uuid.MustParse(f.staff), action, "wrong person"); err != nil {
					t.Fatal(err)
				}
			}
			id := f.report(f.teacher, f.student, f.message(f.student, time.Now().AddDate(0, 0, -tc.messageDaysAgo)))
			report, err := f.service.OpenReport(context.Background(), uuid.MustParse(f.staff), id)
			if err != nil || report.CanCloseForRepeat != tc.allowed {
				t.Fatalf("can_close_for_repeat = %t (%v), want %t", report.CanCloseForRepeat, err, tc.allowed)
			}
			_, err = f.decide(id, closeFor("harassment"))
			if tc.allowed != (err == nil) || (!tc.allowed && !errors.Is(err, moderation.ErrClosureNeedsWarning)) {
				t.Fatalf("closure: %v, allowed = %t", err, tc.allowed)
			}
			f.expect(map[bool]string{true: "true", false: "false"}[tc.allowed], `SELECT (deleted_at IS NOT NULL)::text FROM users WHERE id = $1::uuid`, f.student)
			if !tc.allowed {
				f.mustDecide(id, closeFor("child_safety"))
			}
		})
	}
}

// FR-008, FR-009, FR-010, FR-011: closing ends access for good, archives the
// circles, and offers them for takeover.
func TestClosure_EndsAccessAndSettlesCircles(t *testing.T) {
	f := newFixture(t)
	testsupport.DeviceSession(t, f.Pool, f.owner)
	other := f.report(f.teacher, f.owner, "")
	f.Exec(`UPDATE profiles SET preferred_language = 'en' WHERE user_id = $1::uuid`, f.owner)
	f.closeSeriously(f.owner)

	f.expect("0", `SELECT COUNT(*)::text FROM user_sessions WHERE user_id = $1::uuid`, f.owner)
	f.expect("true", `SELECT is_archived::text FROM circles WHERE id = $1::uuid`, f.circle)
	f.expect("closed", `SELECT outcome FROM chat_reports WHERE id = $1`, other)
	f.expect("3", `SELECT COUNT(*)::text FROM notifications WHERE type = 'circle_archived'`)
	f.expect("1", `SELECT COUNT(*)::text FROM notifications WHERE type = 'circle_takeover_available' AND user_id = $1::uuid`, f.teacher)
	if !slices.Equal(f.ended.ids, []string{f.circle}) {
		t.Fatalf("ended live sessions of %v", f.ended.ids)
	}
	for _, confirm := range []bool{false, true} {
		var closed *auth.ClosedByStaffError
		if err := f.signIn(f.owner, confirm); !errors.As(err, &closed) || closed.Reason != "threats" || closed.Explanation != why || closed.Language != "en" {
			t.Fatalf("sign-in, restore=%t: %v", confirm, err)
		}
	}
	uid := f.text(`SELECT firebase_uid FROM users WHERE id = $1::uuid`, f.owner)
	if _, _, err := f.accounts.UpsertUserByFirebaseUID(context.Background(), uid, "new@example.com"); !errors.Is(err, auth.ErrAccountDeleted) {
		t.Fatalf("register: %v", err)
	}
	var closed *auth.ClosedByStaffError
	if err := f.accounts.ClosedAccountAnswer(context.Background(), uid, time.Now().Add(time.Hour)); !errors.As(err, &closed) {
		t.Fatalf("register answer: %v", err)
	}
	if _, err := f.decide(f.reopenedReport(other), closeFor("threats")); !errors.Is(err, auth.ErrAlreadyClosedByStaff) {
		t.Fatalf("closing twice: %v", err)
	}
}

// reopenedReport makes a reviewed report open again, as a report written while
// the closure committed would be.
func (f *fixture) reopenedReport(id uuid.UUID) uuid.UUID {
	f.Exec(`UPDATE chat_reports SET status = 'open', outcome = NULL, reviewed_by = NULL, reviewed_at = NULL WHERE id = $1`, id)
	return id
}

// FR-012: a reversal opens the account and the circles it still owns.
func TestReversal_ReopensTheAccountAndItsCircles(t *testing.T) {
	f := newFixture(t)
	ctx, staff := context.Background(), uuid.MustParse(f.staff)
	second := f.Circle("Second", f.owner)
	old := f.Circle("Old", f.owner)
	f.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, old)
	action := f.closeSeriously(f.owner)
	f.Exec(`UPDATE circles SET teacher_id = $2::uuid, is_archived = FALSE WHERE id = $1::uuid`, second, f.teacher)

	if err := f.service.Reverse(ctx, staff, action, "x"); !errors.Is(err, moderation.ErrInvalidDecision) {
		t.Fatalf("short note: %v", err)
	}
	if err := f.service.Reverse(ctx, staff, action, "the picture was not theirs"); err != nil {
		t.Fatal(err)
	}
	if err := f.signIn(f.owner, false); err != nil {
		t.Fatalf("sign-in after the reversal: %v", err)
	}
	f.expect("false", `SELECT is_archived::text FROM circles WHERE id = $1::uuid`, f.circle)
	f.expect("true", `SELECT is_archived::text FROM circles WHERE id = $1::uuid`, old)
	f.expect(f.teacher, `SELECT teacher_id::text FROM circles WHERE id = $1::uuid`, second)
	f.expect("3", `SELECT COUNT(*)::text FROM notifications WHERE type = 'circle_reopened'`)
	if err := f.service.Reverse(ctx, staff, action, "again please"); !errors.Is(err, moderation.ErrNotReversible) {
		t.Fatalf("second reversal: %v", err)
	}
	f.closeSeriously(f.owner)
}

// B1 of the attack review: with an owner who still leaves, an open circle could
// never be taken over.
func TestReversal_KeepsCirclesArchivedWhileTheOwnerIsLeaving(t *testing.T) {
	f := newFixture(t)
	ctx := context.Background()
	action := f.closeSeriously(f.owner)
	if _, _, err := f.accounts.RequestErasureWhileClosed(ctx, f.text(`SELECT firebase_uid FROM users WHERE id = $1::uuid`, f.owner)); err != nil {
		t.Fatal(err)
	}
	if err := f.service.Reverse(ctx, uuid.MustParse(f.staff), action, "wrong person"); err != nil {
		t.Fatal(err)
	}
	f.expect("true", `SELECT is_archived::text FROM circles WHERE id = $1::uuid`, f.circle)
	f.expect("0", `SELECT COUNT(*)::text FROM notifications WHERE type = 'circle_reopened'`)
	var pending *auth.PendingDeletionError
	if err := f.signIn(f.owner, false); !errors.As(err, &pending) {
		t.Fatalf("sign-in: %v, want the ordinary wait", err)
	}
}

// FR-015: a closure can remove every reported message, a later report can still
// remove one, and a reversal gives the other reports back to staff.
func TestRemovingMessages_OfAClosedPerson(t *testing.T) {
	f := newFixture(t)
	now := time.Now()
	first, second, later := f.message(f.student, now), f.message(f.student, now), f.message(f.student, now)
	decided, other := f.report(f.reporter, f.student, first), f.report(f.reporter, f.student, second)
	decision := closeFor("sexual_content")
	decision.RemoveMessage = true
	f.mustDecide(decided, decision)
	f.expect("2", `SELECT COUNT(*)::text FROM messages WHERE deleted_at IS NOT NULL`)

	late := f.report(f.reporter, f.student, later)
	if report := f.mustDecide(late, moderation.Decision{Decision: "remove"}); *report.Outcome != "removed" || !report.Message.Deleted {
		t.Fatalf("late report = %+v", report)
	}
	// A decided report keeps its decision when its message is removed later.
	last := f.report(f.reporter, f.student, f.message(f.student, now))
	f.mustDecide(last, moderation.Decision{Decision: "dismiss"})
	if report := f.mustDecide(last, moderation.Decision{Decision: "remove"}); *report.Outcome != "dismissed" || !report.Message.Deleted {
		t.Fatalf("decided report = %+v", report)
	}
	action := uuid.MustParse(f.text(`SELECT id::text FROM account_actions`))
	if err := f.service.Reverse(context.Background(), uuid.MustParse(f.staff), action, "wrong person"); err != nil {
		t.Fatal(err)
	}
	f.expect("open", `SELECT status FROM chat_reports WHERE id = $1`, other)
	f.expect("closed", `SELECT outcome FROM chat_reports WHERE id = $1`, decided)
	f.expect("removed", `SELECT outcome FROM chat_reports WHERE id = $1`, late)
	if _, err := f.decide(f.report(f.reporter, f.student, ""), moderation.Decision{Decision: "remove"}); !errors.Is(err, moderation.ErrInvalidDecision) {
		t.Fatalf("remove without a message: %v", err)
	}
}

// A sign-in that races a closure leaves no session behind.
func TestClosure_RacingSignInsLeaveNoSession(t *testing.T) {
	f := newFixture(t)
	report := f.report(f.reporter, f.student, "")
	var wg sync.WaitGroup
	for range 6 {
		wg.Go(func() { _ = f.signIn(f.student, false) })
	}
	f.mustDecide(report, closeFor("threats"))
	wg.Wait()
	f.expect("0", `SELECT COUNT(*)::text FROM user_sessions WHERE user_id = $1::uuid`, f.student)
}

// A person who paused the account, or asked for deletion, before the closure
// returns to that state when it is reversed.
func TestClosure_KeepsAnEarlierClosureAndItsDate(t *testing.T) {
	for _, state := range []string{`deleted_at = NOW() - INTERVAL '2 days'`,
		`deleted_at = NOW() - INTERVAL '2 days', erase_after = NOW() + INTERVAL '28 days'`} {
		f := newFixture(t)
		id := f.report(f.reporter, f.student, "")
		f.Exec(`UPDATE users SET `+state+` WHERE id = $1::uuid`, f.student)
		before := f.text(`SELECT concat(deleted_at, erase_after) FROM users WHERE id = $1::uuid`, f.student)
		f.mustDecide(id, closeFor("threats"))
		var closed *auth.ClosedByStaffError
		if err := f.signIn(f.student, true); !errors.As(err, &closed) {
			t.Fatalf("sign-in: %v", err)
		}
		action := uuid.MustParse(f.text(`SELECT id::text FROM account_actions`))
		if err := f.service.Reverse(context.Background(), uuid.MustParse(f.staff), action, "wrong person"); err != nil {
			t.Fatal(err)
		}
		f.expect(before, `SELECT concat(deleted_at, erase_after) FROM users WHERE id = $1::uuid`, f.student)
	}
}

// FR-013, FR-014: a closed person starts the wait, stays closed, and leaves only
// a fingerprint that stops the email for one year.
func TestClosedPerson_DeletionAndEmailFingerprint(t *testing.T) {
	f := newFixture(t)
	ctx := context.Background()
	uid := f.text(`SELECT firebase_uid FROM users WHERE id = $1::uuid`, f.student)
	email := f.text(`SELECT email FROM users WHERE id = $1::uuid`, f.student)
	if _, _, err := f.accounts.RequestErasureWhileClosed(ctx, uid); !errors.Is(err, auth.ErrNotClosedByStaff) {
		t.Fatalf("open account: %v", err)
	}
	action := f.closeSeriously(f.student)
	_, first, err := f.accounts.RequestErasureWhileClosed(ctx, uid)
	if err != nil || time.Until(first) < 29*24*time.Hour {
		t.Fatalf("erase after %v (%v)", first, err)
	}
	if _, again, err := f.accounts.RequestErasureWhileClosed(ctx, uid); err != nil || !again.Equal(first) {
		t.Fatalf("a repeat moved the date to %v (%v)", again, err)
	}
	var closed *auth.ClosedByStaffError
	if err := f.signIn(f.student, true); !errors.As(err, &closed) || closed.EraseAfter == nil {
		t.Fatalf("restore: %v", err)
	}
	f.Exec(`UPDATE users SET erase_after = NOW() - INTERVAL '1 minute' WHERE id = $1::uuid`, f.student)
	if err := f.service.Reverse(ctx, uuid.MustParse(f.staff), action, "too late now"); !errors.Is(err, moderation.ErrNotReversible) {
		t.Fatalf("reversal after the date: %v", err)
	}
	if done, err := f.accounts.EraseAccount(ctx, f.student); err != nil || !done {
		t.Fatalf("erase: %t %v", done, err)
	}
	f.expect("0", `SELECT COUNT(*)::text FROM account_actions`)
	f.expect("0", `SELECT COUNT(*)::text FROM closed_email_fingerprints WHERE encode(fingerprint, 'escape') LIKE '%example%'`)
	if _, _, err := f.accounts.UpsertUserByFirebaseUID(ctx, "other-uid", " "+strings.ToUpper(email)); !errors.As(err, &closed) || closed.Reason != "" {
		t.Fatalf("same email: %v", err)
	}
	f.expect("0", `SELECT COUNT(*)::text FROM users WHERE firebase_uid = 'other-uid'`)
	// The refused person still has a Firebase identity and tries to sign in.
	for signInEmail, refusedByEmail := range map[string]bool{email: true, "someone@example.com": false} {
		_, _, err := f.accounts.StartSession(ctx, auth.SignIn{FirebaseUID: "other-uid", Email: signInEmail, AuthTime: time.Now()})
		if errors.As(err, &closed) != refusedByEmail || (!refusedByEmail && !errors.Is(err, auth.ErrAccountDeleted)) {
			t.Fatalf("sign-in with %s: %v", signInEmail, err)
		}
	}
	if _, _, err := f.accounts.UpsertUserByFirebaseUID(ctx, "third-uid", "someone@example.com"); err != nil {
		t.Fatalf("another email: %v", err)
	}
	f.Exec(`UPDATE closed_email_fingerprints SET expires_at = NOW()`)
	if err := f.accounts.DeleteExpiredClosedEmails(ctx); err != nil {
		t.Fatal(err)
	}
	f.expect("0", `SELECT COUNT(*)::text FROM closed_email_fingerprints`)
	if _, _, err := f.accounts.UpsertUserByFirebaseUID(ctx, "other-uid", email); err != nil {
		t.Fatalf("after a year: %v", err)
	}
}

// Erasing an ordinary account keeps no fingerprint.
func TestErasure_KeepsNoFingerprintOfAnOrdinaryAccount(t *testing.T) {
	f := newFixture(t)
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '31 days', erase_after = NOW() - INTERVAL '1 day' WHERE id = $1::uuid`, f.student)
	if done, err := f.accounts.EraseAccount(context.Background(), f.student); err != nil || !done {
		t.Fatalf("erase: %t %v", done, err)
	}
	f.expect("0", `SELECT COUNT(*)::text FROM closed_email_fingerprints`)
}

// Two app staff members decide two reports about one person at once.
func TestDecide_ConcurrentClosuresCloseOnce(t *testing.T) {
	f := newFixture(t)
	reports := []uuid.UUID{f.report(f.reporter, f.owner, ""), f.report(f.teacher, f.owner, "")}
	results := make(chan error, 2)
	for i, staff := range []string{f.staff, f.staff2} {
		go func() {
			_, err := f.service.Decide(context.Background(), uuid.MustParse(staff), reports[i], closeFor("threats"))
			results <- err
		}()
	}
	var succeeded int
	for range 2 {
		err := <-results
		if err == nil {
			succeeded++
		} else if !errors.Is(err, moderation.ErrReportReviewed) && !errors.Is(err, auth.ErrAlreadyClosedByStaff) {
			t.Fatalf("unexpected failure: %v", err)
		}
	}
	if succeeded != 1 {
		t.Fatalf("%d closures succeeded, want 1", succeeded)
	}
	f.expect("1", `SELECT COUNT(*)::text FROM account_actions`)
}

// The list pages both ways without gaps or repeats.
func TestListReports_Pages(t *testing.T) {
	f := newFixture(t)
	handler := moderation.NewHandler(f.service)
	for _, reporter := range []string{f.owner, f.teacher, f.reporter} {
		f.report(reporter, f.student, "")
	}
	list := func(query string) []string {
		var ids []string
		cursor := ""
		for {
			rec := f.call(handler.StaffOnly(handler.ListReports), f.staff, http.MethodGet, "/?limit=2"+query+cursor, "")
			var page moderation.ReportPage
			if rec.Code != http.StatusOK || json.Unmarshal(rec.Body.Bytes(), &page) != nil {
				t.Fatalf("list: %d %s", rec.Code, rec.Body)
			}
			for _, report := range page.Data {
				ids = append(ids, report.ID.String())
			}
			if page.NextCursor == nil {
				return ids
			}
			cursor = "&cursor=" + *page.NextCursor
		}
	}
	open := list("")
	if len(open) != 3 {
		t.Fatalf("open = %v", open)
	}
	for _, id := range open {
		f.mustDecide(uuid.MustParse(id), moderation.Decision{Decision: "dismiss"})
	}
	reviewed := list("&status=reviewed")
	slices.Reverse(reviewed)
	if !slices.Equal(open, reviewed) || len(list("")) != 0 {
		t.Fatalf("open %v, reviewed %v", open, reviewed)
	}
}

func (f *fixture) call(handler http.Handler, person, method, target, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, target, strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: person}))
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	return rec
}

// FR-001: the mark is read on every request.
func TestStaffOnly_RefusesEverybodyElse(t *testing.T) {
	f := newFixture(t)
	handler := moderation.NewHandler(f.service)
	list := handler.StaffOnly(handler.ListReports)
	if rec := f.call(list, f.staff, http.MethodGet, "/", ""); rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"data":[]`) {
		t.Fatalf("app staff: %d %s", rec.Code, rec.Body)
	}
	for _, person := range []string{f.owner, f.student, ""} {
		if rec := f.call(list, person, http.MethodGet, "/", ""); rec.Code != http.StatusForbidden && rec.Code != http.StatusUnauthorized {
			t.Fatalf("%q: %d", person, rec.Code)
		}
	}
	f.Exec(`UPDATE users SET is_staff = FALSE WHERE id = $1::uuid`, f.staff)
	if rec := f.call(list, f.staff, http.MethodGet, "/", ""); rec.Code != http.StatusForbidden {
		t.Fatalf("after the mark was removed: %d", rec.Code)
	}
}
