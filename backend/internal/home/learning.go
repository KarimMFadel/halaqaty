package home

import (
	"context"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
)

func (s *Service) learning(ctx context.Context, userID string, f facts) (*Learning, error) {
	side := &Learning{
		Session:     nextSession(f, f.learning),
		SessionDays: sessionDays(f, f.learning),
	}
	if side.Session != nil {
		side.Session.ExcuseStatus = findOwnExcuse(*side.Session, f.window.Items)
	}
	assignment := chooseAssignment(f.assignments, side.Session)
	var parts []progress.AssignmentPart
	if assignment != nil {
		parts = assignment.Parts
	}
	records, err := s.from.Records.StudentHome(ctx, userID, parts)
	if err != nil {
		return nil, fmt.Errorf("home recitations: %w", err)
	}
	side.StudentHome = records
	if assignment != nil {
		side.Assignment = &Assignment{MyAssignment: *assignment}
		if records.CompletesSurahID != 0 {
			side.Assignment.CompletesSurahID = &records.CompletesSurahID
		}
	}
	return side, nil
}

// chooseAssignment takes the session's circle, or without a session the circle
// whose assignment changed last.
func chooseAssignment(assignments []progress.MyAssignment, session *Session) *progress.MyAssignment {
	var latest *progress.MyAssignment
	var latestSetAt time.Time
	for i := range assignments {
		assignment := &assignments[i]
		if session != nil {
			if assignment.CircleID == session.CircleID {
				return assignment
			}
			continue
		}
		for _, part := range assignment.Parts {
			if latest == nil || part.SetAt.After(latestSetAt) {
				latest, latestSetAt = assignment, part.SetAt
			}
		}
	}
	return latest
}
