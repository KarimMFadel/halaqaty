package home

import (
	"cmp"
	"maps"
	"slices"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// nextSession prefers what is live, then what is due, then what comes first.
func nextSession(f facts, circles circleSet) *Session {
	if live := liveSession(f.live, circles); live != nil {
		return live
	}
	var upcoming *Session
	for _, item := range f.window.Items {
		if circles[item.CircleID] == "" || item.State != scheduling.CalendarStateScheduled || !item.EndsAt.After(f.now) {
			continue
		}
		endsAt := item.EndsAt.UTC()
		session := &Session{State: StateUpcoming, CircleID: item.CircleID, CircleName: circles[item.CircleID], StartsAt: item.StartsAt.UTC(), EndsAt: &endsAt}
		if !item.StartsAt.After(f.now) {
			session.State = StateDue
			return session
		}
		if upcoming == nil {
			upcoming = session
		}
	}
	return upcoming
}

// liveSession takes the one that started first.
func liveSession(active []sessions.ActiveSession, circles circleSet) *Session {
	live := slices.DeleteFunc(slices.Clone(active), func(a sessions.ActiveSession) bool { return circles[a.CircleID] == "" })
	if len(live) == 0 {
		return nil
	}
	first := slices.MinFunc(live, func(a, b sessions.ActiveSession) int {
		return cmp.Or(a.StartedAt.Compare(b.StartedAt), cmp.Compare(circles[a.CircleID], circles[b.CircleID]))
	})
	return &Session{
		State: StateLive, CircleID: first.CircleID, CircleName: circles[first.CircleID],
		SessionID: &first.ID, StartsAt: first.StartedAt.UTC(),
	}
}

// findOwnExcuse looks at the planned item behind the session. A live session
// that nobody planned has none.
func findOwnExcuse(session Session, items []scheduling.CalendarItem) *string {
	for _, item := range items {
		isSame := item.CircleID == session.CircleID && item.StartsAt.Equal(session.StartsAt) && item.State == scheduling.CalendarStateScheduled
		if session.SessionID != nil {
			isSame = item.SessionID != nil && *item.SessionID == *session.SessionID
		}
		if isSame && item.ExcuseRequest != nil {
			return &item.ExcuseRequest.Status
		}
	}
	return nil
}

// sessionDays lists the person's local days with a session, today included.
func sessionDays(f facts, circles circleSet) []string {
	days := map[string]bool{}
	now := f.now.In(f.window.Zone)
	year, month, day := now.Date()
	first := time.Date(year, month, day, 0, 0, 0, 0, f.window.Zone)
	end := time.Date(year, month, day+sessionDayCount, 0, 0, 0, 0, f.window.Zone)
	for _, item := range f.window.Items {
		if circles[item.CircleID] != "" && item.State != scheduling.CalendarStateCancelled && !item.StartsAt.Before(first) && item.StartsAt.Before(end) {
			days[item.StartsAt.In(f.window.Zone).Format(time.DateOnly)] = true
		}
	}
	for _, session := range f.live {
		if circles[session.CircleID] != "" {
			days[now.Format(time.DateOnly)] = true
		}
	}
	sorted := slices.Sorted(maps.Keys(days))
	if sorted == nil {
		return []string{}
	}
	return sorted
}
