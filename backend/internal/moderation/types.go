// Package moderation lets app staff review reports, warn a person, close an
// account, and reverse a decision (F-022, ADR-045).
package moderation

import (
	"errors"
	"slices"
	"time"

	"github.com/google/uuid"
)

var (
	// ErrNotFound answers alike for an unknown report or decision and for one
	// about the caller.
	ErrNotFound = errors.New("moderation: not found")
	// ErrReportReviewed refuses a second decision on one report.
	ErrReportReviewed = errors.New("moderation: report already reviewed")
	// ErrClosureNeedsWarning refuses to close an account for a reason that is
	// not serious when no counting warning came before the reported event.
	ErrClosureNeedsWarning = errors.New("moderation: closure needs an earlier warning or a serious reason")
	// ErrNotReversible refuses to reverse a decision twice, or after the wait
	// before erasure ended.
	ErrNotReversible = errors.New("moderation: decision is not reversible")
	// ErrInvalidDecision rejects an unknown decision or reason, or a text of the
	// wrong length.
	ErrInvalidDecision = errors.New("moderation: invalid decision")
)

const (
	decisionDismiss = "dismiss"
	decisionWarn    = "warn"
	decisionClose   = "close"
	// decisionRemove deletes the reported message and decides nothing about the
	// person, who may already be closed.
	decisionRemove = "remove"

	kindClosure = "closure"

	explanationMinLength = 10
	reversalMinLength    = 3
	textMaxLength        = 500
)

// seriousReasons close an account the first time (OQ-080).
var seriousReasons = []string{"sexual_content", "threats", "child_safety"}

var ordinaryReasons = []string{"spam", "harassment", "inappropriate", "impersonation", "other"}

func isSerious(reason string) bool { return slices.Contains(seriousReasons, reason) }

func isReason(reason string) bool {
	return isSerious(reason) || slices.Contains(ordinaryReasons, reason)
}

// Person names one side of a report. DisplayName is nil for a person erased
// without a kept name.
type Person struct {
	UserID      uuid.UUID `json:"user_id"`
	DisplayName *string   `json:"display_name"`
}

// ReportSummary is one row of the review list.
type ReportSummary struct {
	ID           uuid.UUID `json:"id"`
	CreatedAt    time.Time `json:"created_at"`
	Reason       string    `json:"reason"`
	Target       string    `json:"target"`
	Reported     Person    `json:"reported"`
	ReporterRole *string   `json:"reporter_role"`
	Outcome      *string   `json:"outcome"`
}

// ReportPage is one page of the review list.
type ReportPage struct {
	Data       []ReportSummary `json:"data"`
	NextCursor *string         `json:"next_cursor"`
}

// ReportedMessage is the message a report is about.
type ReportedMessage struct {
	ID       uuid.UUID `json:"id"`
	Type     string    `json:"type"`
	Content  *string   `json:"content"`
	SentAt   time.Time `json:"sent_at"`
	Deleted  bool      `json:"deleted"`
	MediaURL *string   `json:"media_url"`
	FileName *string   `json:"file_name"`
	MIMEType *string   `json:"mime_type"`
}

// PastAction is an earlier warning or closure of the reported person.
type PastAction struct {
	ID             uuid.UUID  `json:"id"`
	Kind           string     `json:"kind"`
	Reason         string     `json:"reason"`
	Explanation    string     `json:"explanation"`
	CreatedAt      time.Time  `json:"created_at"`
	ExpiresAt      *time.Time `json:"expires_at"`
	Counts         bool       `json:"counts"`
	ReversedAt     *time.Time `json:"reversed_at"`
	FromThisReport bool       `json:"from_this_report"`
}

// Report is everything app staff see before a decision.
type Report struct {
	ID                uuid.UUID        `json:"id"`
	CreatedAt         time.Time        `json:"created_at"`
	Reason            string           `json:"reason"`
	Target            string           `json:"target"`
	Note              *string          `json:"note"`
	Reporter          *Person          `json:"reporter"`
	ReporterRole      *string          `json:"reporter_role"`
	Reported          Person           `json:"reported"`
	Message           *ReportedMessage `json:"message"`
	Outcome           *string          `json:"outcome"`
	ReviewedAt        *time.Time       `json:"reviewed_at"`
	History           []PastAction     `json:"history"`
	OtherReports      int              `json:"other_reports"`
	OwnedCircles      int              `json:"owned_circles"`
	CanWarn           bool             `json:"can_warn"`
	CanCloseForRepeat bool             `json:"can_close_for_repeat"`

	objectKey *string
}

// Decision is what app staff decided about one report.
type Decision struct {
	Decision      string `json:"decision"`
	Reason        string `json:"reason"`
	Explanation   string `json:"explanation"`
	RemoveMessage bool   `json:"remove_message"`
}

// Warning is what a warned person sees.
type Warning struct {
	ID             uuid.UUID  `json:"id"`
	Reason         string     `json:"reason"`
	Explanation    string     `json:"explanation"`
	CreatedAt      time.Time  `json:"created_at"`
	ExpiresAt      time.Time  `json:"expires_at"`
	AcknowledgedAt *time.Time `json:"acknowledged_at"`
	OwnedCircles   int        `json:"owned_circles"`
}
