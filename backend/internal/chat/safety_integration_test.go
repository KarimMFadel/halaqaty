//go:build integration

package chat

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
)

// safetyFixture is one active circle with a teacher and two students. The
// students may block each other; the teacher may block or be blocked.
type safetyFixture struct {
	repo     *Repository
	group    *GroupService
	safety   *SafetyService
	circle   uuid.UUID
	teacher  uuid.UUID
	blocker  uuid.UUID
	blocked  uuid.UUID
	outsider uuid.UUID
	joined   time.Time
}

func newSafetyFixture(t *testing.T) safetyFixture {
	t.Helper()
	repo, group := newGroupService(t)
	f := safetyFixture{repo: repo, group: group, safety: NewSafetyService(repo, logging.NewAuditLogger(nil))}
	f.teacher = seedUser(t, repo, "safety-teacher")
	f.blocker = seedUser(t, repo, "safety-blocker")
	f.blocked = seedUser(t, repo, "safety-blocked")
	f.outsider = seedUser(t, repo, "safety-outsider")
	f.circle = seedCircle(t, repo, "Safety Circle", f.teacher)
	f.joined = time.Now().UTC().Add(-time.Hour)
	seedMember(t, repo, f.circle, f.teacher, "teacher", f.joined)
	seedMember(t, repo, f.circle, f.blocker, "student", f.joined)
	seedMember(t, repo, f.circle, f.blocked, "student", f.joined)
	return f
}

// OQ-072: the blocker stops seeing the blocked person's group messages in
// history, search, pins and reply quotes; everybody else still sees them, and
// unblocking brings them back.
func TestSafety_BlockHidesGroupMessagesFromTheBlockerOnly(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	hidden := seedMessage(t, f.repo, f.blocked, &f.circle, nil, f.joined.Add(time.Minute), "رسالة مسيئة")
	seedMessage(t, f.repo, f.teacher, &f.circle, nil, f.joined.Add(2*time.Minute), "درس اليوم")
	if _, err := f.repo.pool.Exec(ctx, `UPDATE messages SET is_pinned = TRUE, pinned_by = $2, pinned_at = NOW() WHERE id = $1`, hidden, f.teacher); err != nil {
		t.Fatalf("pin: %v", err)
	}
	reply, err := f.group.ReplyText(ctx, f.teacher, f.circle, hidden, "رد المعلم", "safety-reply")
	if err != nil {
		t.Fatalf("teacher reply: %v", err)
	}

	if err := f.safety.Block(ctx, f.blocker, f.blocked); err != nil {
		t.Fatalf("block: %v", err)
	}
	history, err := f.group.History(ctx, f.blocker, f.circle, nil, 50)
	if err != nil {
		t.Fatalf("blocker history: %v", err)
	}
	for _, message := range history {
		if message.SenderID == f.blocked {
			t.Fatalf("blocker history shows the blocked person's message %q", message.Content)
		}
		if message.ID == reply.ID && message.ReplyPreview != nil {
			t.Fatalf("blocker sees a quote of the blocked person's message: %+v", message.ReplyPreview)
		}
	}
	if found, err := f.group.Search(ctx, f.blocker, f.circle, "مسيئة", nil, 20); err != nil || len(found) != 0 {
		t.Fatalf("blocker search = %d, err=%v; want none", len(found), err)
	}
	if pinned, err := f.repo.ListPinnedMessages(ctx, f.circle, f.blocker); err != nil || len(pinned) != 0 {
		t.Fatalf("blocker pins = %d, err=%v; want none", len(pinned), err)
	}
	if _, err := f.group.ReplyText(ctx, f.blocker, f.circle, hidden, "رد", "safety-blocked-reply"); !errors.Is(err, ErrMessageNotVisible) {
		t.Fatalf("blocker reply to a hidden message = %v, want ErrMessageNotVisible", err)
	}

	teacherHistory, err := f.group.History(ctx, f.teacher, f.circle, nil, 50)
	if err != nil || len(teacherHistory) != 3 {
		t.Fatalf("teacher history = %d, err=%v; want all 3", len(teacherHistory), err)
	}
	blockedHistory, err := f.group.History(ctx, f.blocked, f.circle, nil, 50)
	if err != nil || len(blockedHistory) != 3 {
		t.Fatalf("blocked person's history = %d, err=%v; blocking is one way in groups", len(blockedHistory), err)
	}

	if err := f.safety.Unblock(ctx, f.blocker, f.blocked); err != nil {
		t.Fatalf("unblock: %v", err)
	}
	restored, err := f.group.History(ctx, f.blocker, f.circle, nil, 50)
	if err != nil || len(restored) != 3 {
		t.Fatalf("history after unblock = %d, err=%v; want 3", len(restored), err)
	}
}

