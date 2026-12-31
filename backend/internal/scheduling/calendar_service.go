package scheduling

import (
	"context"
	"errors"
	"fmt"
	"sort"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// CalendarItem is one authorized logical planned occurrence in the viewer's calendar.
type CalendarItem struct {
	OccurrenceKey    string    `json:"occurrence_key"`
	SessionID        *string   `json:"session_id"`
	CircleID         string    `json:"circle_id"`
	CircleName       string    `json:"circle_name"`
	Title            string    `json:"title"`
	StartsAt         time.Time `json:"starts_at"`
	EndsAt           time.Time `json:"ends_at"`
	PlanningTimezone string    `json:"planning_timezone"`
	State            string    `json:"state"`
	Version          *int      `json:"version"`
	// ViewerRole is the viewer's current role in the circle.
	ViewerRole string `json:"viewer_role"`
	// ScheduleID and OriginalLocalDate identify a recurring occurrence.
	ScheduleID        *string `json:"schedule_id"`
	OriginalLocalDate *string `json:"original_local_date"`
	// ExcuseRequest is the viewer's own request, only where they are a student.
	ExcuseRequest *CalendarExcuse `json:"excuse_request"`
}

// States of a calendar item.
const (
	CalendarStateScheduled = "scheduled"
	CalendarStateActive    = "active"
	CalendarStateCompleted = "completed"
	CalendarStateCancelled = "cancelled"
)

// CalendarExcuse shows a student the state of their own excuse request.
type CalendarExcuse struct {
	ID     string `json:"id"`
	Status string `json:"status"`
}

// asOccurrence gives the item the stable identity of a recurring occurrence.
func (i CalendarItem) asOccurrence(scheduleID string, original time.Time) CalendarItem {
	date := civilOf(original).Format(time.DateOnly)
	i.OccurrenceKey, i.ScheduleID, i.OriginalLocalDate = occurrenceKey(scheduleID, original), &scheduleID, &date
	return i
}

// CalendarMonth is the response for one requested viewer-local month.
type CalendarMonth struct {
	Items    []CalendarItem `json:"items"`
	Warnings WarningResult  `json:"warnings"`
}

// WarningResult is the approved calendar warning envelope. US4 fills its list.
type WarningResult struct {
	Warnings []OverlapWarning `json:"warnings"`
}

// CalendarService reads the bounded personal calendar from PostgreSQL.
type CalendarService struct {
	schedules *Repository
	pool      *pgxpool.Pool
}

// NewCalendarService creates a calendar service using the schedule repository's pool.
func NewCalendarService(schedules *Repository) *CalendarService {
	return &CalendarService{schedules: schedules, pool: schedules.pool}
}

// Month returns authorized one-off and recurring items intersecting a month in the
// viewer's stored timezone. A local 31-day lookback covers the maximum plan duration.
func (s *CalendarService) Month(ctx context.Context, actorID, month string) (CalendarMonth, error) {
	result, err := s.month(ctx, actorID, month, s.pool)
	if err != nil {
		return CalendarMonth{}, err
	}
	// Overlap checks share month() but not this read, so plan changes never
	// depend on excuse requests.
	if err := s.addOwnExcuses(ctx, actorID, result.Items); err != nil {
		return CalendarMonth{}, err
	}
	return result, nil
}

func (s *CalendarService) month(ctx context.Context, actorID, month string, q dbQuerier) (CalendarMonth, error) {
	parsed, err := time.Parse("2006-01", month)
	if err != nil || len(month) != 7 || parsed.Format("2006-01") != month || parsed.Year() < 1 {
		return CalendarMonth{}, fmt.Errorf("month %q: %w", month, ErrInvalidCalendarMonth)
	}
	loc, err := viewerLocation(ctx, actorID, q)
	if err != nil {
		return CalendarMonth{}, err
	}
	monthStart := time.Date(parsed.Year(), parsed.Month(), 1, 0, 0, 0, 0, loc)
	items, err := s.between(ctx, actorID, monthStart, monthStart.AddDate(0, 1, 0), q)
	if err != nil {
		return CalendarMonth{}, err
	}
	return CalendarMonth{Items: items, Warnings: WarningResult{Warnings: calendarWarnings(items)}}, nil
}

// CalendarWindow is a viewer's planned occurrences over some days.
type CalendarWindow struct {
	Items []CalendarItem
	// Zone is the viewer's own, in which the days were counted.
	Zone *time.Location
}

// Upcoming returns the viewer's items from the start of their today over the
// given number of days, in order. Like Month it includes archived circles, and
// the viewer's own excuses.
func (s *CalendarService) Upcoming(ctx context.Context, viewerID string, now time.Time, days int) (CalendarWindow, error) {
	zone, err := viewerLocation(ctx, viewerID, s.pool)
	if err != nil {
		return CalendarWindow{}, err
	}
	year, month, day := now.In(zone).Date()
	from, to := time.Date(year, month, day, 0, 0, 0, 0, zone), time.Date(year, month, day+days, 0, 0, 0, 0, zone)
	items, err := s.between(ctx, viewerID, from, to, s.pool)
	if err != nil {
		return CalendarWindow{}, err
	}
	if err := s.addOwnExcuses(ctx, viewerID, items); err != nil {
		return CalendarWindow{}, err
	}
	return CalendarWindow{Items: items, Zone: zone}, nil
}

func viewerLocation(ctx context.Context, viewerID string, q dbQuerier) (*time.Location, error) {
	var zone string
	if err := q.QueryRow(ctx, calendarViewerQuery, viewerID).Scan(&zone); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, ErrCalendarProfileNotFound
		}
		return nil, fmt.Errorf("read calendar timezone: %w", err)
	}
	return LoadLocation(zone)
}

