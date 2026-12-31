package progress

import (
	"context"
	"errors"
	"fmt"
	"slices"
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
	// circleStudents replaces studentID inside a CircleScope.
	circleStudents []string
}

// CircleScope is what one staff member may read about the students of one
// circle. It is a separate type so that it cannot reach a student's reads.
type CircleScope struct{ scope Scope }

// Self is a student's own records, in one circle or in all of them. The caller
// must pass the authenticated user's ID.
func Self(studentID string, circleID *string) Scope {
	return Scope{studentID: studentID, circleID: circleID, attendanceCircleID: circleID, own: true}
}

// args returns the parameters of scopeCTE, followed by the query's own.
func (s Scope) args(extra ...any) ([]any, error) {
	students := s.circleStudents
	if s.studentID != "" {
		students = []string{s.studentID}
	}
	if students == nil {
		return nil, ErrForbidden
	}
	return append([]any{students, s.circleID, s.attendanceCircleID, s.accessUntil}, extra...), nil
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
	relation, err := r.relation(ctx, access.CallerID, access.CircleID, &access.StudentID)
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

// ResolveCircle decides whether the caller may read a circle's lists: current
// staff without a cutoff, former staff up to when they left, and nobody else.
func (r *Resolver) ResolveCircle(ctx context.Context, callerID, circleID string) (CircleScope, error) {
	relation, err := r.relation(ctx, callerID, circleID, nil)
	if err != nil {
		return CircleScope{}, err
	}
	if relation.staffRole == nil && relation.leftStaffAt == nil {
		return CircleScope{}, ErrForbidden
	}
	var accessUntil *time.Time
	if relation.staffRole == nil {
		accessUntil = relation.leftStaffAt
	}
	return r.circleScope(ctx, circleID, accessUntil)
}

// ResolveActiveCircle decides whether the caller may read a circle's lists as
// its current staff. Unlike ResolveCircle it refuses former staff, and everyone
// in an archived circle.
func (r *Resolver) ResolveActiveCircle(ctx context.Context, callerID, circleID string) (CircleScope, error) {
	relation, err := r.relation(ctx, callerID, circleID, nil)
	if err != nil {
		return CircleScope{}, err
	}
	if relation.staffRole == nil || relation.isArchived {
		return CircleScope{}, ErrForbidden
	}
	return r.circleScope(ctx, circleID, nil)
}

// StaffScope is what one staff member may read about all their active circles
// together. Only ResolveStaffCircles grants it.
type StaffScope struct{ circles []StaffCircle }

// StaffCircle is an active circle that the caller teaches or supervises.
type StaffCircle struct {
	ID        string
	Name      string
	IsTeacher bool
}

// Circles lists the circles in the order the caller joined them.
func (s StaffScope) Circles() []StaffCircle { return slices.Clone(s.circles) }

func (s StaffScope) circleIDs() []string {
	ids := make([]string, len(s.circles))
	for i, circle := range s.circles {
		ids[i] = circle.ID
	}
	return ids
}

func (s StaffScope) teaches(circleID string) bool {
	return slices.ContainsFunc(s.circles, func(c StaffCircle) bool { return c.ID == circleID && c.IsTeacher })
}

// ResolveStaffCircles finds the active circles that the caller is current staff
// of, on the terms of ResolveActiveCircle. The scope is empty when there are none.
func (r *Resolver) ResolveStaffCircles(ctx context.Context, callerID string) (StaffScope, error) {
	rows, err := r.pool.Query(ctx, listStaffCirclesQuery, callerID)
	if err != nil {
		return StaffScope{}, fmt.Errorf("list staff circles: %w", err)
	}
	circles, err := pgx.CollectRows(rows, pgx.RowToStructByPos[StaffCircle])
	if err != nil {
		return StaffScope{}, fmt.Errorf("read staff circles: %w", err)
	}
	return StaffScope{circles: circles}, nil
}

func (r *Resolver) circleScope(ctx context.Context, circleID string, accessUntil *time.Time) (CircleScope, error) {
	scope := Scope{circleID: &circleID, attendanceCircleID: &circleID, accessUntil: accessUntil}
	rows, err := r.pool.Query(ctx, circleStudentIDsQuery, circleID)
	if err != nil {
		return CircleScope{}, fmt.Errorf("list progress circle students: %w", err)
	}
	if scope.circleStudents, err = pgx.CollectRows(rows, pgx.RowTo[string]); err != nil {
		return CircleScope{}, fmt.Errorf("read progress circle students: %w", err)
	}
	return CircleScope{scope: scope}, nil
}

// FormerCircles lists the circles where the caller keeps former-staff access,
// under the same condition as a former-staff scope.
func (r *Resolver) FormerCircles(ctx context.Context, callerID string) (FormerCircleList, error) {
	rows, err := r.pool.Query(ctx, listFormerCirclesQuery, callerID)
	if err != nil {
		return FormerCircleList{}, fmt.Errorf("list former circles: %w", err)
	}
	circles, err := pgx.CollectRows(rows, pgx.RowToStructByPos[FormerCircle])
	if err != nil {
		return FormerCircleList{}, fmt.Errorf("read former circles: %w", err)
	}
	return FormerCircleList{Data: circles}, nil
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

// relation loads how the caller relates to a circle, and to one student when
// studentID is set.
func (r *Resolver) relation(ctx context.Context, callerID, circleID string, studentID *string) (circleRelation, error) {
	var relation circleRelation
	err := r.pool.QueryRow(ctx, circleRelationQuery, callerID, circleID, studentID).
		Scan(&relation.staffRole, &relation.leftStaffAt, &relation.isCurrentStudent, &relation.isArchived)
	if errors.Is(err, pgx.ErrNoRows) {
		return circleRelation{}, ErrForbidden
	}
	if err != nil {
		return circleRelation{}, fmt.Errorf("load progress circle relation: %w", err)
	}
	return relation, nil
}
