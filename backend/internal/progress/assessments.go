package progress

import (
	"context"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// AssessmentCommand is one teacher's decision on one student's Surah.
type AssessmentCommand struct {
	TeacherID      string
	CircleID       string
	StudentID      string
	SurahID        int
	Outcome        AssessmentOutcome
	IdempotencyKey string
}

// Assessor records memorization assessments.
type Assessor struct {
	pool     *pgxpool.Pool
	resolver *Resolver
}

// NewAssessor constructs the assessment writer.
func NewAssessor(pool *pgxpool.Pool) *Assessor {
	return &Assessor{pool: pool, resolver: NewResolver(pool)}
}

// Assess appends an assessment, or returns the first one when the same command
// is retried. A key reused for a different command returns ErrConflict. A retry
// needs the same access as the first attempt.
func (a *Assessor) Assess(ctx context.Context, command AssessmentCommand) (Assessment, error) {
	if !command.Outcome.valid() {
		return Assessment{}, ErrInvalidOutcome
	}
	scope, err := a.resolver.ResolveStudent(ctx, StudentAccess{
		CallerID: command.TeacherID, CircleID: command.CircleID, StudentID: command.StudentID, View: ViewCircle,
	})
	if err != nil {
		return Assessment{}, err
	}
	if !scope.canAssess {
		return Assessment{}, ErrForbidden
	}
	tx, err := a.pool.Begin(ctx)
	if err != nil {
		return Assessment{}, fmt.Errorf("begin surah assessment: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if err := lockStudentAccess(ctx, tx, lockedAccess{
		StaffID: command.TeacherID, CircleID: command.CircleID, StudentID: command.StudentID, StaffRoles: []string{"teacher"},
	}); err != nil {
		return Assessment{}, err
	}
	id, err := storeAssessment(ctx, tx, command)
	if err != nil {
		return Assessment{}, err
	}
	stored, err := queryRows(ctx, tx, scope, getAssessmentQuery, pgx.RowToStructByPos[Assessment], id)
	if err != nil {
		return Assessment{}, fmt.Errorf("load surah assessment: %w", err)
	}
	if len(stored) != 1 {
		return Assessment{}, fmt.Errorf("load surah assessment: %d rows", len(stored))
	}
	if err := tx.Commit(ctx); err != nil {
		return Assessment{}, fmt.Errorf("commit surah assessment: %w", err)
	}
	return stored[0], nil
}

func (o AssessmentOutcome) valid() bool {
	return o == OutcomeMemorized || o == OutcomeNeedsRevision || o == OutcomeDeferred
}

// lockedAccess names a member of staff, in one of the given roles, and a student
// of the same active circle.
type lockedAccess struct {
	StaffID, CircleID, StudentID string
	StaffRoles                   []string
}

// lockStudentAccess checks that access and holds its conditions until commit, so
// a removal, role change, or archive that is in progress decides first. It locks
// accounts, then the circle, then memberships, in the same order as account
// closure and membership changes.
func lockStudentAccess(ctx context.Context, tx pgx.Tx, access lockedAccess) error {
	accounts, err := tx.Exec(ctx, lockAccountsQuery, []string{access.StaffID, access.StudentID})
	if err != nil {
		return fmt.Errorf("lock accounts: %w", err)
	}
	memberships, err := tx.Exec(ctx, lockMembershipsQuery, access.CircleID, access.StaffID, access.StudentID, access.StaffRoles)
	if err != nil {
		return fmt.Errorf("lock memberships: %w", err)
	}
	if accounts.RowsAffected() != 2 || memberships.RowsAffected() != 1 {
		return ErrForbidden
	}
	return nil
}

// storeAssessment returns the ID of the new row or of the row that the same
// command already created.
func storeAssessment(ctx context.Context, tx pgx.Tx, command AssessmentCommand) (string, error) {
	args := []any{command.StudentID, command.CircleID, command.SurahID, command.Outcome, command.TeacherID, command.IdempotencyKey}
	var id string
	err := tx.QueryRow(ctx, insertAssessmentQuery, args...).Scan(&id)
	if err == nil {
		return id, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return "", fmt.Errorf("append surah assessment: %w", err)
	}
	err = tx.QueryRow(ctx, findRepeatedAssessmentQuery, args...).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrConflict
	}
	if err != nil {
		return "", fmt.Errorf("find repeated surah assessment: %w", err)
	}
	return id, nil
}