// between returns the viewer's items that overlap a period, in order.
func (s *CalendarService) between(ctx context.Context, actorID string, from, to time.Time, q dbQuerier) ([]CalendarItem, error) {
	// Planning zones can differ from the viewer zone by more than one civil
	// date near an edge. Bound in UTC, then allow one date on either side
	// for any planning zone before checking the exact resolved UTC interval.
	fromDate := civilOf(from.UTC().Add(-time.Duration(MaxDurationMinutes)*time.Minute)).AddDate(0, 0, -1)
	toDate := civilOf(to.UTC()).AddDate(0, 0, 1)

	rows, err := q.Query(ctx, calendarCirclesQuery, actorID)
	if err != nil {
		return nil, fmt.Errorf("list calendar circles: %w", err)
	}
	circleNames, roles := map[string]string{}, map[string]string{}
	var circleIDs []string
	for rows.Next() {
		var id, name, role string
		if err := rows.Scan(&id, &name, &role); err != nil {
			rows.Close()
			return nil, fmt.Errorf("scan calendar circle: %w", err)
		}
		circleIDs, circleNames[id], roles[id] = append(circleIDs, id), name, role
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return nil, fmt.Errorf("list calendar circles: %w", err)
	}
	rows.Close()
	items := map[string]CalendarItem{}
	if len(circleIDs) == 0 {
		return []CalendarItem{}, nil
	}
	fromUTC, toUTC := from.UTC(), to.UTC()
	rows, err = q.Query(ctx, calendarOneOffsQuery, circleIDs, fromUTC, toUTC)
	if err != nil {
		return nil, fmt.Errorf("query one-off calendar items: %w", err)
	}
	for rows.Next() {
		var item CalendarItem
		var status string
		var cancelledAt *time.Time
		if err := rows.Scan(&item.OccurrenceKey, &item.CircleID, &item.CircleName, &item.Title, &status,
			&item.StartsAt, &item.EndsAt, &item.PlanningTimezone, &cancelledAt, &item.Version); err != nil {
			rows.Close()
			return nil, fmt.Errorf("scan one-off calendar item: %w", err)
		}
		item.SessionID = &item.OccurrenceKey
		item.State = calendarState(status, cancelledAt)
		items[item.OccurrenceKey] = item
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return nil, fmt.Errorf("query one-off calendar items: %w", err)
	}
	rows.Close()

	repo := &Repository{pool: s.pool, tx: q}
	var schedules []Schedule
	for _, circleID := range circleIDs {
		entries, err := repo.ListSchedules(ctx, circleID)
		if err != nil {
			return nil, err
		}
		schedules = append(schedules, entries...)
	}
	scheduleIDs := make([]string, 0, len(schedules))
	stoppedCandidates := map[string]bool{}
	for _, schedule := range schedules {
		scheduleIDs = append(scheduleIDs, schedule.ID)
	}
	revisionsByID, err := repo.LoadRevisions(ctx, scheduleIDs)
	if err != nil {
		return nil, err
	}
	for _, schedule := range schedules {
		records := revisionsByID[schedule.ID]
		revisions := make([]Revision, len(records))
		for i := range records {
			revisions[i] = records[i].Revision
		}
		for _, occurrence := range OccurrenceWindow(revisions, fromDate, toDate) {
			record, ok := revisionFor(records, occurrence.Version)
			if !ok {
				continue
			}
			zone, err := LoadLocation(record.Timezone)
			if err != nil {
				return nil, fmt.Errorf("schedule %s timezone: %w", schedule.ID, err)
			}
			start, end, err := ResolveIntervalUTC(zone, occurrence.OriginalLocalDate, record.StartLocalTime, record.DurationMinutes)
			if err != nil {
				return nil, fmt.Errorf("resolve occurrence %s: %w", occurrence.ScheduleID, err)
			}
			if !start.Before(toUTC) || !end.After(fromUTC) {
				continue
			}
			key := occurrenceKey(occurrence.ScheduleID, occurrence.OriginalLocalDate)
			items[key] = CalendarItem{CircleID: schedule.CircleID, CircleName: circleNames[schedule.CircleID], Title: record.Title, StartsAt: start, EndsAt: end, PlanningTimezone: record.Timezone, State: CalendarStateScheduled}.asOccurrence(occurrence.ScheduleID, occurrence.OriginalLocalDate)
			if dateIsStopped(occurrence.OriginalLocalDate, schedule.StoppedFromLocalDate) {
				stoppedCandidates[key] = true
			}
		}
	}
	if len(scheduleIDs) > 0 {
		rows, err = q.Query(ctx, calendarExceptionsQuery, scheduleIDs, fromDate, toDate)
		if err != nil {
			return nil, fmt.Errorf("query calendar exceptions: %w", err)
		}
		for rows.Next() {
			var scheduleID string
			var original time.Time
			var moved *time.Time
			var startClock, endClock *string
			var duration *int32
			var title *string
			var cancelledAt *time.Time
			if err := rows.Scan(&scheduleID, &original, &moved, &startClock, &endClock, &duration, &title, &cancelledAt); err != nil {
				rows.Close()
				return nil, fmt.Errorf("scan calendar exception: %w", err)
			}
			key := occurrenceKey(scheduleID, original)
			schedule, ok := calendarSchedule(schedules, scheduleID)
			if !ok {
				continue
			}
			item, exists := items[key]
			if !exists {
				records := revisionsByID[scheduleID]
				record, ok := occurrenceRevision(records, original)
				if !ok {
					continue
				}
				zone, err := LoadLocation(record.Timezone)
				if err != nil {
					rows.Close()
					return nil, fmt.Errorf("schedule %s timezone: %w", scheduleID, err)
				}
				start, end, err := ResolveIntervalUTC(zone, original, record.StartLocalTime, record.DurationMinutes)
				if err != nil {
					rows.Close()
					return nil, err
				}
				item = CalendarItem{CircleID: schedule.CircleID, CircleName: circleNames[schedule.CircleID], Title: record.Title, StartsAt: start, EndsAt: end, PlanningTimezone: record.Timezone, State: CalendarStateScheduled}.asOccurrence(scheduleID, original)
				if dateIsStopped(original, schedule.StoppedFromLocalDate) {
					stoppedCandidates[key] = true
				}
			}
			effectiveDate := original
			if moved != nil {
				effectiveDate = *moved
			}
			if dateIsStopped(civilOf(effectiveDate), schedule.StoppedFromLocalDate) {
				delete(items, key)
				continue
			}
			if moved != nil {
				delete(stoppedCandidates, key)
			}
			if cancelledAt != nil {
				item.State = CalendarStateCancelled
			}
			if moved != nil || startClock != nil {
				var records = revisionsByID[scheduleID]
				rev, ok := SelectRevision(revisionValues(records), original)
				if !ok {
					continue
				}
				date := original
				if moved != nil {
					date = *moved
				}
				record, ok := revisionFor(records, rev.Version)
				if !ok {
					continue
				}
				clock, minutes := record.StartLocalTime, record.DurationMinutes
				if startClock != nil {
					clock, err = parseLocalClock(*startClock)
					if err != nil {
						rows.Close()
						return nil, err
					}
				}
				if duration != nil {
					minutes = int(*duration)
				}
				if title != nil {
					item.Title = *title
				}
				item.PlanningTimezone = record.Timezone
				zone, err := LoadLocation(item.PlanningTimezone)
				if err != nil {
					rows.Close()
					return nil, err
				}
				item.StartsAt, item.EndsAt, err = ResolveIntervalUTC(zone, date, clock, minutes)
				if err != nil {
					rows.Close()
					return nil, err
				}
			}
			if item.StartsAt.Before(toUTC) && item.EndsAt.After(fromUTC) {
				items[key] = item
			} else {
				delete(items, key)
			}
		}
		if err := rows.Err(); err != nil {
			rows.Close()
			return nil, fmt.Errorf("query calendar exceptions: %w", err)
		}
		rows.Close()
		for key := range stoppedCandidates {
			delete(items, key)
		}
		rows, err = q.Query(ctx, calendarMaterializedQuery, scheduleIDs, fromUTC, toUTC)
		if err != nil {
			return nil, fmt.Errorf("query materialized calendar items: %w", err)
		}
		for rows.Next() {
			var scheduleID string
			var original time.Time
			var item CalendarItem
			var status string
			var cancelledAt *time.Time
			if err := rows.Scan(&scheduleID, &original, &item.SessionID, &item.CircleID, &item.CircleName, &item.Title, &status, &item.StartsAt, &item.EndsAt, &item.PlanningTimezone, &cancelledAt); err != nil {
				rows.Close()
				return nil, fmt.Errorf("scan materialized calendar item: %w", err)
			}
			item = item.asOccurrence(scheduleID, original)
			item.State = calendarState(status, cancelledAt)
			items[item.OccurrenceKey] = item
		}
		if err := rows.Err(); err != nil {
			rows.Close()
			return nil, fmt.Errorf("query materialized calendar items: %w", err)
		}
		rows.Close()
	}
	result := make([]CalendarItem, 0, len(items))
	for _, item := range items {
		item.ViewerRole = roles[item.CircleID]
		result = append(result, item)
	}
	sort.Slice(result, func(i, j int) bool {
		if result[i].StartsAt.Equal(result[j].StartsAt) {
			return result[i].OccurrenceKey < result[j].OccurrenceKey
		}
		return result[i].StartsAt.Before(result[j].StartsAt)
	})
	return result, nil
}

