package attendance

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/jackc/pgx/v5"
)

// excuseSubject is what never changes about a request.
type excuseSubject struct {
	circleID  string
	studentID string
	key       ExcuseKey
}

// excuseScope is what one transaction locked and then read. It stays true
// until the transaction ends.
type excuseScope struct {
	excuseSubject
	// sessionID is empty while a recurring occurrence has no session.
	sessionID     string
	sessionStatus string
	cancelled     bool
	archived      bool
	openAccounts  map[string]bool
	roles         map[string]string
	reviewers     []string
}

func lockExcuseRequestScope(ctx context.Context, tx pgx.Tx, requestID, actorID string) (excuseScope, error) {
	var subject excuseSubject
	var date *time.Time
	err := tx.QueryRow(ctx, excuseSubjectQuery, requestID).Scan(&subject.circleID, &subject.studentID, &subject.key.SessionID, &subject.key.ScheduleID, &date)
	if errors.Is(err, pgx.ErrNoRows) {
		return excuseScope{}, ErrExcuseNotFound
	}
	if err != nil {
		return excuseScope{}, fmt.Errorf("load excuse subject: %w", err)
	}
	if date != nil {
		subject.key.Date = *date
	}
	return lockExcuseScope(ctx, tx, subject, actorID)
}

// lockExcuseScope takes the shared locks of every excuse command: the session
// when one exists, the accounts in ID order, the circle, and the memberships.
// The circle lock also holds back session starts, schedule edits, membership
// changes, and archiving until the command commits.
func lockExcuseScope(ctx context.Context, tx pgx.Tx, subject excuseSubject, actorID string) (excuseScope, error) {
	scope := excuseScope{excuseSubject: subject, openAccounts: map[string]bool{}, roles: map[string]string{}}
	if err := scope.lockSession(ctx, tx); err != nil {
		return excuseScope{}, err
	}
	if err := scope.lockAccounts(ctx, tx, actorID); err != nil {
		return excuseScope{}, err
	}
	err := tx.QueryRow(ctx, lockExcuseCircleQuery, subject.circleID).Scan(&scope.archived)
	if errors.Is(err, pgx.ErrNoRows) {
		return excuseScope{}, ErrExcuseForbidden
	}
	if err != nil {
		return excuseScope{}, fmt.Errorf("lock excuse circle: %w", err)
	}
	if err := scope.lockMembers(ctx, tx, actorID); err != nil {
		return excuseScope{}, err
	}
	if err := scope.loadSessionFacts(ctx, tx); err != nil {
		return excuseScope{}, err
	}
	return scope, nil
}

func (s *excuseScope) lockSession(ctx context.Context, tx pgx.Tx) error {
	var lock pgx.Row
	if s.key.SessionID != "" {
		lock = tx.QueryRow(ctx, lockExcuseSessionQuery, s.key.SessionID, s.circleID)
	} else {
		lock = tx.QueryRow(ctx, lockExcuseOccurrenceSessionQuery, s.key.ScheduleID, s.key.Date, s.circleID)
	}
	if err := lock.Scan(&s.sessionID); err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return fmt.Errorf("lock excuse session: %w", err)
	}
	return nil
}

func (s *excuseScope) lockAccounts(ctx context.Context, tx pgx.Tx, actorID string) error {
	staff, err := collectIDs(ctx, tx, excuseStaffQuery, s.circleID)
	if err != nil {
		return fmt.Errorf("list excuse reviewers: %w", err)
	}
	accounts, err := collectIDs(ctx, tx, lockExcuseAccountsQuery, append(staff, s.studentID, actorID))
	if err != nil {
		return fmt.Errorf("lock excuse accounts: %w", err)
	}
	for _, id := range accounts {
		s.openAccounts[id] = true
	}
	return nil
}

