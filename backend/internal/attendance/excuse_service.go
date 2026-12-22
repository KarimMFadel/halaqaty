package attendance

import (
	"context"
	"errors"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

const maxExcuseReasonLength = 500

// Fixed codes stored as the correction reason when an excuse decision changes
// attendance, so the student's private text never reaches the history.
const (
	reasonExcuseApproved  = "excuse_approved"
	reasonExcuseWithdrawn = "excuse_withdrawn"
)

var (
	// ErrExcuseNotFound also hides requests from people who may not read them.
	ErrExcuseNotFound = errors.New("excuse request not found")
	// ErrExcuseForbidden means the caller may not submit, edit, or decide.
	ErrExcuseForbidden = errors.New("excuse access denied")
	// ErrExcuseExists means the occurrence already has an excuse with another reason.
	ErrExcuseExists = errors.New("excuse request already exists")
	// ErrExcuseConflict means a stale version, a state that does not allow the
	// change, or an occurrence that no longer applies.
	ErrExcuseConflict = errors.New("excuse request changed")
)

// InvalidExcuseError names the field that breaks a rule. Its text never holds
// the submitted value, because a reason is private.
type InvalidExcuseError struct {
	Field   string
	Message string
}

// Error implements error.
func (e *InvalidExcuseError) Error() string { return "invalid excuse " + e.Field }

// ExcuseStatus is the state of an excuse request.
type ExcuseStatus string

// Excuse states. A reviewer decides approved or rejected; pending is set when
// the student submits, or explains again after a rejection.
const (
	ExcusePending  ExcuseStatus = "pending"
	ExcuseApproved ExcuseStatus = "approved"
	ExcuseRejected ExcuseStatus = "rejected"
)

// ExcuseTarget is a session, or a recurring occurrence by its schedule and
// original local date.
type ExcuseTarget struct {
	SessionID         *string `json:"session_id,omitempty"`
	ScheduleID        *string `json:"schedule_id,omitempty"`
	OriginalLocalDate *string `json:"original_local_date,omitempty"`
}

// ExcuseDecision is one reviewer's recorded decision. A nil name is an erased
// person.
type ExcuseDecision struct {
	Decision      ExcuseStatus `json:"decision"`
	DecidedAt     time.Time    `json:"decided_at"`
	DecidedByName *string      `json:"decided_by_name"`
}

// ExcuseRequest is the projection for the student and the circle's current
// staff. Decisions are newest first. A nil student is an erased person.
type ExcuseRequest struct {
	ID               string           `json:"id"`
	CircleID         string           `json:"circle_id"`
	CircleName       string           `json:"circle_name"`
	SessionTitle     *string          `json:"session_title"`
	StartsAt         *time.Time       `json:"starts_at"`
	IsApplicable     bool             `json:"is_applicable"`
	AttendanceStatus *Status          `json:"attendance_status"`
	StudentID        *string          `json:"student_id"`
	StudentName      *string          `json:"student_name"`
	Target           ExcuseTarget     `json:"target"`
	Reason           *string          `json:"reason"`
	Status           ExcuseStatus     `json:"status"`
	Version          int64            `json:"version"`
	SubmittedAt      time.Time        `json:"submitted_at"`
	Decisions        []ExcuseDecision `json:"decisions"`
}

// ExcuseRequestPage is one page of a circle's requests, newest first.
type ExcuseRequestPage struct {
	Data       []ExcuseRequest `json:"data"`
	NextCursor *string         `json:"next_cursor"`
}

// ExcuseKey addresses an occurrence. SessionID is set for a session, otherwise
// ScheduleID and Date are.
type ExcuseKey struct {
	SessionID  string
	ScheduleID string
	Date       time.Time
}

// ExcuseSubmission asks to excuse the student from one occurrence.
type ExcuseSubmission struct {
	StudentID string
	CircleID  string
	Target    ExcuseKey
	Reason    string
}

// ExcuseEdit replaces the caller's own reason.
type ExcuseEdit struct {
	ActorID         string
	RequestID       string
	Reason          string
	ExpectedVersion int64
}

// ExcuseVerdict is one reviewer's decision on the version they read.
type ExcuseVerdict struct {
	ActorID         string
	RequestID       string
	Decision        ExcuseStatus
	ExpectedVersion int64
}

// ExcuseFilter narrows a circle's requests.
type ExcuseFilter struct {
	Status *ExcuseStatus
	Target *ExcuseKey
	Limit  int
	After  *ExcuseCursor
}

// ExcuseService validates excuse commands before persistence.
type ExcuseService struct {
	repository *ExcuseRepository
}

// NewExcuseService constructs the excuse service.
func NewExcuseService(repository *ExcuseRepository) *ExcuseService {
	return &ExcuseService{repository: repository}
}

// Submit stores a request, or returns the existing one when the reason is equal.
func (s *ExcuseService) Submit(ctx context.Context, submission ExcuseSubmission) (ExcuseRequest, error) {
	reason, err := normalizeExcuseReason(submission.Reason)
	if err != nil {
		return ExcuseRequest{}, err
	}
	submission.Reason = reason
	return s.repository.Submit(ctx, submission)
}

// Edit replaces a pending reason, or explains again after a rejection.
func (s *ExcuseService) Edit(ctx context.Context, edit ExcuseEdit) (ExcuseRequest, error) {
	reason, err := normalizeExcuseReason(edit.Reason)
	if err != nil {
		return ExcuseRequest{}, err
	}
	if err := validateExcuseVersion(edit.ExpectedVersion); err != nil {
		return ExcuseRequest{}, err
	}
	edit.Reason = reason
	return s.repository.Edit(ctx, edit)
}

// Decide records an approval or rejection and its effect on attendance.
func (s *ExcuseService) Decide(ctx context.Context, verdict ExcuseVerdict) (ExcuseRequest, error) {
	if verdict.Decision != ExcuseApproved && verdict.Decision != ExcuseRejected {
		return ExcuseRequest{}, &InvalidExcuseError{Field: httpconst.FieldDecision, Message: httpconst.ErrorMessageExcuseDecisionInvalid}
	}
	if err := validateExcuseVersion(verdict.ExpectedVersion); err != nil {
		return ExcuseRequest{}, err
	}
	return s.repository.Decide(ctx, verdict)
}

// Get returns one request to its student or the circle's current staff.
func (s *ExcuseService) Get(ctx context.Context, callerID, requestID string) (ExcuseRequest, error) {
	return s.repository.Get(ctx, callerID, requestID)
}

// List returns the circle's requests to current staff, and a student's own to
// the student, also after they left.
func (s *ExcuseService) List(ctx context.Context, callerID, circleID string, filter ExcuseFilter) (ExcuseRequestPage, error) {
	return s.repository.List(ctx, callerID, circleID, filter)
}

// normalizeExcuseReason trims the reason and requires a visible character. The
// app applies the same rule in excuse_reason.dart.
func normalizeExcuseReason(reason string) (string, error) {
	trimmed := strings.TrimSpace(reason)
	if !strings.ContainsFunc(trimmed, isVisible) || utf8.RuneCountInString(trimmed) > maxExcuseReasonLength || strings.ContainsRune(trimmed, 0) {
		return "", &InvalidExcuseError{Field: httpconst.FieldReason, Message: httpconst.ErrorMessageExcuseReasonInvalid}
	}
	return trimmed, nil
}

// isVisible reports whether a character shows something by itself. Spaces,
// joiners, direction marks, and combining marks do not.
func isVisible(r rune) bool {
	switch r {
	case '\u115f', '\u1160', '\u3164', '\uffa0', '\u2800':
		// Hangul fillers and the empty Braille pattern are letters and a symbol
		// to Unicode, but blank on screen.
		return false
	}
	return unicode.In(r, unicode.L, unicode.N, unicode.P, unicode.S)
}

func validateExcuseVersion(version int64) error {
	if version < 1 {
		return &InvalidExcuseError{Field: httpconst.FieldExpectedVersion, Message: httpconst.ErrorMessageExcuseVersionInvalid}
	}
	return nil
}

// excuseAttendance is the student's finalized attendance when a decision is
// made. It is nil before finalization and for students who were not eligible.
type excuseAttendance struct {
	effective Status
	// beforeExcused is the latest status recorded before Excused.
	beforeExcused Status
}

// excuseEffect is the attendance change that a decision makes.
type excuseEffect struct {
	from, to Status
	reason   string
}

// decideExcuse applies the decision rules. Approval replaces only Absent, and
// withdrawing an approval replaces only Excused; otherwise the effect is nil.
// settled means the decision is already in effect and would change nothing.
func decideExcuse(current, decision ExcuseStatus, attendance *excuseAttendance) (effect *excuseEffect, settled bool) {
	switch {
	case attendance == nil:
	case decision == ExcuseApproved && attendance.effective == StatusAbsent:
		effect = &excuseEffect{from: StatusAbsent, to: StatusExcused, reason: reasonExcuseApproved}
	case decision == ExcuseRejected && current == ExcuseApproved && attendance.effective == StatusExcused:
		effect = &excuseEffect{from: StatusExcused, to: attendance.beforeExcused, reason: reasonExcuseWithdrawn}
	}
	return effect, current == decision && effect == nil
}
