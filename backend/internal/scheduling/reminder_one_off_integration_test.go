//go:build integration

package scheduling

import (
	"context"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
)

// seedOneOffReminderFixture builds the reminder circle with one unstarted
// one-off planned session at f.startAt and no recurring schedule.
func seedOneOffReminderFixture(t *testing.T, ctx context.Context, scanLead time.Duration) (*reminderFixture, *PlannedSessionService, PlannedSessionView) {
	t.Helper()
	f := seedReminderCircleFixture(t, ctx, scanLead, 0)
	svc := NewPlannedSessionService(f.sched)
	view, err := svc.Create(ctx, CreatePlannedSessionCommand{
		ActorID: f.teacher.String(), CircleID: f.circleID.String(), IdempotencyKey: "one-off-reminder-" + f.circleID.String(),
		Plan: oneOffReminderTestPlan(f.startAt),
	})
	if err != nil {
		t.Fatalf("seed one-off planned session: %v", err)
	}
	return f, svc, view
}

func oneOffReminderTestPlan(startAt time.Time) PlannedSessionPlan {
	clock := LocalClock{Hour: startAt.Hour(), Minute: startAt.Minute()}
	return PlannedSessionPlan{
		LocalDate: civilOf(startAt), StartLocalTime: clock, EndLocalTime: NominalEndClock(clock, 60),
		DurationMinutes: 60, Timezone: "UTC", Title: "One-off",
	}
}

// One-off planned sessions get the same due-ish reminder chain as series
// occurrences: 30m and 15m are due 16 minutes before start, the rescan is
// idempotent, and the 5m reminder follows near start.
func TestOneOffReminderScannerEnqueuesDueReminders(t *testing.T) {
	ctx := context.Background()
	f, _, view := seedOneOffReminderFixture(t, ctx, 16*time.Minute)

	enqueued, err := f.scanner.EnqueueDueReminders(ctx, f.scanNow)
	if err != nil {
		t.Fatal(err)
	}
	if enqueued != 4 {
		t.Fatalf("enqueued=%d, want 4 (30m and 15m for both active members)", enqueued)
	}
	if count := reminderRowCount(t, ctx, f.pool, f.circleID.String(), &f.dropped); count != 0 {
		t.Fatalf("deleted member received %d reminders, want 0", count)
	}
	rows, err := f.pool.Query(ctx, `SELECT source_event_id, push_expires_at, created_at FROM notifications
WHERE type = 'session_reminder' AND user_id = $1 AND source_ref_id = $2`, f.student, f.circleID)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	wantExpiry := map[time.Duration]time.Time{
		30 * time.Minute: f.startAt.Add(-15 * time.Minute),
		15 * time.Minute: f.startAt.Add(-5 * time.Minute),
	}
	seen := 0
	for rows.Next() {
		var sourceEventID string
		var expiresAt, createdAt time.Time
		if err := rows.Scan(&sourceEventID, &expiresAt, &createdAt); err != nil {
			t.Fatal(err)
		}
		sessionID, startsAt, offset, err := ParseOneOffReminderSourceEventID(sourceEventID)
		if err != nil {
			t.Fatalf("source_event_id %q: %v", sourceEventID, err)
		}
		if sessionID != view.ID || !startsAt.Equal(f.startAt) {
			t.Fatalf("source identity=(%s, %s), want (%s, %s)", sessionID, startsAt, view.ID, f.startAt)
		}
		if !expiresAt.Equal(wantExpiry[offset]) || !createdAt.Equal(f.startAt.Add(-offset)) {
			t.Fatalf("offset %s: expires=%s created=%s", offset, expiresAt, createdAt)
		}
		seen++
	}
	if err := rows.Err(); err != nil {
		t.Fatal(err)
	}
	if seen != 2 {
		t.Fatalf("student reminders=%d, want 2", seen)
	}

	if _, err := f.scanner.EnqueueDueReminders(ctx, f.scanNow.Add(4*time.Minute)); err != nil {
		t.Fatal(err)
	}
	if count := reminderRowCount(t, ctx, f.pool, f.circleID.String(), nil); count != 4 {
		t.Fatalf("rescan rows=%d, want 4 (idempotent)", count)
	}
	if _, err := f.scanner.EnqueueDueReminders(ctx, f.startAt.Add(-6*time.Minute)); err != nil {
		t.Fatal(err)
	}
	if count := reminderRowCount(t, ctx, f.pool, f.circleID.String(), nil); count != 6 {
		t.Fatalf("rows after 5m scan=%d, want 6", count)
	}
}

