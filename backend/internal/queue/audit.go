package queue

import (
	"context"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// GradeCorrectionAuditSink receives the redacted shape of a grade/note
// correction after its transaction commits. It never receives grade values or
// note text.
type GradeCorrectionAuditSink interface {
	GradeCorrected(ctx context.Context, actorID, sessionID, entryID string, shape logging.GradeCorrectionShape)
}

type noopGradeCorrectionAuditSink struct{}

func (noopGradeCorrectionAuditSink) GradeCorrected(context.Context, string, string, string, logging.GradeCorrectionShape) {
}

// gradeCorrectionShape describes which fields differ, never their values.
func gradeCorrectionShape(before, after QueueEntry) logging.GradeCorrectionShape {
	shape := logging.GradeCorrectionShape{
		GradeChanged:      !equalOptional(before.Grade, after.Grade),
		PriorGradePresent: before.Grade != nil,
	}
	if shape.GradeChanged {
		shape.FieldsChanged = append(shape.FieldsChanged, "grade")
	}
	if !equalOptional(before.TeacherNotes, after.TeacherNotes) {
		shape.NoteCleared = after.TeacherNotes == nil
		shape.NoteChanged = !shape.NoteCleared
		shape.FieldsChanged = append(shape.FieldsChanged, "note")
	}
	return shape
}

func equalOptional[T comparable](a, b *T) bool {
	if a == nil || b == nil {
		return a == b
	}
	return *a == *b
}

// LogAuditSink writes queue audit facts to the shared structured audit logger,
// the MVP audit sink under ADR-012.
type LogAuditSink struct {
	logger *logging.AuditLogger
}

// NewLogAuditSink constructs a queue audit sink over the shared audit logger.
func NewLogAuditSink(logger *logging.AuditLogger) *LogAuditSink {
	return &LogAuditSink{logger: logger}
}

// PolicyChanged records one effective queue-policy change.
func (s *LogAuditSink) PolicyChanged(ctx context.Context, actorID, sessionID string, changes map[string][2]string) {
	s.logger.Log(ctx, logging.QueuePolicyChangeEvent(actorID, sessionID, changes))
}

// GradeCorrected records one effective grade/note correction.
func (s *LogAuditSink) GradeCorrected(ctx context.Context, actorID, sessionID, entryID string, shape logging.GradeCorrectionShape) {
	s.logger.Log(ctx, logging.QueueGradeCorrectionEvent(actorID, sessionID, entryID, shape))
}
