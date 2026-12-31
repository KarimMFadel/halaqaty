package attendance

import (
	"context"
	"fmt"
	"slices"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/jackc/pgx/v5"
)

// Get returns one request to its student or the circle's current staff, and
// ErrExcuseNotFound to everyone else.
func (r *ExcuseRepository) Get(ctx context.Context, callerID, requestID string) (ExcuseRequest, error) {
	var request ExcuseRequest
	err := r.readSnapshot(ctx, func(tx pgx.Tx) error {
		var err error
		request, err = getExcuse(ctx, tx, callerID, requestID)
		return err
	})
	return request, err
}

// List returns one page of the circle's requests that the caller may read.
func (r *ExcuseRepository) List(ctx context.Context, callerID, circleID string, filter ExcuseFilter) (ExcuseRequestPage, error) {
	var requests []ExcuseRequest
	err := r.readSnapshot(ctx, func(tx pgx.Tx) error {
		var allowed bool
		if err := tx.QueryRow(ctx, mayListExcusesQuery, callerID, circleID).Scan(&allowed); err != nil {
			return fmt.Errorf("authorize excuse list: %w", err)
		}
		if !allowed {
			return ErrExcuseForbidden
		}
		var err error
		requests, err = loadExcuses(ctx, tx, listExcusesQuery, filter.args(callerID, circleID)...)
		return err
	})
	if err != nil {
		return ExcuseRequestPage{}, err
	}
	if len(requests) <= filter.Limit {
		return ExcuseRequestPage{Data: requests}, nil
	}
	last := requests[filter.Limit-1]
	next := ExcuseCursor{SubmittedAt: last.SubmittedAt, ID: last.ID}.String()
	return ExcuseRequestPage{Data: requests[:filter.Limit], NextCursor: &next}, nil
}

// ListPendingReviews returns the requests in the given circles that wait for the
// caller's decision, oldest first, and none where they are not staff. A request
// for a session that will not take place waits for nobody.
func (r *ExcuseRepository) ListPendingReviews(ctx context.Context, callerID string, circleIDs []string) ([]ExcuseRequest, error) {
	var requests []ExcuseRequest
	err := r.readSnapshot(ctx, func(tx pgx.Tx) error {
		var err error
		requests, err = loadExcuses(ctx, tx, listPendingReviewsQuery, callerID, circleIDs)
		return err
	})
	if err != nil {
		return nil, fmt.Errorf("list pending reviews: %w", err)
	}
	return slices.DeleteFunc(requests, func(request ExcuseRequest) bool { return !request.IsApplicable }), nil
}

// args asks for one extra row, which shows whether another page exists.
func (f ExcuseFilter) args(callerID, circleID string) []any {
	var status, sessionID, scheduleID, date, after, afterID any
	if f.Status != nil {
		status = string(*f.Status)
	}
	if f.Target != nil {
		sessionID, scheduleID, date = f.Target.args()
	}
	if f.After != nil {
		after, afterID = f.After.SubmittedAt, f.After.ID
	}
	return []any{callerID, circleID, status, sessionID, scheduleID, date, after, afterID, f.Limit + 1}
}

// readSnapshot keeps a request, its decisions, and its occurrence consistent.
func (r *ExcuseRepository) readSnapshot(ctx context.Context, read func(pgx.Tx) error) error {
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return fmt.Errorf("begin excuse read: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	return read(tx)
}

func getExcuse(ctx context.Context, tx pgx.Tx, callerID, requestID string) (ExcuseRequest, error) {
	requests, err := loadExcuses(ctx, tx, getExcuseQuery, callerID, requestID)
	if err != nil {
		return ExcuseRequest{}, err
	}
	if len(requests) == 0 {
		return ExcuseRequest{}, ErrExcuseNotFound
	}
	return requests[0], nil
}

// loadExcuses runs a projection query, then adds the plan of occurrences that
// have no session yet and the decision history.
func loadExcuses(ctx context.Context, tx pgx.Tx, sql string, args ...any) ([]ExcuseRequest, error) {
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, fmt.Errorf("read excuse requests: %w", err)
	}
	loaded, err := pgx.CollectRows(rows, scanExcuse)
	if err != nil {
		return nil, fmt.Errorf("read excuse requests: %w", err)
	}
	var unstarted []scheduling.OccurrenceRef
	ids := make([]string, 0, len(loaded))
	for _, row := range loaded {
		ids = append(ids, row.ID)
		if row.unstarted != nil {
			unstarted = append(unstarted, *row.unstarted)
		}
	}
	occurrences, err := scheduling.DescribeOccurrences(ctx, tx, unstarted)
	if err != nil {
		return nil, fmt.Errorf("describe excuse occurrences: %w", err)
	}
	decisions, err := loadExcuseDecisions(ctx, tx, ids)
	if err != nil {
		return nil, err
	}
	requests := make([]ExcuseRequest, 0, len(loaded))
	for _, row := range loaded {
		row.describe(occurrences)
		row.Decisions = append([]ExcuseDecision{}, decisions[row.ID]...)
		requests = append(requests, row.ExcuseRequest)
	}
	return requests, nil
}

// excuseRow is a request before its unstarted occurrence is described.
type excuseRow struct {
	ExcuseRequest
	unstarted *scheduling.OccurrenceRef
}

func (r *excuseRow) describe(occurrences map[string]scheduling.OccurrenceFacts) {
	if r.unstarted == nil {
		return
	}
	facts, known := occurrences[scheduling.OccurrenceKey(r.unstarted.ScheduleID, r.unstarted.OriginalLocalDate)]
	if known {
		r.SessionTitle, r.StartsAt, r.IsApplicable = &facts.Title, &facts.StartsAt, facts.Planned
	}
}

func scanExcuse(row pgx.CollectableRow) (excuseRow, error) {
	var request excuseRow
	var sessionID, scheduleID string
	var date *time.Time
	var hasSession, cancelled bool
	err := row.Scan(&request.ID, &request.CircleID, &request.CircleName, &request.StudentID, &request.StudentName,
		&sessionID, &scheduleID, &date, &request.Reason, &request.Status, &request.Version, &request.SubmittedAt,
		&hasSession, &request.SessionTitle, &request.StartsAt, &cancelled, &request.AttendanceStatus)
	if err != nil {
		return excuseRow{}, err
	}
	request.IsApplicable = hasSession && !cancelled
	if date == nil {
		request.Target.SessionID = &sessionID
		return request, nil
	}
	localDate := date.Format(time.DateOnly)
	request.Target.ScheduleID, request.Target.OriginalLocalDate = &scheduleID, &localDate
	if !hasSession {
		request.unstarted = &scheduling.OccurrenceRef{ScheduleID: scheduleID, OriginalLocalDate: *date}
	}
	return request, nil
}

func loadExcuseDecisions(ctx context.Context, tx pgx.Tx, requestIDs []string) (map[string][]ExcuseDecision, error) {
	rows, err := tx.Query(ctx, listExcuseDecisionsQuery, requestIDs)
	if err != nil {
		return nil, fmt.Errorf("list excuse decisions: %w", err)
	}
	decisions := make(map[string][]ExcuseDecision, len(requestIDs))
	var requestID string
	var decision ExcuseDecision
	if _, err := pgx.ForEachRow(rows, []any{&requestID, &decision.Decision, &decision.DecidedAt, &decision.DecidedByName}, func() error {
		decisions[requestID] = append(decisions[requestID], decision)
		return nil
	}); err != nil {
		return nil, fmt.Errorf("list excuse decisions: %w", err)
	}
	return decisions, nil
}