func (s *excuseScope) lockMembers(ctx context.Context, tx pgx.Tx, actorID string) error {
	rows, err := tx.Query(ctx, lockExcuseMembersQuery, s.circleID, []string{s.studentID, actorID})
	if err != nil {
		return fmt.Errorf("lock excuse memberships: %w", err)
	}
	var userID, role string
	if _, err := pgx.ForEachRow(rows, []any{&userID, &role}, func() error {
		s.roles[userID] = role
		return nil
	}); err != nil {
		return fmt.Errorf("lock excuse memberships: %w", err)
	}
	// Read again: the staff may have changed before the circle lock.
	if s.reviewers, err = collectIDs(ctx, tx, excuseStaffQuery, s.circleID); err != nil {
		return fmt.Errorf("list excuse reviewers: %w", err)
	}
	return nil
}

// loadSessionFacts also turns the session of a recurring occurrence into its
// schedule key, so one occurrence has one request.
func (s *excuseScope) loadSessionFacts(ctx context.Context, tx pgx.Tx) error {
	if s.sessionID == "" && s.key.SessionID != "" {
		return nil
	}
	if s.sessionID == "" {
		var started bool
		if err := tx.QueryRow(ctx, excuseOccurrenceHasSessionQuery, s.key.ScheduleID, s.key.Date, s.circleID).Scan(&started); err != nil {
			return fmt.Errorf("recheck excuse occurrence: %w", err)
		}
		if started {
			return errOccurrenceStarted
		}
		return nil
	}
	var scheduleID string
	var date *time.Time
	if err := tx.QueryRow(ctx, excuseSessionFactsQuery, s.sessionID).Scan(&s.sessionStatus, &scheduleID, &date, &s.cancelled); err != nil {
		return fmt.Errorf("load excuse session: %w", err)
	}
	if scheduleID != "" && date != nil {
		s.key = ExcuseKey{ScheduleID: scheduleID, Date: *date}
	}
	return nil
}

func (s *excuseScope) studentMayWrite() bool {
	return s.openAccounts[s.studentID] && s.roles[s.studentID] == "student" && !s.archived
}

func (s *excuseScope) reviews(userID string) bool {
	return s.openAccounts[userID] && canReviewAttendance(s.roles[userID])
}

// stillPlanned reports whether the occurrence exists and is not cancelled.
func (s *excuseScope) stillPlanned(ctx context.Context, tx pgx.Tx) (bool, error) {
	if s.sessionID != "" {
		return !s.cancelled, nil
	}
	if s.key.SessionID != "" {
		return false, nil
	}
	occurrences, err := scheduling.DescribeOccurrences(ctx, tx, []scheduling.OccurrenceRef{{ScheduleID: s.key.ScheduleID, OriginalLocalDate: s.key.Date}})
	if err != nil {
		return false, fmt.Errorf("describe excuse occurrence: %w", err)
	}
	facts := occurrences[scheduling.OccurrenceKey(s.key.ScheduleID, s.key.Date)]
	return facts.Planned && facts.CircleID == s.circleID, nil
}

// excusable reports whether the student may explain an absence here: the
// occurrence is planned and, once the session ended, they are on its roster.
func (s *excuseScope) excusable(ctx context.Context, tx pgx.Tx) (bool, error) {
	planned, err := s.stillPlanned(ctx, tx)
	if err != nil || !planned || s.sessionStatus != "ended" {
		return planned, err
	}
	attendance, err := s.lockAttendance(ctx, tx)
	return attendance != nil, err
}

// lockAttendance returns nil until the student's attendance is finalized.
func (s *excuseScope) lockAttendance(ctx context.Context, tx pgx.Tx) (*excuseAttendance, error) {
	if s.sessionID == "" {
		return nil, nil
	}
	var effective, base string
	err := tx.QueryRow(ctx, lockExcuseAttendanceQuery, s.sessionID, s.studentID).Scan(&effective, &base)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("lock excused attendance: %w", err)
	}
	var before string
	if err := tx.QueryRow(ctx, statusBeforeExcusedQuery, s.sessionID, s.studentID, base).Scan(&before); err != nil {
		return nil, fmt.Errorf("load status before excuse: %w", err)
	}
	return &excuseAttendance{effective: Status(effective), beforeExcused: Status(before)}, nil
}

func collectIDs(ctx context.Context, tx pgx.Tx, sql string, args ...any) ([]string, error) {
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[string])
}