// addOwnExcuses adds the viewer's requests in circles where they are currently
// a student.
func (s *CalendarService) addOwnExcuses(ctx context.Context, viewerID string, items []CalendarItem) error {
	keys := make([]string, 0, len(items))
	for _, item := range items {
		keys = append(keys, item.OccurrenceKey)
	}
	rows, err := s.pool.Query(ctx, calendarOwnExcusesQuery, viewerID, keys)
	if err != nil {
		return fmt.Errorf("query calendar excuses: %w", err)
	}
	excuses := map[string]CalendarExcuse{}
	var key string
	var excuse CalendarExcuse
	if _, err := pgx.ForEachRow(rows, []any{&key, &excuse.ID, &excuse.Status}, func() error {
		excuses[key] = excuse
		return nil
	}); err != nil {
		return fmt.Errorf("query calendar excuses: %w", err)
	}
	for i := range items {
		if own, ok := excuses[items[i].OccurrenceKey]; ok {
			items[i].ExcuseRequest = &own
		}
	}
	return nil
}

func calendarWarnings(items []CalendarItem) []OverlapWarning {
	intervals := eligibleOverlapIntervals(items)
	return evaluateOverlapWarnings(intervals, intervals)
}

// ErrInvalidCalendarMonth means the requested month is not YYYY-MM.
var ErrInvalidCalendarMonth = errors.New("invalid calendar month")

