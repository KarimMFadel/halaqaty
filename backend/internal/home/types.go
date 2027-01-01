// Package home composes the one answer that both apps draw Home from (F-024). It
// owns no data: each fact comes from the package that keeps it.
package home

import (
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
)

// Home is what one person sees first. Learning and Circles exist for the roles
// the person has in active circles, and Start when they have none.
type Home struct {
	GeneratedAt time.Time `json:"generated_at"`
	Learning    *Learning `json:"learning,omitempty"`
	Circles     *Circles  `json:"circles,omitempty"`
	Start       *Start    `json:"start,omitempty"`
	News        []News    `json:"news"`
}

// SessionState says how a session relates to now.
type SessionState string

const (
	// StateUpcoming is a planned session that has not reached its time.
	StateUpcoming SessionState = "upcoming"
	// StateDue is a planned session whose time came before anyone started it.
	StateDue SessionState = "due"
	// StateLive is a session that is going on.
	StateLive SessionState = "live"
)

// Session is the one session that matters most now.
type Session struct {
	State        SessionState `json:"state"`
	CircleID     string       `json:"circle_id"`
	CircleName   string       `json:"circle_name"`
	SessionID    *string      `json:"session_id,omitempty"`
	StartsAt     time.Time    `json:"starts_at"`
	EndsAt       *time.Time   `json:"ends_at,omitempty"`
	ExcuseStatus *string      `json:"excuse_status,omitempty"`
}

// Learning is the side of a student.
type Learning struct {
	Session     *Session    `json:"session,omitempty"`
	SessionDays []string    `json:"session_days"`
	Assignment  *Assignment `json:"assignment,omitempty"`
	progress.StudentHome
}

// Assignment is what the student prepares.
type Assignment struct {
	progress.MyAssignment
	CompletesSurahID *int `json:"completes_surah_id,omitempty"`
}

// Circles is the side of a teacher or supervisor. CanAssess is true for a
// teacher of at least one of the circles: supervisors have no Surahs to assess.
type Circles struct {
	CanAssess    bool                `json:"can_assess"`
	Session      *Session            `json:"session,omitempty"`
	SessionDays  []string            `json:"session_days"`
	Readiness    *progress.Readiness `json:"readiness,omitempty"`
	Waiting      Waiting             `json:"waiting"`
	NeedsYou     []NeedsYou          `json:"needs_you"`
	LastSessions *LastSessions       `json:"last_sessions,omitempty"`
	GoodNews     *GoodNews           `json:"good_news,omitempty"`
	SurahToWatch *SurahToWatch       `json:"surah_to_watch,omitempty"`
}

// Waiting is what staff have to answer, over all their circles.
type Waiting struct {
	JoinRequests []CircleCount `json:"join_requests"`
	Excuses      []CircleCount `json:"excuses"`
	Assessments  []Assessment  `json:"assessments"`
}

// CircleCount counts one circle's requests. RequestID opens a single one.
type CircleCount struct {
	CircleID   string  `json:"circle_id"`
	CircleName string  `json:"circle_name"`
	Count      int     `json:"count"`
	RequestID  *string `json:"request_id,omitempty"`
}

// Assessment is a fully recited Surah that waits for the teacher.
type Assessment struct {
	CircleID   string               `json:"circle_id"`
	CircleName string               `json:"circle_name"`
	Student    progress.HomeStudent `json:"student"`
	SurahID    int                  `json:"surah_id"`
}

// NeedsYou is a student who has not recited for a while.
type NeedsYou struct {
	CircleID   string               `json:"circle_id"`
	CircleName string               `json:"circle_name"`
	Student    progress.HomeStudent `json:"student"`
	DaysSince  int                  `json:"days_since"`
	HasRecited bool                 `json:"has_recited"`
}

// LastSessions are a circle's last ended sessions, oldest first.
type LastSessions struct {
	CircleID   string                   `json:"circle_id"`
	CircleName string                   `json:"circle_name"`
	Sessions   []progress.SessionTotals `json:"sessions"`
}

// GoodNews counts who finished a Surah this week with no weak grade left in it.
type GoodNews struct {
	StudentCount int          `json:"student_count"`
	Students     []Completion `json:"students"`
}

// Completion is one Surah that a student completed.
type Completion struct {
	CircleID string               `json:"circle_id"`
	Student  progress.HomeStudent `json:"student"`
	SurahID  int                  `json:"surah_id"`
}

// SurahToWatch is the Surah with the most weak grades in one circle.
type SurahToWatch struct {
	CircleID       string `json:"circle_id"`
	CircleName     string `json:"circle_name"`
	SurahID        int    `json:"surah_id"`
	WeakGradeCount int    `json:"weak_grade_count"`
	StudentCount   int    `json:"student_count"`
}

// Start is for a person without an active circle.
type Start struct {
	Invitations  int              `json:"invitations"`
	JoinRequests int              `json:"join_requests"`
	Journey      progress.Journey `json:"journey"`
}

// News is one unread notice, or the unread messages of one conversation.
type News struct {
	Type            notifications.EventType  `json:"type"`
	SourceRef       notifications.SourceRef  `json:"source_ref"`
	NotificationID  *string                  `json:"notification_id,omitempty"`
	Count           int                      `json:"count"`
	CircleID        *string                  `json:"circle_id,omitempty"`
	CircleName      *string                  `json:"circle_name,omitempty"`
	Person          *Person                  `json:"person,omitempty"`
	Range           *progress.AssignedRange  `json:"range,omitempty"`
	ExcuseStatus    *attendance.ExcuseStatus `json:"excuse_status,omitempty"`
	SessionStartsAt *time.Time               `json:"session_starts_at,omitempty"`
	CreatedAt       time.Time                `json:"created_at"`
}

// Person wrote a direct message.
type Person struct {
	UserID      string `json:"user_id"`
	DisplayName string `json:"display_name"`
}