// OQ-072: direct messages stop both ways, and with them direct uploads,
// media renewal and the live direct events, which all ask the same pair check.
func TestSafety_BlockStopsDirectMessagesBothWays(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	direct := NewDirectService(f.repo, nil)
	sent, err := direct.SendText(ctx, f.teacher, f.blocker, "قبل الحظر", "safety-dm-before")
	if err != nil {
		t.Fatalf("send before block: %v", err)
	}

	if err := f.safety.Block(ctx, f.blocker, f.teacher); err != nil {
		t.Fatalf("block teacher: %v", err)
	}
	for _, pair := range [][2]uuid.UUID{{f.blocker, f.teacher}, {f.teacher, f.blocker}} {
		if _, err := direct.SendText(ctx, pair[0], pair[1], "بعد الحظر", "safety-dm-"+pair[0].String()); !errors.Is(err, ErrDMNotEligible) {
			t.Fatalf("send %s→%s after block = %v, want ErrDMNotEligible", pair[0], pair[1], err)
		}
		if _, err := direct.History(ctx, pair[0], pair[1], nil, 50); !errors.Is(err, ErrDMNotEligible) {
			t.Fatalf("history %s→%s after block = %v, want ErrDMNotEligible", pair[0], pair[1], err)
		}
		if _, ok, err := f.repo.FindQualifyingDMCircle(ctx, pair[0], pair[1]); err != nil || ok {
			t.Fatalf("pair check %s→%s after block = %t, err=%v; uploads and renewal ask it", pair[0], pair[1], ok, err)
		}
	}
	if err := f.repo.WithTx(ctx, func(tx *Tx) error { return tx.LockDirectSend(ctx, f.teacher, f.blocker) }); !errors.Is(err, ErrDMNotEligible) {
		t.Fatalf("locked send check after block = %v, want ErrDMNotEligible", err)
	}
	// A read receipt is a direct-message path too.
	if err := f.repo.WithTx(ctx, func(tx *Tx) error {
		_, err := tx.LockEligibleDirectMessagesForRead(ctx, f.blocker, f.teacher, sent.ID)
		return err
	}); !errors.Is(err, ErrDMNotEligible) {
		t.Fatalf("read receipt after block = %v, want ErrDMNotEligible", err)
	}

	if err := f.safety.Unblock(ctx, f.blocker, f.teacher); err != nil {
		t.Fatalf("unblock: %v", err)
	}
	history, err := direct.History(ctx, f.teacher, f.blocker, nil, 50)
	if err != nil || len(history) != 1 {
		t.Fatalf("history after unblock = %d, err=%v; want 1", len(history), err)
	}
}

