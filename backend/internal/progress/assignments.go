package progress

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

// ErrInvalidRange means an assigned range leaves the Quran or ends before it
// starts.
var ErrInvalidRange = errors.New("invalid assigned range")

// assignmentParts lists the round types that a next assignment can hold, in
// the order shown. Changes are written in this order, so that two people
// changing the same student cannot deadlock.
var assignmentParts = []queue.RoundType{queue.RoundTypeNewMemorization, queue.RoundTypeRevision, queue.RoundTypeOldRevision}

// AssignedRange is a queue.QuranRange whose end Surah is left out of the wire
// shape when the range stays in one Surah.
type AssignedRange struct {
	SurahID   int  `json:"surah_id"`
	FromAyah  int  `json:"from_ayah"`
	ToSurahID *int `json:"to_surah_id,omitempty"`
	ToAyah    int  `json:"to_ayah"`
}

// AssignmentPart is one open part of a student's next assignment. Rest is what
// is left once some of it was recited; it is worked out, never stored.
type AssignmentPart struct {
	Part  queue.RoundType `json:"part"`
	Range AssignedRange   `json:"range"`
	Rest  *AssignedRange  `json:"rest,omitempty"`
	SetAt time.Time       `json:"set_at"`
}

// MyAssignment is what the caller prepares for one circle.
type MyAssignment struct {
	CircleID   string           `json:"circle_id"`
	CircleName string           `json:"circle_name"`
	Parts      []AssignmentPart `json:"parts"`
}

// MyAssignmentList holds one entry per circle with an open part.
type MyAssignmentList struct {
	Data []MyAssignment `json:"data"`
}

// StudentAssignment is what one student of a circle prepares.
type StudentAssignment struct {
	StudentID string           `json:"student_id"`
	Parts     []AssignmentPart `json:"parts"`
}

// StudentAssignmentList holds every current student of a circle.
type StudentAssignmentList struct {
	Data []StudentAssignment `json:"data"`
}

// AssignmentCommand changes the named parts. A nil range clears its part.
type AssignmentCommand struct {
	StaffID   string
	CircleID  string
	StudentID string
	Parts     map[queue.RoundType]*AssignedRange
}

// Assignments stores what each student prepares for next time (ADR-044).
type Assignments struct {
	pool *pgxpool.Pool
}

// NewAssignments constructs the next-assignment store.
func NewAssignments(pool *pgxpool.Pool) *Assignments {
	return &Assignments{pool: pool}
}

// ListMine returns the student's open parts, by circle name.
func (a *Assignments) ListMine(ctx context.Context, studentID string) (MyAssignmentList, error) {
	open, err := listOpenParts(ctx, a.pool, nil, &studentID)
	if err != nil {
		return MyAssignmentList{}, err
	}
	list := MyAssignmentList{Data: []MyAssignment{}}
	for _, part := range open {
		last := len(list.Data) - 1
		if last < 0 || list.Data[last].CircleID != part.circleID {
			list.Data = append(list.Data, MyAssignment{CircleID: part.circleID, CircleName: part.circleName})
			last++
		}
		list.Data[last].Parts = append(list.Data[last].Parts, part.AssignmentPart)
	}
	return list, nil
}

// ListCircle returns every current student with their open parts. Only current
// staff may ask: former staff keep older progress, but not assignments.
func (a *Assignments) ListCircle(ctx context.Context, callerID, circleID string) (StudentAssignmentList, error) {
	var students []string
	err := a.pool.QueryRow(ctx, circleStudentsForStaffQuery, callerID, circleID).Scan(&students)
	if errors.Is(err, pgx.ErrNoRows) {
		return StudentAssignmentList{}, ErrForbidden
	}
	if err != nil {
		return StudentAssignmentList{}, fmt.Errorf("list students for assignments: %w", err)
	}
	open, err := listOpenParts(ctx, a.pool, &circleID, nil)
	if err != nil {
		return StudentAssignmentList{}, err
	}
	parts := map[string][]AssignmentPart{}
	for _, part := range open {
		parts[part.studentID] = append(parts[part.studentID], part.AssignmentPart)
	}
	list := StudentAssignmentList{Data: make([]StudentAssignment, len(students))}
	for i, studentID := range students {
		list.Data[i] = newStudentAssignment(studentID, parts[studentID])
	}
	return list, nil
}

