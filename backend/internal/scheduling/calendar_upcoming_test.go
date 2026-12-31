//go:build integration

package scheduling

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

const upcomingActor, upcomingCircle = "11111111-1111-1111-1111-111111111111", "22222222-2222-2222-2222-222222222222"

func newUpcomingCalendar(t *testing.T, zone string) (*testsupport.ProgressFixture, *Repository) {
	t.Helper()
	f := testsupport.NewProgressFixture(t)
	ctx := context.Background()
	seedRepoUser(t, ctx, f.Pool, upcomingActor)
	seedRepoCircle(t, ctx, f.Pool, upcomingCircle, upcomingActor, "HLQ-UPCOMING")
	seedCalendarMember(t, ctx, f.Pool, upcomingCircle, upcomingActor)
	seedCalendarTimezone(t, ctx, f.Pool, upcomingActor, zone)
	return f, NewScheduleRepository(f.Pool)
}

// describeItems gives each item's state and start in the window's zone.
func describeItems(window CalendarWindow) []string {
	described := []string{}
	for _, item := range window.Items {
		described = append(described, item.State+" "+item.StartsAt.In(window.Zone).Format("2006-01-02 15:04"))
	}
	return described
}

func TestCalendarService_UpcomingCrossesMonthsAndKeepsChanges(t *testing.T) {
	ctx := context.Background()
	f, repo := newUpcomingCalendar(t, "UTC")
	anchor := civilDate(2030, 1, 1)
	schedule, err := repo.CreateSchedule(ctx, upcomingCircle, upcomingActor, weekdayRecord(anchor, int(anchor.Weekday())))
	if err != nil {
		t.Fatal(err)
	}
	moved, cancelledAt := civilDate(2030, 2, 3), time.Date(2030, 1, 20, 0, 0, 0, 0, time.UTC)
	for _, exception := range []OccurrenceException{
		{ScheduleID: schedule.ID, OriginalLocalDate: civilDate(2030, 1, 29), ReplacementLocalDate: &moved, UpdatedBy: upcomingActor},
		{ScheduleID: schedule.ID, OriginalLocalDate: civilDate(2030, 2, 5), CancelledAt: &cancelledAt, UpdatedBy: upcomingActor},
	} {
		if _, err := repo.UpsertException(ctx, exception); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := repo.StopSchedule(ctx, schedule.ID, 1, civilDate(2030, 2, 19)); err != nil {
		t.Fatal(err)
	}
	// Earlier today, already over, and one day after the window.
	oneOff := func(id string, start time.Time) {
		seedCalendarOneOff(t, ctx, f.Pool, id, upcomingCircle, upcomingActor, start, start.Add(time.Hour), "One", "UTC", false)
	}
	oneOff("33333333-3333-3333-3333-333333333331", time.Date(2030, 1, 28, 7, 0, 0, 0, time.UTC))
	seedCalendarEnded(t, ctx, f.Pool, "33333333-3333-3333-3333-333333333331", time.Date(2030, 1, 28, 8, 0, 0, 0, time.UTC))
	oneOff("33333333-3333-3333-3333-333333333332", time.Date(2030, 1, 27, 7, 0, 0, 0, time.UTC))
	oneOff("33333333-3333-3333-3333-333333333333", time.Date(2030, 2, 27, 0, 0, 0, 0, time.UTC))
	f.Exec(`INSERT INTO attendance_excuse_requests (circle_id, student_id, schedule_id, original_local_date, reason, submitted_at)
		VALUES ($1::uuid, $2::uuid, $3::uuid, '2030-01-29', 'reason', NOW())`, upcomingCircle, upcomingActor, schedule.ID)

	window, err := NewCalendarService(repo).Upcoming(ctx, upcomingActor, time.Date(2030, 1, 28, 12, 0, 0, 0, time.UTC), 30)
	if err != nil {
		t.Fatal(err)
	}
	want := []string{"completed 2030-01-28 07:00", "scheduled 2030-02-03 10:00", "cancelled 2030-02-05 10:00", "scheduled 2030-02-12 10:00"}
	if got := describeItems(window); !slices.Equal(got, want) {
		t.Fatalf("upcoming = %v, want %v", got, want)
	}
	if excuse := window.Items[1].ExcuseRequest; excuse == nil || excuse.Status != "pending" {
		t.Errorf("moved occurrence's excuse = %+v, want the viewer's own", excuse)
	}
}

func TestCalendarService_UpcomingCountsTheViewersDaysAcrossAClockChange(t *testing.T) {
	ctx := context.Background()
	f, repo := newUpcomingCalendar(t, "America/New_York")
	zone := mustLoadCalendarLocation(t, "America/New_York")
	at := func(day, hour, minute int) time.Time { return time.Date(2030, 3, day, hour, minute, 0, 0, zone) }
	// The clock moves forward on 2030-03-10, so the two days last 47 hours.
	for i, start := range []time.Time{at(9, 0, 0), at(10, 22, 30), at(11, 0, 30)} {
		seedCalendarOneOff(t, ctx, f.Pool, "33333333-3333-3333-3333-33333333333"+string(rune('1'+i)), upcomingCircle, upcomingActor, start.UTC(), start.Add(time.Hour).UTC(), "One", "UTC", false)
	}
	window, err := NewCalendarService(repo).Upcoming(ctx, upcomingActor, at(9, 23, 59), 2)
	if err != nil {
		t.Fatal(err)
	}
	if got, want := describeItems(window), []string{"scheduled 2030-03-09 00:00", "scheduled 2030-03-10 22:30"}; !slices.Equal(got, want) {
		t.Fatalf("upcoming = %v, want %v", got, want)
	}
}

func TestCalendarService_UpcomingRefusesAnUnknownViewer(t *testing.T) {
	_, repo := newUpcomingCalendar(t, "UTC")
	if _, err := NewCalendarService(repo).Upcoming(context.Background(), upcomingCircle, time.Now(), 7); !errors.Is(err, ErrCalendarProfileNotFound) {
		t.Fatalf("unknown viewer: %v, want %v", err, ErrCalendarProfileNotFound)
	}
}