// The blocker gets no group or direct notice from the blocked person, at
// creation and again just before the push.
func TestSafety_BlockStopsNoticesFromTheBlockedPerson(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	if err := f.safety.Block(ctx, f.blocker, f.blocked); err != nil {
		t.Fatalf("block: %v", err)
	}
	sent := f.joined.Add(time.Minute)
	recipients, err := f.repo.ListNotificationRecipients(ctx, f.circle, f.blocked, sent)
	if err != nil {
		t.Fatalf("recipients: %v", err)
	}
	for _, recipient := range recipients {
		if recipient == f.blocker {
			t.Fatal("the blocker is listed for a group notice from the blocked person")
		}
	}
	if len(recipients) != 1 || recipients[0] != f.teacher {
		t.Fatalf("recipients = %v, want only the teacher", recipients)
	}

	groupMessage := seedMessage(t, f.repo, f.blocked, &f.circle, nil, sent, "مرحبا")
	eligible, err := f.repo.NotificationEligibilityRecheck(ctx, notifications.DispatchIntent{
		UserID: f.blocker, Type: notifications.EventGroupMessage,
		SourceRef: notifications.SourceRef{Type: notifications.SourceMessage, ID: groupMessage},
	})
	if err != nil || eligible {
		t.Fatalf("group push recheck for the blocker = %t, err=%v; want false", eligible, err)
	}

	if err := f.safety.Unblock(ctx, f.blocker, f.blocked); err != nil {
		t.Fatalf("unblock: %v", err)
	}
	if err := f.safety.Block(ctx, f.teacher, f.blocker); err != nil {
		t.Fatalf("teacher blocks: %v", err)
	}
	directMessage := seedMessage(t, f.repo, f.blocker, nil, &f.teacher, sent, "سلام")
	eligible, err = f.repo.NotificationEligibilityRecheck(ctx, notifications.DispatchIntent{
		UserID: f.teacher, Type: notifications.EventPrivateMessage,
		SourceRef: notifications.SourceRef{Type: notifications.SourceMessage, ID: directMessage},
	})
	if err != nil || eligible {
		t.Fatalf("direct push recheck after block = %t, err=%v; want false", eligible, err)
	}
}