// Update changes the named parts together and returns what is open afterwards.
func (a *Assignments) Update(ctx context.Context, command AssignmentCommand) (StudentAssignment, error) {
	for _, assigned := range command.Parts {
		if assigned != nil && queue.QuranRange(*assigned).Validate() != nil {
			return StudentAssignment{}, ErrInvalidRange
		}
	}
	tx, err := a.pool.Begin(ctx)
	if err != nil {
		return StudentAssignment{}, fmt.Errorf("begin assignment change: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if err := lockStudentAccess(ctx, tx, lockedAccess{
		StaffID: command.StaffID, CircleID: command.CircleID, StudentID: command.StudentID, StaffRoles: []string{"teacher", "supervisor"},
	}); err != nil {
		return StudentAssignment{}, err
	}
	if err := storeAssignment(ctx, tx, command); err != nil {
		return StudentAssignment{}, err
	}
	open, err := listOpenParts(ctx, tx, &command.CircleID, &command.StudentID)
	if err != nil {
		return StudentAssignment{}, err
	}
	if err := tx.Commit(ctx); err != nil {
		return StudentAssignment{}, fmt.Errorf("commit assignment change: %w", err)
	}
	var parts []AssignmentPart
	for _, part := range open {
		parts = append(parts, part.AssignmentPart)
	}
	return newStudentAssignment(command.StudentID, parts), nil
}

func newStudentAssignment(studentID string, parts []AssignmentPart) StudentAssignment {
	if parts == nil {
		parts = []AssignmentPart{}
	}
	return StudentAssignment{StudentID: studentID, Parts: parts}
}

func isAssignmentPart(part queue.RoundType) bool {
	return slices.Contains(assignmentParts, part)
}

func storeAssignment(ctx context.Context, tx pgx.Tx, command AssignmentCommand) error {
	for _, part := range assignmentParts {
		assigned, named := command.Parts[part]
		if !named {
			continue
		}
		query, args := clearAssignmentPartQuery, []any{command.CircleID, command.StudentID, part}
		if assigned != nil {
			toSurahID := assigned.ToSurahID
			if toSurahID != nil && *toSurahID == assigned.SurahID {
				toSurahID = nil
			}
			query, args = setAssignmentPartQuery, append(args, assigned.SurahID, assigned.FromAyah, toSurahID, assigned.ToAyah)
		}
		if _, err := tx.Exec(ctx, query, args...); err != nil {
			return fmt.Errorf("store assignment part: %w", err)
		}
	}
	return nil
}

type openPart struct {
	AssignmentPart
	circleID, circleName, studentID string
}

// rowsQuerier is a pool or a transaction.
type rowsQuerier interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
}

func listOpenParts(ctx context.Context, db rowsQuerier, circleID, studentID *string) ([]openPart, error) {
	rows, err := db.Query(ctx, listOpenPartsQuery, circleID, studentID)
	if err != nil {
		return nil, fmt.Errorf("list open assignment parts: %w", err)
	}
	open, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (openPart, error) {
		var part openPart
		var rest AssignedRange
		var partlyRecited bool
		err := row.Scan(&part.circleID, &part.circleName, &part.studentID, &part.Part, &part.SetAt,
			&part.Range.SurahID, &part.Range.FromAyah, &part.Range.ToSurahID, &part.Range.ToAyah,
			&partlyRecited, &rest.SurahID, &rest.FromAyah, &rest.ToSurahID, &rest.ToAyah)
		if partlyRecited {
			part.Rest = &rest
		}
		return part, err
	})
	if err != nil {
		return nil, fmt.Errorf("read open assignment parts: %w", err)
	}
	return open, nil
}
