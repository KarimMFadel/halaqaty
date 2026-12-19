package attendance

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// errOccurrenceStarted means a recurring occurrence got its session while the
// transaction waited. The transaction runs again and locks that session.
var errOccurrenceStarted = errors.New("occurrence started during the excuse transaction")

// ExcuseRepository persists excuse requests and decisions.
type ExcuseRepository struct {
	pool               *pgxpool.Pool
	wrapNotificationTx func(pgx.Tx) pgx.Tx
}

// NewExcuseRepository constructs an excuse repository on a pgx pool.
func NewExcuseRepository(pool *pgxpool.Pool) *ExcuseRepository { return &ExcuseRepository{pool: pool} }

// SetNotificationTransactionWrapper enables post-commit notification signals.
func (r *ExcuseRepository) SetNotificationTransactionWrapper(wrap func(pgx.Tx) pgx.Tx) {
	r.wrapNotificationTx = wrap
}

// transact commits one excuse command. It runs the command again once after a
// deadlock, and once more when the occurrence started while it waited.
func (r *ExcuseRepository) transact(ctx context.Context, command func(pgx.Tx) (ExcuseRequest, error)) (ExcuseRequest, error) {
	return retryDeadlock(func() (ExcuseRequest, error) {
		request, err := r.transactOnce(ctx, command)
		if errors.Is(err, errOccurrenceStarted) {
			return r.transactOnce(ctx, command)
		}
		return request, err
	})
}

func (r *ExcuseRepository) transactOnce(ctx context.Context, command func(pgx.Tx) (ExcuseRequest, error)) (ExcuseRequest, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return ExcuseRequest{}, fmt.Errorf("begin excuse command: %w", err)
	}
	if r.wrapNotificationTx != nil {
		tx = r.wrapNotificationTx(tx)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	request, err := command(tx)
	if err != nil {
		return ExcuseRequest{}, err
	}
	if err := tx.Commit(ctx); err != nil {
		return ExcuseRequest{}, fmt.Errorf("commit excuse command: %w", err)
	}
	return request, nil
}

// Submit creates the caller's request for one occurrence and notifies the
// circle's staff. Submitting the same reason again returns the existing request.
func (r *ExcuseRepository) Submit(ctx context.Context, submission ExcuseSubmission) (ExcuseRequest, error) {
	return r.transact(ctx, func(tx pgx.Tx) (ExcuseRequest, error) {
		scope, err := lockExcuseScope(ctx, tx, excuseSubject{circleID: submission.CircleID, studentID: submission.StudentID, key: submission.Target}, submission.StudentID)
		if err != nil {
			return ExcuseRequest{}, err
		}
		if !scope.studentMayWrite() {
			return ExcuseRequest{}, ErrExcuseForbidden
		}
		requestID, err := scope.findOrCreateRequest(ctx, tx, submission.Reason)
		if err != nil {
			return ExcuseRequest{}, err
		}
		return getExcuse(ctx, tx, submission.StudentID, requestID)
	})
}

// Edit replaces the caller's reason. After a rejection it also returns the
// request to pending and notifies the circle's staff again.
func (r *ExcuseRepository) Edit(ctx context.Context, edit ExcuseEdit) (ExcuseRequest, error) {
	return r.transact(ctx, func(tx pgx.Tx) (ExcuseRequest, error) {
		scope, err := lockExcuseRequestScope(ctx, tx, edit.RequestID, edit.ActorID)
		if err != nil {
			return ExcuseRequest{}, err
		}
		if edit.ActorID != scope.studentID && !scope.reviews(edit.ActorID) {
			return ExcuseRequest{}, ErrExcuseNotFound
		}
		if edit.ActorID != scope.studentID || !scope.studentMayWrite() {
			return ExcuseRequest{}, ErrExcuseForbidden
		}
		status, version, err := lockExcuseRequest(ctx, tx, edit.RequestID)
		if err != nil {
			return ExcuseRequest{}, err
		}
		excusable, err := scope.excusable(ctx, tx)
		if err != nil {
			return ExcuseRequest{}, err
		}
		if status == ExcuseApproved || version != edit.ExpectedVersion || !excusable {
			return ExcuseRequest{}, ErrExcuseConflict
		}
		if err := scope.replaceReason(ctx, tx, edit, status); err != nil {
			return ExcuseRequest{}, err
		}
		return getExcuse(ctx, tx, edit.ActorID, edit.RequestID)
	})
}

// Decide records a reviewer's decision, applies its attendance change, and
// notifies the student. A decision already in effect changes nothing.
func (r *ExcuseRepository) Decide(ctx context.Context, verdict ExcuseVerdict) (ExcuseRequest, error) {
	return r.transact(ctx, func(tx pgx.Tx) (ExcuseRequest, error) {
		scope, err := lockExcuseRequestScope(ctx, tx, verdict.RequestID, verdict.ActorID)
		if err != nil {
			return ExcuseRequest{}, err
		}
		if verdict.ActorID == scope.studentID {
			return ExcuseRequest{}, ErrExcuseForbidden
		}
		if !scope.reviews(verdict.ActorID) {
			return ExcuseRequest{}, ErrExcuseNotFound
		}
		if err := scope.decide(ctx, tx, verdict); err != nil {
			return ExcuseRequest{}, err
		}
		return getExcuse(ctx, tx, verdict.ActorID, verdict.RequestID)
	})
}