func TestSafety_BlockRulesAndList(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	if err := f.safety.Block(ctx, f.blocker, f.blocker); !errors.Is(err, ErrSafetyTargetNotFound) {
		t.Fatalf("self block = %v, want ErrSafetyTargetNotFound", err)
	}
	if err := f.safety.Block(ctx, f.blocker, f.outsider); !errors.Is(err, ErrSafetyTargetNotFound) {
		t.Fatalf("block outside every shared circle = %v, want ErrSafetyTargetNotFound", err)
	}
	if err := f.safety.Block(ctx, f.blocker, uuid.New()); !errors.Is(err, ErrSafetyTargetNotFound) {
		t.Fatalf("block unknown person = %v, want ErrSafetyTargetNotFound", err)
	}
	for range 2 {
		if err := f.safety.Block(ctx, f.blocker, f.blocked); err != nil {
			t.Fatalf("repeated block must succeed: %v", err)
		}
	}
	blocks, err := f.safety.ListBlocks(ctx, f.blocker)
	if err != nil || len(blocks) != 1 || blocks[0].UserID != f.blocked || blocks[0].BlockedAt.IsZero() || blocks[0].DisplayName == nil {
		t.Fatalf("blocks = %+v, err=%v; want the one blocked person", blocks, err)
	}
	if others, err := f.safety.ListBlocks(ctx, f.blocked); err != nil || len(others) != 0 {
		t.Fatalf("the blocked person's own list = %+v, err=%v; want empty", others, err)
	}

	// A block stays after the person leaves the circle, and can still be undone.
	if _, err := f.repo.pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id = $1 AND user_id = $2`, f.circle, f.blocked); err != nil {
		t.Fatalf("remove: %v", err)
	}
	if err := f.safety.Block(ctx, f.blocker, f.blocked); err != nil {
		t.Fatalf("repeating an existing block after leaving must succeed: %v", err)
	}
	for range 2 {
		if err := f.safety.Unblock(ctx, f.blocker, f.blocked); err != nil {
			t.Fatalf("unblock must succeed and repeat: %v", err)
		}
	}
	if blocks, err := f.safety.ListBlocks(ctx, f.blocker); err != nil || len(blocks) != 0 {
		t.Fatalf("blocks after unblock = %+v, err=%v", blocks, err)
	}
}

// Reports are stored once for staff review, only for what the reporter can
// see, and never about the reporter.
func TestSafety_ReportsAreStoredForVisibleTargetsOnly(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	groupMessage := seedMessage(t, f.repo, f.blocked, &f.circle, nil, f.joined.Add(time.Minute), "رسالة")
	before := seedMessage(t, f.repo, f.blocked, &f.circle, nil, f.joined.Add(-time.Minute), "قبل الانضمام")
	direct := seedMessage(t, f.repo, f.teacher, nil, &f.blocker, f.joined.Add(time.Minute), "خاصة")
	if _, err := f.repo.pool.Exec(ctx, `UPDATE circle_members SET joined_at = $3 WHERE circle_id = $1 AND user_id = $2`, f.circle, f.blocker, f.joined); err != nil {
		t.Fatalf("joined: %v", err)
	}

	for range 2 {
		if err := f.safety.ReportMessage(ctx, f.blocker, groupMessage, ReportReasonHarassment, "  يسب الطلاب  "); err != nil {
			t.Fatalf("report group message: %v", err)
		}
	}
	if err := f.safety.ReportMessage(ctx, f.blocker, direct, ReportReasonSpam, ""); err != nil {
		t.Fatalf("report a received direct message: %v", err)
	}
	if err := f.safety.ReportPerson(ctx, f.blocker, f.blocked, ReportReasonInappropriate, ""); err != nil {
		t.Fatalf("report person: %v", err)
	}
	if err := f.safety.ReportPerson(ctx, f.blocker, f.blocked, ReportReasonOther, "again"); err != nil {
		t.Fatalf("a repeated open person report must succeed: %v", err)
	}

	denied := []struct {
		name string
		err  error
	}{
		{"outsider reports a group message", f.safety.ReportMessage(ctx, f.outsider, groupMessage, ReportReasonSpam, "")},
		{"message from before joining", f.safety.ReportMessage(ctx, f.blocker, before, ReportReasonSpam, "")},
		{"own message", f.safety.ReportMessage(ctx, f.blocked, groupMessage, ReportReasonSpam, "")},
		{"direct message of another pair", f.safety.ReportMessage(ctx, f.blocked, direct, ReportReasonSpam, "")},
		{"unknown message", f.safety.ReportMessage(ctx, f.blocker, uuid.New(), ReportReasonSpam, "")},
		{"person outside every shared circle", f.safety.ReportPerson(ctx, f.blocker, f.outsider, ReportReasonSpam, "")},
		{"self", f.safety.ReportPerson(ctx, f.blocker, f.blocker, ReportReasonSpam, "")},
	}
	for _, tt := range denied {
		if !errors.Is(tt.err, ErrSafetyTargetNotFound) {
			t.Errorf("%s = %v, want ErrSafetyTargetNotFound", tt.name, tt.err)
		}
	}
	if err := f.safety.ReportPerson(ctx, f.blocker, f.blocked, ReportReason("rude"), ""); !errors.Is(err, ErrInvalidReport) {
		t.Fatalf("unknown reason = %v, want ErrInvalidReport", err)
	}
	if err := f.safety.ReportPerson(ctx, f.blocker, f.blocked, ReportReasonOther, "a\x00b"); !errors.Is(err, ErrInvalidReport) {
		t.Fatalf("note with a NUL = %v, want ErrInvalidReport", err)
	}

	var stored int64
	var note *string
	if err := f.repo.pool.QueryRow(ctx, `SELECT COUNT(*) FROM chat_reports`).Scan(&stored); err != nil || stored != 3 {
		t.Fatalf("stored reports = %d, err=%v; want 3", stored, err)
	}
	if err := f.repo.pool.QueryRow(ctx, `SELECT note FROM chat_reports WHERE message_id = $1`, groupMessage).Scan(&note); err != nil || note == nil || *note != "يسب الطلاب" {
		t.Fatalf("stored note = %v, err=%v; want the trimmed note", note, err)
	}
	var reported uuid.UUID
	if err := f.repo.pool.QueryRow(ctx, `SELECT reported_user_id FROM chat_reports WHERE message_id = $1`, direct).Scan(&reported); err != nil || reported != f.teacher {
		t.Fatalf("direct report names %s, err=%v; want the sender", reported, err)
	}

	// A closed account can be neither reported nor blocked, so nothing about
	// it outlives the erasure.
	if _, err := f.repo.pool.Exec(ctx, `UPDATE users SET deleted_at = now() WHERE id = $1`, f.teacher); err != nil {
		t.Fatalf("close teacher: %v", err)
	}
	if err := f.safety.ReportPerson(ctx, f.blocker, f.teacher, ReportReasonSpam, ""); !errors.Is(err, ErrSafetyTargetNotFound) {
		t.Fatalf("report a closed account = %v, want ErrSafetyTargetNotFound", err)
	}
	if err := f.safety.Block(ctx, f.blocker, f.teacher); !errors.Is(err, ErrSafetyTargetNotFound) {
		t.Fatalf("block a closed account = %v, want ErrSafetyTargetNotFound", err)
	}
}

// ADR-042 as amended by OQ-077: erasing a person removes their blocks both
// ways and every report about them. A report they made stays for staff
// without their ID or note.
func TestSafety_ErasureRemovesBlocksAndReportsAndKeepsTheirReportsAnonymous(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	message := seedMessage(t, f.repo, f.blocked, &f.circle, nil, f.joined.Add(time.Minute), "رسالة")
	teacherMessage := seedMessage(t, f.repo, f.teacher, &f.circle, nil, f.joined.Add(2*time.Minute), "رسالة المعلم")
	if err := f.safety.Block(ctx, f.blocker, f.blocked); err != nil {
		t.Fatalf("block: %v", err)
	}
	if err := f.safety.Block(ctx, f.blocked, f.teacher); err != nil {
		t.Fatalf("block back: %v", err)
	}
	if err := f.safety.ReportMessage(ctx, f.blocker, message, ReportReasonSpam, ""); err != nil {
		t.Fatalf("report: %v", err)
	}
	if err := f.safety.ReportPerson(ctx, f.blocked, f.teacher, ReportReasonHarassment, "قال كلامًا مسيئًا"); err != nil {
		t.Fatalf("report back: %v", err)
	}
	if err := f.safety.ReportMessage(ctx, f.blocked, teacherMessage, ReportReasonInappropriate, "ملاحظة"); err != nil {
		t.Fatalf("report a message back: %v", err)
	}
	if err := f.safety.Block(ctx, f.blocker, f.teacher); err != nil {
		t.Fatalf("unrelated block: %v", err)
	}

	tx, err := f.repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if err := EraseMessagesAndUploads(ctx, tx, f.blocked.String()); err != nil {
		t.Fatalf("erase: %v", err)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if n := countRows(t, f.repo, `SELECT COUNT(*) FROM user_blocks WHERE $1 IN (blocker_user_id, blocked_user_id)`, f.blocked); n != 0 {
		t.Fatalf("blocks left for the erased person = %d", n)
	}
	if n := countRows(t, f.repo, `SELECT COUNT(*) FROM chat_reports WHERE $1 IN (reporter_user_id, reported_user_id)`, f.blocked); n != 0 {
		t.Fatalf("reports naming the erased person = %d", n)
	}
	if n := countRows(t, f.repo, `SELECT COUNT(*) FROM user_blocks`); n != 1 {
		t.Fatalf("unrelated blocks = %d, want 1", n)
	}
	// Their two reports about the teacher stay, open, with reason and target.
	if n := countRows(t, f.repo, `SELECT COUNT(*) FROM chat_reports
		WHERE reporter_user_id IS NULL AND note IS NULL AND reported_user_id = $1 AND status = 'open'`, f.teacher); n != 2 {
		t.Fatalf("anonymous reports about the teacher = %d, want 2", n)
	}
	if n := countRows(t, f.repo, `SELECT COUNT(*) FROM chat_reports
		WHERE reporter_user_id IS NULL AND reason = 'inappropriate' AND message_id = $1`, teacherMessage); n != 1 {
		t.Fatalf("anonymous message report kept = %d, want 1", n)
	}
	if n := countRows(t, f.repo, `SELECT COUNT(*) FROM chat_reports`); n != 2 {
		t.Fatalf("reports = %d, want the two anonymous ones", n)
	}

	// Erasing the teacher later removes the reports about them too.
	tx, err = f.repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if err := EraseMessagesAndUploads(ctx, tx, f.teacher.String()); err != nil {
		t.Fatalf("erase teacher: %v", err)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if n := countRows(t, f.repo, `SELECT COUNT(*) FROM chat_reports`); n != 0 {
		t.Fatalf("reports about an erased person left = %d", n)
	}
}

// OQ-073: staff see how many open reports have waited 24 hours, and how long
// the oldest open one has waited. Reviewed reports do not count.
func TestSafety_ReportWatchMeasuresOverdueReports(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	m := new(metrics.ReportMetrics)
	watch := NewReportWatch(f.repo, m)

	if err := watch.Measure(ctx); err != nil {
		t.Fatalf("measure empty: %v", err)
	}
	if got := m.Summary(); got.OverdueReports != 0 || got.OldestOpenSeconds != 0 || got.LastMeasuredUnix == 0 {
		t.Fatalf("empty queue summary = %+v", got)
	}

	insert := func(age time.Duration, status string) {
		t.Helper()
		var reviewed *time.Time
		if status == "reviewed" {
			now := time.Now()
			reviewed = &now
		}
		if _, err := f.repo.pool.Exec(ctx, `INSERT INTO chat_reports (reporter_user_id, reported_user_id, reason, status, created_at, reviewed_at)
			VALUES ($1, $2, 'spam', $3, NOW() - make_interval(secs => $4), $5)`, f.blocker, f.blocked, status, age.Seconds(), reviewed); err != nil {
			t.Fatalf("seed report: %v", err)
		}
	}
	insert(time.Hour, "open")
	insert(25*time.Hour, "reviewed")
	if err := watch.Measure(ctx); err != nil {
		t.Fatalf("measure: %v", err)
	}
	if got := m.Summary(); got.OverdueReports != 0 || got.OldestOpenSeconds < 3500 || got.OldestOpenSeconds > 3700 {
		t.Fatalf("one fresh open report: %+v", got)
	}

	// The person-report index allows one open report per pair; a message
	// report has its own.
	message := seedMessage(t, f.repo, f.blocked, &f.circle, nil, f.joined.Add(time.Minute), "رسالة")
	if _, err := f.repo.pool.Exec(ctx, `INSERT INTO chat_reports (reporter_user_id, reported_user_id, message_id, reason, created_at)
		VALUES ($1, $2, $3, 'spam', NOW() - INTERVAL '30 hours')`, f.blocker, f.blocked, message); err != nil {
		t.Fatalf("seed overdue report: %v", err)
	}
	if err := watch.Measure(ctx); err != nil {
		t.Fatalf("measure: %v", err)
	}
	got := m.Summary()
	if got.OverdueReports != 1 {
		t.Fatalf("OverdueReports = %d, want 1", got.OverdueReports)
	}
	if want := int64(30 * 3600); got.OldestOpenSeconds < want-100 || got.OldestOpenSeconds > want+100 {
		t.Fatalf("OldestOpenSeconds = %d, want about %d", got.OldestOpenSeconds, want)
	}
}
