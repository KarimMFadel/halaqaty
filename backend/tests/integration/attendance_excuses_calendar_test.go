//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"net/http"
	"reflect"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
)

type calendarExcuse struct {
	ID, Status string
}

// calendarEntry is what a client needs to offer an excuse from the calendar.
type calendarEntry struct {
	Role, Schedule, Date string
	Excuse               calendarExcuse
}

// calendar returns January 2035 for one person, by occurrence key.
func (a *excuseAPI) calendar(caller string) map[string]calendarEntry {
	a.t.Helper()
	rec := a.get(caller, "/calendar/me?month=2035-01")
	var month struct {
		Items []struct {
			Key      string          `json:"occurrence_key"`
			Role     string          `json:"viewer_role"`
			Schedule string          `json:"schedule_id"`
			Date     string          `json:"original_local_date"`
			Excuse   *calendarExcuse `json:"excuse_request"`
		} `json:"items"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &month); err != nil || rec.Code != http.StatusOK {
		a.t.Fatalf("calendar status %d: %v, body %s", rec.Code, err, rec.Body.String())
	}
	entries := make(map[string]calendarEntry, len(month.Items))
	for _, item := range month.Items {
		entry := calendarEntry{Role: item.Role, Schedule: item.Schedule, Date: item.Date}
		if item.Excuse != nil {
			entry.Excuse = *item.Excuse
		}
		entries[item.Key] = entry
	}
	return entries
}

func TestExcuse_CalendarShowsTheStudentTheirOwnStatus(t *testing.T) {
	a := newExcuseAPI(t)
	schedule, oneOff := a.mondays(), a.oneOff()
	started, moved, untouched := excuseMonday, excuseMonday.AddDate(0, 0, 7), excuseMonday.AddDate(0, 0, 14)
	byDate := a.submit(dateTarget(schedule, started))
	a.startOccurrence(schedule, started)
	movedRequest := a.decide(a.submit(dateTarget(schedule, moved)), "approved")
	newDate := moved.AddDate(0, 0, 2)
	if _, err := a.schedules.ChangeOccurrence(context.Background(), scheduling.ChangeOccurrenceCommand{ActorID: a.teacher, CircleID: a.circle, ScheduleID: schedule, IdempotencyKey: a.key(), OriginalLocalDate: moved, ExpectedSeriesVersion: 1, ReplacementLocalDate: &newDate}); err != nil {
		t.Fatal(err)
	}
	single := a.decide(a.submit(sessionTarget(oneOff)), "rejected")

	for _, tc := range []struct {
		name, caller, role             string
		started, moved, single, nobody calendarExcuse
	}{
		{"student", a.student, "student", calendarExcuse{byDate.ID, "pending"}, calendarExcuse{movedRequest.ID, "approved"}, calendarExcuse{single.ID, "rejected"}, calendarExcuse{}},
		{name: "another student", caller: a.classmate, role: "student"},
		{name: "teacher", caller: a.teacher, role: "teacher"},
		{name: "supervisor", caller: a.supervisor, role: "supervisor"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a.t = t
			entries := a.calendar(tc.caller)
			for key, want := range map[string]calendarEntry{
				scheduling.OccurrenceKey(schedule, started):   {tc.role, schedule, "2035-01-01", tc.started},
				scheduling.OccurrenceKey(schedule, moved):     {tc.role, schedule, "2035-01-08", tc.moved},
				scheduling.OccurrenceKey(schedule, untouched): {tc.role, schedule, "2035-01-15", tc.nobody},
				oneOff: {tc.role, "", "", tc.single},
			} {
				if got := entries[key]; !reflect.DeepEqual(got, want) {
					t.Errorf("calendar item %s = %+v, want %+v", key, got, want)
				}
			}
		})
	}

	a.t = t
	a.Exec(`UPDATE circle_members SET role = 'supervisor' WHERE circle_id = $1::uuid AND user_id = $2::uuid`, a.circle, a.student)
	if got := a.calendar(a.student)[oneOff]; got.Role != "supervisor" || got.Excuse != (calendarExcuse{}) {
		t.Fatalf("calendar item after becoming a supervisor = %+v, want no excuse", got)
	}
}
