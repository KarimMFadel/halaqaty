//go:build integration

package scheduling

import (
	"context"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

func TestDescribeOccurrences_FollowsEditsWithoutLosingTheOriginalDate(t *testing.T) {
	ctx := context.Background()
	f := testsupport.NewProgressFixture(t)
	teacher := f.User("Teacher")
	circle := f.Circle("Circle", teacher)
	service := NewScheduleService(NewScheduleRepository(f.Pool))
	monday := civilDate(2035, 1, 1)
	week := func(n int) time.Time { return monday.AddDate(0, 0, 7*n) }
	plan := RevisionRecord{
		Revision: Revision{Mode: ModeWeekdayPattern, EffectiveLocalDate: monday, AnchorLocalDate: monday, WeekCadence: 1, Weekdays: []int{1}},
		Title:    "Hifz", StartLocalTime: LocalClock{Hour: 20}, EndLocalTime: LocalClock{Hour: 21}, DurationMinutes: 60, Timezone: "Asia/Riyadh",
	}
	schedule, err := service.Create(ctx, CreateScheduleCommand{ActorID: teacher, CircleID: circle, IdempotencyKey: "create", Plan: plan, ConfirmOverlaps: true})
	if err != nil {
		t.Fatal(err)
	}
	moved, cancelled, title := week(1).AddDate(0, 0, 2), true, "Moved"
	if _, err := service.ChangeOccurrence(ctx, ChangeOccurrenceCommand{ActorID: teacher, CircleID: circle, ScheduleID: schedule.ID, IdempotencyKey: "move", OriginalLocalDate: week(1), ExpectedSeriesVersion: 1, ReplacementLocalDate: &moved, Title: &title, ConfirmOverlaps: true}); err != nil {
		t.Fatal(err)
	}
	if _, err := service.ChangeOccurrence(ctx, ChangeOccurrenceCommand{ActorID: teacher, CircleID: circle, ScheduleID: schedule.ID, IdempotencyKey: "cancel", OriginalLocalDate: week(2), ExpectedSeriesVersion: 1, Cancelled: &cancelled}); err != nil {
		t.Fatal(err)
	}
	tuesdays := plan
	tuesdays.Weekdays, tuesdays.EffectiveLocalDate, tuesdays.AnchorLocalDate = []int{2}, week(4), week(4).AddDate(0, 0, 1)
	if _, err := service.Change(ctx, ChangeScheduleCommand{ActorID: teacher, CircleID: circle, ScheduleID: schedule.ID, IdempotencyKey: "tuesdays", ExpectedVersion: 1, EffectiveLocalDate: week(4), Plan: tuesdays, ConfirmOverlaps: true}); err != nil {
		t.Fatal(err)
	}

	at20 := func(date time.Time) time.Time { return date.Add(17 * time.Hour) } // 20:00 in Riyadh
	cases := []struct {
		name    string
		date    time.Time
		known   bool
		planned bool
		title   string
		starts  time.Time
	}{
		{"unchanged", week(0), true, true, "Hifz", at20(week(0))},
		{"moved", week(1), true, true, "Moved", at20(moved)},
		{"cancelled", week(2), true, false, "Hifz", at20(week(2))},
		{"removed by a series edit", week(4), true, false, "Hifz", at20(week(4))},
		{"new weekday", week(4).AddDate(0, 0, 1), true, true, "Hifz", at20(week(4).AddDate(0, 0, 1))},
		{"never planned", week(0).AddDate(0, 0, 3), false, false, "", time.Time{}},
	}
	refs := []OccurrenceRef{{ScheduleID: "00000000-0000-4000-8000-000000000000", OriginalLocalDate: monday}}
	for _, tc := range cases {
		refs = append(refs, OccurrenceRef{ScheduleID: schedule.ID, OriginalLocalDate: tc.date})
	}
	facts, err := DescribeOccurrences(ctx, f.Pool, refs)
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range cases {
		got, known := facts[OccurrenceKey(schedule.ID, tc.date)]
		if known != tc.known || got.Planned != tc.planned || got.Title != tc.title || !got.StartsAt.Equal(tc.starts) {
			t.Errorf("%s = %+v (known %t), want planned=%t title=%q starts=%s", tc.name, got, known, tc.planned, tc.title, tc.starts)
		}
		if known && got.CircleID != circle {
			t.Errorf("%s circle = %s, want %s", tc.name, got.CircleID, circle)
		}
	}
	if len(facts) != 5 {
		t.Errorf("facts = %d entries, want the five known dates", len(facts))
	}
}