// ErrCalendarProfileNotFound means the actor has no stored timezone profile.
var ErrCalendarProfileNotFound = errors.New("calendar profile not found")

func revisionFor(records []RevisionRecord, version int) (RevisionRecord, bool) {
	for _, r := range records {
		if r.Version == version {
			return r, true
		}
	}
	return RevisionRecord{}, false
}
func revisionValues(records []RevisionRecord) []Revision {
	out := make([]Revision, len(records))
	for i := range records {
		out[i] = records[i].Revision
	}
	return out
}
func occurrenceKey(scheduleID string, date time.Time) string {
	return scheduleID + ":" + civilOf(date).Format(time.DateOnly)
}
func calendarState(status string, cancelledAt *time.Time) string {
	if cancelledAt != nil {
		return CalendarStateCancelled
	}
	switch status {
	case "active":
		return CalendarStateActive
	case "ended":
		return CalendarStateCompleted
	default:
		return CalendarStateScheduled
	}
}
func calendarSchedule(schedules []Schedule, id string) (Schedule, bool) {
	for _, schedule := range schedules {
		if schedule.ID == id {
			return schedule, true
		}
	}
	return Schedule{}, false
}
func occurrenceRevision(records []RevisionRecord, date time.Time) (RevisionRecord, bool) {
	revisions := revisionValues(records)
	selected, ok := SelectRevision(revisions, date)
	if !ok || len(selected.OccurrenceDates(date, date)) == 0 {
		return RevisionRecord{}, false
	}
	return revisionFor(records, selected.Version)
}
