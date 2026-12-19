// Package progress serves students' recitation history, Quran map, and
// attendance summaries. Every read takes a Scope, which alone decides what the
// caller may see (ADR-029).
package progress

import (
	"errors"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

var (
	// ErrForbidden means the caller may not read the requested progress. It
	// never says whether a circle, student, or record exists.
	ErrForbidden = errors.New("progress access forbidden")
	// ErrNotFound means an allowed caller asked for something that is not there.
	ErrNotFound = errors.New("progress record not found")
)

// SurahStatus is the derived state of one Surah on the map.
type SurahStatus string

// Surah statuses, as defined by the F-007 Quran Map.
const (
	StatusMemorized  SurahStatus = "memorized"
	StatusInRevision SurahStatus = "in_revision"
	StatusNeedsRecap SurahStatus = "needs_recap"
	StatusInProgress SurahStatus = "in_progress"
	StatusNotStarted SurahStatus = "not_started"
)

// AssessmentOutcome is a teacher's decision on a Surah.
type AssessmentOutcome string

// Assessment outcomes stored in surah_assessments.
const (
	OutcomeMemorized     AssessmentOutcome = "memorized"
	OutcomeNeedsRevision AssessmentOutcome = "needs_revision"
	OutcomeDeferred      AssessmentOutcome = "deferred"
)

// RevisionSource says which event the stale rule counts from.
type RevisionSource string

// Revision sources for a memorized Surah.
const (
	RevisionSourceRecitation RevisionSource = "recitation"
	RevisionSourceAssessment RevisionSource = "assessment"
)

// Surah is one row of the static Surah reference table.
type Surah struct {
	ID                 int
	NameArabic         string
	NameTransliterated string
	AyahCount          int
}

// AyahRange is an inclusive range of Ayahs within one Surah.
type AyahRange struct {
	FromAyah int `json:"from_ayah"`
	ToAyah   int `json:"to_ayah"`
}

// LastRevision is the date the stale rule uses for a memorized Surah.
type LastRevision struct {
	At     time.Time      `json:"at"`
	Source RevisionSource `json:"source"`
}

// SurahProgress is one Surah on the Quran map.
type SurahProgress struct {
	SurahID            int           `json:"surah_id"`
	NameArabic         string        `json:"name_arabic"`
	NameTransliterated string        `json:"name_transliterated"`
	AyahCount          int           `json:"ayah_count"`
	Status             SurahStatus   `json:"status"`
	IsStale            bool          `json:"is_stale"`
	LastRevision       *LastRevision `json:"last_revision"`
	LastPracticedAt    *time.Time    `json:"last_practiced_at"`
	CoveredAyahs       int           `json:"covered_ayahs"`
	CoveragePercent    float64       `json:"coverage_percent"`
	RecitationCount    int           `json:"recitation_count"`
}

// QuranMap is a student's 114-Surah map within one scope.
type QuranMap struct {
	StudentID   string          `json:"student_id"`
	CircleID    *string         `json:"circle_id"`
	AccessUntil *time.Time      `json:"access_until"`
	CanAssess   bool            `json:"can_assess"`
	Surahs      []SurahProgress `json:"surahs"`
}

// Recitation is one completed turn. Grade and notes are null when absent, or
// when UpdatedAfterAccess withholds a value changed after the caller left.
type Recitation struct {
	ID                      string          `json:"id"`
	SessionID               string          `json:"session_id"`
	CircleID                string          `json:"circle_id"`
	CircleName              string          `json:"circle_name"`
	SurahID                 int             `json:"surah_id"`
	SurahNameArabic         string          `json:"surah_name_arabic"`
	SurahNameTransliterated string          `json:"surah_name_transliterated"`
	FromAyah                int             `json:"from_ayah"`
	ToAyah                  int             `json:"to_ayah"`
	Type                    queue.RoundType `json:"type"`
	Grade                   *queue.Grade    `json:"grade"`
	Notes                   *string         `json:"notes"`
	CompletedAt             time.Time       `json:"completed_at"`
	UpdatedAfterAccess      bool            `json:"updated_after_access"`
}

// Assessment is one stored teacher decision.
type Assessment struct {
	ID                      string            `json:"id"`
	CircleID                string            `json:"circle_id"`
	CircleName              string            `json:"circle_name"`
	SurahID                 int               `json:"surah_id"`
	SurahNameArabic         string            `json:"surah_name_arabic"`
	SurahNameTransliterated string            `json:"surah_name_transliterated"`
	Outcome                 AssessmentOutcome `json:"outcome"`
	TeacherName             string            `json:"teacher_name"`
	AssessedAt              time.Time         `json:"assessed_at"`
}

// SurahDetail is one Surah with a page of recitations and every assessment.
type SurahDetail struct {
	Surah               SurahProgress `json:"surah"`
	CanAssess           bool          `json:"can_assess"`
	CoveredRanges       []AyahRange   `json:"covered_ranges"`
	AssessmentSuggested bool          `json:"assessment_suggested"`
	Assessments         []Assessment  `json:"assessments"`
	Recitations         []Recitation  `json:"recitations"`
	NextCursor          *string       `json:"next_cursor"`
}

// SessionFilter narrows a session history. Dates are inclusive calendar days
// in the student's timezone.
type SessionFilter struct {
	PracticedOnly bool
	FromDate      *time.Time
	ToDate        *time.Time
}

// SessionHistoryItem is one session with attendance and completed recitations.
// Attendance is null when it was never recorded or is not shared.
type SessionHistoryItem struct {
	SessionID        string             `json:"session_id"`
	CircleID         string             `json:"circle_id"`
	CircleName       string             `json:"circle_name"`
	StartedAt        time.Time          `json:"started_at"`
	AttendanceStatus *attendance.Status `json:"attendance_status"`
	Attended         *bool              `json:"attended"`
	Practiced        bool               `json:"practiced"`
	Recitations      []Recitation       `json:"recitations"`
}

// SessionHistoryPage is one page of sessions, newest first.
type SessionHistoryPage struct {
	Data       []SessionHistoryItem `json:"data"`
	NextCursor *string              `json:"next_cursor"`
}

// CircleHistoryItem summarizes one current or former circle of a student.
type CircleHistoryItem struct {
	CircleID          string     `json:"circle_id"`
	CircleName        string     `json:"circle_name"`
	IsActiveMember    bool       `json:"is_active_member"`
	AttendedSessions  int        `json:"attended_sessions"`
	PracticedSessions int        `json:"practiced_sessions"`
	LastSessionAt     *time.Time `json:"last_session_at"`
}

// CircleHistoryPage is one page of circles, newest session first.
type CircleHistoryPage struct {
	Data       []CircleHistoryItem `json:"data"`
	NextCursor *string             `json:"next_cursor"`
}