// findOrCreateRequest returns the student's one request for the occurrence.
func (s *excuseScope) findOrCreateRequest(ctx context.Context, tx pgx.Tx, reason string) (string, error) {
	requestID, err := s.findRequest(ctx, tx, reason)
	if !errors.Is(err, pgx.ErrNoRows) {
		return requestID, err
	}
	excusable, err := s.excusable(ctx, tx)
	if err != nil {
		return "", err
	}
	if !excusable {
		return "", ErrExcuseNotFound
	}
	sessionID, scheduleID, date := s.key.args()
	err = tx.QueryRow(ctx, insertExcuseRequestQuery, s.circleID, s.studentID, sessionID, scheduleID, date, reason).Scan(&requestID)
	if errors.Is(err, pgx.ErrNoRows) {
		// The same student submitted at the same moment and committed first.
		return s.findRequest(ctx, tx, reason)
	}
	if err != nil {
		return "", fmt.Errorf("insert excuse request: %w", err)
	}
	return requestID, notifyReviewers(ctx, tx, s.reviewers, requestID, 1)
}

// findRequest returns pgx.ErrNoRows when the student has no request here, and
// ErrExcuseExists when it holds another reason.
func (s *excuseScope) findRequest(ctx context.Context, tx pgx.Tx, reason string) (string, error) {
	sessionID, scheduleID, date := s.key.args()
	var requestID, storedReason string
	if err := tx.QueryRow(ctx, findExcuseByTargetQuery, s.studentID, sessionID, scheduleID, date).Scan(&requestID, &storedReason); err != nil {
		return "", fmt.Errorf("find excuse request: %w", err)
	}
	if storedReason != reason {
		return "", ErrExcuseExists
	}
	return requestID, nil
}

func (s *excuseScope) replaceReason(ctx context.Context, tx pgx.Tx, edit ExcuseEdit, status ExcuseStatus) error {
	if status != ExcuseRejected {
		if _, err := tx.Exec(ctx, replacePendingReasonQuery, edit.RequestID, edit.Reason); err != nil {
			return fmt.Errorf("replace excuse reason: %w", err)
		}
		return nil
	}
	if _, err := tx.Exec(ctx, explainAgainQuery, edit.RequestID, edit.Reason); err != nil {
		return fmt.Errorf("explain excuse again: %w", err)
	}
	return notifyReviewers(ctx, tx, s.reviewers, edit.RequestID, edit.ExpectedVersion+1)
}

func (s *excuseScope) decide(ctx context.Context, tx pgx.Tx, verdict ExcuseVerdict) error {
	status, version, err := lockExcuseRequest(ctx, tx, verdict.RequestID)
	if err != nil {
		return err
	}
	attendance, err := s.lockAttendance(ctx, tx)
	if err != nil {
		return err
	}
	effect, settled := decideExcuse(status, verdict.Decision, attendance)
	if settled {
		return nil
	}
	planned, err := s.stillPlanned(ctx, tx)
	if err != nil {
		return err
	}
	if s.archived || !planned || version != verdict.ExpectedVersion {
		return ErrExcuseConflict
	}
	var decisionID string
	if err := tx.QueryRow(ctx, insertExcuseDecisionQuery, verdict.RequestID, string(verdict.Decision), verdict.ActorID).Scan(&decisionID); err != nil {
		return fmt.Errorf("insert excuse decision: %w", err)
	}
	if _, err := tx.Exec(ctx, updateExcuseStatusQuery, verdict.RequestID, string(verdict.Decision)); err != nil {
		return fmt.Errorf("update excuse status: %w", err)
	}
	if effect != nil {
		if err := s.correctAttendance(ctx, tx, verdict.ActorID, decisionID, *effect); err != nil {
			return err
		}
	}
	if !s.openAccounts[s.studentID] {
		return nil
	}
	return notifyStudent(ctx, tx, s.studentID, verdict.RequestID, decisionID)
}

func (s *excuseScope) correctAttendance(ctx context.Context, tx pgx.Tx, actorID, decisionID string, effect excuseEffect) error {
	if _, err := tx.Exec(ctx, insertExcuseCorrectionQuery, s.sessionID, s.studentID, actorID, effect.reason, string(effect.from), string(effect.to), decisionID); err != nil {
		return fmt.Errorf("append excuse correction: %w", err)
	}
	if _, err := tx.Exec(ctx, updateEffectiveAttendanceQuery, s.sessionID, s.studentID, string(effect.to)); err != nil {
		return fmt.Errorf("update excused attendance: %w", err)
	}
	return nil
}

func lockExcuseRequest(ctx context.Context, tx pgx.Tx, requestID string) (ExcuseStatus, int64, error) {
	var status string
	var version int64
	if err := tx.QueryRow(ctx, lockExcuseRequestQuery, requestID).Scan(&status, &version); err != nil {
		return "", 0, fmt.Errorf("lock excuse request: %w", err)
	}
	return ExcuseStatus(status), version, nil
}

// args returns the three target columns, with null for the unused ones.
func (k ExcuseKey) args() (sessionID, scheduleID, date any) {
	if k.SessionID != "" {
		return k.SessionID, nil, nil
	}
	return nil, k.ScheduleID, k.Date
}
