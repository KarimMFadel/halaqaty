package progress

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// View is the breadth a caller requests. It is never proof of access.
type View string

// Requested views.
const (
	ViewCircle View = "circle"
	ViewAll    View = "all"
)

// Scope is what one caller may read about one student. Its fields are private
// so that only Self and Resolver can grant access; the zero value is denied.
type Scope struct {
	studentID string
	// circleID limits recitations and assessments; nil means every circle.
	circleID *string
	// attendanceCircleID limits attendance separately, because a teacher may
	// see recitations from other circles but never attendance.
	attendanceCircleID *string
	// accessUntil is when former staff left; nil means no cutoff.
	accessUntil *time.Time
	canAssess   bool
	// own marks a student's own records, which include their memberships.
	own bool
}

// Self is a student's own records, in one circle or in all of them. The caller
// must pass the authenticated user's ID.
func Self(studentID string, circleID *string) Scope {
	return Scope{studentID: studentID, circleID: circleID, attendanceCircleID: circleID, own: true}
}

// args returns the parameters of scopeCTE, followed by the query's own.
func (s Scope) args(extra ...any) ([]any, error) {
	if s.studentID == "" {
		return nil, ErrForbidden
	}
	return append([]any{s.studentID, s.circleID, s.attendanceCircleID, s.accessUntil}, extra...), nil
}

// StudentAccess asks to read one student's progress through a circle.
type StudentAccess struct {
	CallerID  string
	CircleID  string
	StudentID string
	View      View
}

// Resolver turns a request for a student's progress into a Scope.
type Resolver struct {
	pool *pgxpool.Pool
}

// NewResolver constructs the progress access resolver.
func NewResolver(pool *pgxpool.Pool) *Resolver { return &Resolver{pool: pool} }

// circleRelation is how the caller and the student relate to the path circle.
type circleRelation struct {
	staffRole        *string
	leftStaffAt      *time.Time
	isCurrentStudent bool
	isArchived       bool
}

const roleTeacher = "teacher"

// ResolveStudent decides what the caller may read. It returns ErrForbidden for
// anyone without access, and ErrNotFound only to current staff.
func (r *Resolver) ResolveStudent(ctx context.Context, access StudentAccess) (Scope, error) {
	if access.View != ViewCircle && access.View != ViewAll {
		return Scope{}, ErrForbidden
	}
	relation, err := r.relation(ctx, access)
	if err != nil {
		return Scope{}, err
	}
	circleID := &access.CircleID
	if access.View == ViewAll {
		circleID = nil
	}
	if access.CallerID == access.StudentID {
		return r.selfScope(ctx, access, Self(access.StudentID, circleID), relation)
	}
	scope := Scope{studentID: access.StudentID, circleID: circleID, attendanceCircleID: &access.CircleID}
	if relation.staffRole != nil {
		return r.currentStaffScope(ctx, scope, relation)
	}
	return r.formerStaffScope(ctx, scope, relation)
}

// selfScope treats an unrelated circle like a missing one, so that the answer
// does not reveal whether the circle exists.
func (r *Resolver) selfScope(ctx context.Context, access StudentAccess, scope Scope, relation circleRelation) (Scope, error) {
	if relation.staffRole == nil && !relation.isCurrentStudent {
		if _, err := r.requireRecord(ctx, Self(access.StudentID, &access.CircleID), ErrForbidden); err != nil {
			return Scope{}, err
		}
	}
	return scope, nil
}

func (r *Resolver) currentStaffScope(ctx context.Context, scope Scope, relation circleRelation) (Scope, error) {
	scope.canAssess = *relation.staffRole == roleTeacher && relation.isCurrentStudent && !relation.isArchived
	// Seeing other circles has the same conditions as assessing.
	if scope.circleID == nil && !scope.canAssess {
		return Scope{}, ErrForbidden
	}
	if relation.isCurrentStudent {
		return scope, nil
	}
	return r.requireRecord(ctx, scope, ErrNotFound)
}

func (r *Resolver) formerStaffScope(ctx context.Context, scope Scope, relation circleRelation) (Scope, error) {
	if relation.leftStaffAt == nil || scope.circleID == nil {
		return Scope{}, ErrForbidden
	}
	scope.accessUntil = relation.leftStaffAt
	return r.requireRecord(ctx, scope, ErrForbidden)
}

// requireRecord returns the scope only when it reveals something, so that a
// student's existence is not disclosed by an empty result.
func (r *Resolver) requireRecord(ctx context.Context, scope Scope, missing error) (Scope, error) {
	args, err := scope.args()
	if err != nil {
		return Scope{}, err
	}
	var visible bool
	if err := r.pool.QueryRow(ctx, hasVisibleRecordQuery, args...).Scan(&visible); err != nil {
		return Scope{}, fmt.Errorf("check visible progress records: %w", err)
	}
	if !visible {
		return Scope{}, missing
	}
	return scope, nil
}

func (r *Resolver) relation(ctx context.Context, access StudentAccess) (circleRelation, error) {
	var relation circleRelation
	err := r.pool.QueryRow(ctx, circleRelationQuery, access.CallerID, access.CircleID, access.StudentID).
		Scan(&relation.staffRole, &relation.leftStaffAt, &relation.isCurrentStudent, &relation.isArchived)
	if errors.Is(err, pgx.ErrNoRows) {
		return circleRelation{}, ErrForbidden
	}
	if err != nil {
		return circleRelation{}, fmt.Errorf("load progress circle relation: %w", err)
	}
	return relation, nil
}