// Cancelled, started and archived-circle one-offs produce no reminders.
func TestOneOffReminderScannerSkipsCancelledStartedAndArchived(t *testing.T) {
	ctx := context.Background()

	t.Run("cancelled", func(t *testing.T) {
		f, svc, view := seedOneOffReminderFixture(t, ctx, 16*time.Minute)
		cancelled := true
		if _, err := svc.Change(ctx, ChangePlannedSessionCommand{
			ActorID: f.teacher.String(), SessionID: view.ID, IdempotencyKey: "cancel", ExpectedVersion: view.Version, Cancelled: &cancelled,
		}); err != nil {
			t.Fatalf("cancel one-off: %v", err)
		}
		if count, err := f.scanner.EnqueueDueReminders(ctx, f.scanNow); err != nil || count != 0 {
			t.Fatalf("enqueued=%d err=%v, want 0", count, err)
		}
	})
	t.Run("started early", func(t *testing.T) {
		f, _, view := seedOneOffReminderFixture(t, ctx, 16*time.Minute)
		if _, err := f.pool.Exec(ctx, `UPDATE sessions SET status='active', actual_start=NOW() WHERE id=$1::uuid`, view.ID); err != nil {
			t.Fatal(err)
		}
		if count, err := f.scanner.EnqueueDueReminders(ctx, f.scanNow); err != nil || count != 0 {
			t.Fatalf("enqueued=%d err=%v, want 0", count, err)
		}
	})
	t.Run("archived circle", func(t *testing.T) {
		f, _, _ := seedOneOffReminderFixture(t, ctx, 16*time.Minute)
		if _, err := f.pool.Exec(ctx, `UPDATE circles SET is_archived=TRUE WHERE id=$1`, f.circleID); err != nil {
			t.Fatal(err)
		}
		if count, err := f.scanner.EnqueueDueReminders(ctx, f.scanNow); err != nil || count != 0 {
			t.Fatalf("enqueued=%d err=%v, want 0", count, err)
		}
	})
}

// The dispatch-time recheck follows the one-off plan: moving its start
// supersedes the stored reminder, cancelling or a departed member suppresses
// it, and a malformed identity fails closed.
func TestOneOffReminderRecheckTracksCurrentPlan(t *testing.T) {
	ctx := context.Background()
	f, svc, view := seedOneOffReminderFixture(t, ctx, 21*time.Minute)
	recheck := ReminderEligibilityRecheck(f.sched)
	intentFor := func(user uuid.UUID, startsAt time.Time) notifications.DispatchIntent {
		return notifications.DispatchIntent{Type: notifications.EventSessionReminder, UserID: user,
			SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: f.circleID},
			SourceEventID: OneOffReminderSourceEventID(view.ID, startsAt, 30*time.Minute)}
	}
	check := func(name string, intent notifications.DispatchIntent, want bool) {
		t.Helper()
		got, err := recheck(ctx, intent)
		if err != nil || got != want {
			t.Fatalf("%s: eligible=%v err=%v, want %v", name, got, err, want)
		}
	}
	check("live plan", intentFor(f.student, f.startAt), true)
	check("wrong circle", notifications.DispatchIntent{Type: notifications.EventSessionReminder, UserID: f.student,
		SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: uuid.New()},
		SourceEventID: OneOffReminderSourceEventID(view.ID, f.startAt, 30*time.Minute)}, false)

	moved := oneOffReminderTestPlan(f.startAt.Add(2 * time.Hour))
	updated, err := svc.Change(ctx, ChangePlannedSessionCommand{
		ActorID: f.teacher.String(), SessionID: view.ID, IdempotencyKey: "move", ExpectedVersion: view.Version, Plan: &moved,
	})
	if err != nil {
		t.Fatalf("move one-off: %v", err)
	}
	check("superseded start", intentFor(f.student, f.startAt), false)
	check("moved start", intentFor(f.student, f.startAt.Add(2*time.Hour)), true)

	if _, err := f.pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1 AND user_id=$2`, f.circleID, f.student); err != nil {
		t.Fatal(err)
	}
	check("departed member", intentFor(f.student, f.startAt.Add(2*time.Hour)), false)

	cancelled := true
	if _, err := svc.Change(ctx, ChangePlannedSessionCommand{
		ActorID: f.teacher.String(), SessionID: view.ID, IdempotencyKey: "cancel", ExpectedVersion: updated.Version, Cancelled: &cancelled,
	}); err != nil {
		t.Fatalf("cancel one-off: %v", err)
	}
	check("cancelled", intentFor(f.teacher, f.startAt.Add(2*time.Hour)), false)
	check("malformed", notifications.DispatchIntent{Type: notifications.EventSessionReminder, UserID: f.teacher,
		SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: f.circleID},
		SourceEventID: "session.reminder.one_off:garbage"}, false)
}
