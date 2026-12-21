package scheduling

import (
	"context"
	"fmt"
	"time"
)

// OccurrenceRef identifies one recurring occurrence by its schedule and its
// original local date, which stays the same when the occurrence moves.
type OccurrenceRef struct {
	ScheduleID        string
	OriginalLocalDate time.Time
}

// OccurrenceFacts describes one occurrence from its plan, whether or not a
// session was started for it. Planned is false after a cancellation or after a
// series edit removed the date; title and start then show the last plan.
type OccurrenceFacts struct {
	CircleID string
	Title    string
	StartsAt time.Time
	Planned  bool
}

// DescribeOccurrences resolves occurrences inside the caller's transaction,
// keyed by OccurrenceKey. Dates that no revision ever planned are left out. It
// does not authorize: the caller decides who may see the result.
func DescribeOccurrences(ctx context.Context, q dbQuerier, refs []OccurrenceRef) (map[string]OccurrenceFacts, error) {
	described := make(map[string]OccurrenceFacts, len(refs))
	if len(refs) == 0 {
		return described, nil
	}
	scheduleIDs := make([]string, 0, len(refs))
	for _, ref := range refs {
		scheduleIDs = append(scheduleIDs, ref.ScheduleID)
	}
	repo := &Repository{tx: q}
	schedules, err := repo.schedulesByID(ctx, scheduleIDs)
	if err != nil {
		return nil, err
	}
	revisions, err := repo.LoadRevisions(ctx, scheduleIDs)
	if err != nil {
		return nil, err
	}
	exceptions := make(map[string]*OccurrenceException)
	for scheduleID := range schedules {
		entries, err := repo.ListExceptions(ctx, scheduleID)
		if err != nil {
			return nil, err
		}
		for i := range entries {
			exceptions[OccurrenceKey(scheduleID, entries[i].OriginalLocalDate)] = &entries[i]
		}
	}
	for _, ref := range refs {
		schedule, found := schedules[ref.ScheduleID]
		if !found {
			continue
		}
		key := OccurrenceKey(ref.ScheduleID, ref.OriginalLocalDate)
		facts, known, err := describeOccurrence(schedule, revisions[ref.ScheduleID], exceptions[key], ref.OriginalLocalDate)
		if err != nil {
			return nil, fmt.Errorf("describe occurrence %s: %w", key, err)
		}
		if known {
			described[key] = facts
		}
	}
	return described, nil
}

func describeOccurrence(schedule Schedule, revisions []RevisionRecord, exception *OccurrenceException, date time.Time) (OccurrenceFacts, bool, error) {
	record, _, planned := resolveOccurrence(schedule, revisions, exception, date)
	if !planned {
		var known bool
		if record, known = lastRevisionWithDate(revisions, date); !known {
			return OccurrenceFacts{}, false, nil
		}
	}
	applied := OccurrenceException{ScheduleID: schedule.ID, OriginalLocalDate: date}
	if exception != nil {
		applied = *exception
	}
	resolved, effectiveDate := resolvedException(record, applied)
	zone, err := LoadLocation(resolved.Timezone)
	if err != nil {
		return OccurrenceFacts{}, false, err
	}
	start, _, err := ResolveIntervalUTC(zone, effectiveDate, resolved.StartLocalTime, resolved.DurationMinutes)
	if err != nil {
		return OccurrenceFacts{}, false, err
	}
	return OccurrenceFacts{
		CircleID: schedule.CircleID, Title: resolved.Title, StartsAt: start,
		Planned: planned && applied.CancelledAt == nil,
	}, true, nil
}

// lastRevisionWithDate finds the newest revision whose own pattern includes the
// date, also when a later revision replaced it. Revisions are in version order.
func lastRevisionWithDate(revisions []RevisionRecord, date time.Time) (RevisionRecord, bool) {
	for i := len(revisions) - 1; i >= 0; i-- {
		if len(revisions[i].OccurrenceDates(date, date)) == 1 {
			return revisions[i], true
		}
	}
	return RevisionRecord{}, false
}

func (r *Repository) schedulesByID(ctx context.Context, ids []string) (map[string]Schedule, error) {
	rows, err := r.querier().Query(ctx, listSchedulesByIDQuery, ids)
	if err != nil {
		return nil, fmt.Errorf("list schedules by id: %w", err)
	}
	defer rows.Close()
	schedules := make(map[string]Schedule, len(ids))
	for rows.Next() {
		schedule, err := scanSchedule(rows)
		if err != nil {
			return nil, fmt.Errorf("scan schedule: %w", err)
		}
		schedules[schedule.ID] = schedule
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("list schedules by id: %w", err)
	}
	return schedules, nil
}
