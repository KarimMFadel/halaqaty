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
	// ErrInvalidOutcome means the assessment outcome is not one of the three.
	ErrInvalidOutcome = errors.New("invalid assessment outcome")
	// ErrConflict means an idempotency key was reused for a different assessment.
	ErrConflict = errors.New("idempotency key reused for a different assessment")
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
// when UpdatedAfterAccess withholds a value changed after the caller left. The
// end Surah's fields are set only when the range ends in another Surah, and
// ToAyah is then an Ayah of that Surah.
type Recitation struct {
	ID                        string          `json:"id"`
	SessionID                 string          `json:"session_id"`
	CircleID                  string          `json:"circle_id"`
	CircleName                string          `json:"circle_name"`
	SurahID                   int             `json:"surah_id"`
	SurahNameArabic           string          `json:"surah_name_arabic"`
	SurahNameTransliterated   string          `json:"surah_name_transliterated"`
	FromAyah                  int             `json:"from_ayah"`
	ToSurahID                 *int            `json:"to_surah_id,omitempty"`
	ToSurahNameArabic         *string         `json:"to_surah_name_arabic,omitempty"`
	ToSurahNameTransliterated *string         `json:"to_surah_name_transliterated,omitempty"`
	ToAyah                    int             `json:"to_ayah"`
	Type                      queue.RoundType `json:"type"`
	Grade                     *queue.Grade    `json:"grade"`
	Notes                     *string         `json:"notes"`
	CompletedAt               time.Time       `json:"completed_at"`
	UpdatedAfterAccess        bool            `json:"updated_after_access"`
}

// SessionRecitation is one completed turn with the student who recited it. The
// turn is embedded so that one row fills both; its tag keeps it nested in JSON.
type SessionRecitation struct {
	StudentID   string `json:"student_id"`
	StudentName string `json:"student_name"`
	Recitation  `json:"recitation"`
}

// SessionRecitationList holds one session's completed turns, oldest first.
type SessionRecitationList struct {
	Data []SessionRecitation `json:"data"`
}

// Assessment is one stored teacher decision. A nil TeacherName is an erased
// person.
type Assessment struct {
	ID                      string            `json:"id"`
	CircleID                string            `json:"circle_id"`
	CircleName              string            `json:"circle_name"`
	SurahID                 int               `json:"surah_id"`
	SurahNameArabic         string            `json:"surah_name_arabic"`
	SurahNameTransliterated string            `json:"surah_name_transliterated"`
	Outcome                 AssessmentOutcome `json:"outcome"`
	TeacherName             *string           `json:"teacher_name"`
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

// Period is the bucket size of statistics. Weeks start on Saturday.
type Period string

// Bucket sizes.
const (
	PeriodWeek  Period = "week"
	PeriodMonth Period = "month"
)

// StatsFilter selects statistics. Dates are inclusive calendar days in the
// student's timezone; a missing one takes its default.
type StatsFilter struct {
	Period   Period
	FromDate *time.Time
	ToDate   *time.Time
}

// Rate is a share with its counts. Percent is null when the denominator is zero.
type Rate struct {
	Numerator   int      `json:"numerator"`
	Denominator int      `json:"denominator"`
	Percent     *float64 `json:"percent"`
}

// AttendanceCounts counts sessions by effective attendance status.
type AttendanceCounts struct {
	Present                  int `json:"present"`
	Late                     int `json:"late"`
	Absent                   int `json:"absent"`
	ExcusedWithRecitation    int `json:"excused_with_recitation"`
	ExcusedWithoutRecitation int `json:"excused_without_recitation"`
}

// StatsTotals summarizes a set of sessions. RecitedAyahs counts repeats.
type StatsTotals struct {
	Attendance       Rate             `json:"attendance"`
	AttendanceCounts AttendanceCounts `json:"attendance_counts"`
	Practice         Rate             `json:"practice"`
	RecitedAyahs     int              `json:"recited_ayahs"`
	RecitationCount  int              `json:"recitation_count"`
}

// StatsBucket is one week or month. BucketStart is its first calendar day,
// which may be before the requested range.
type StatsBucket struct {
	BucketStart string `json:"bucket_start"`
	StatsTotals
}

// Stats is one student's attendance, practice, and recitation volume.
type Stats struct {
	Period   Period        `json:"period"`
	Timezone string        `json:"timezone"`
	FromDate string        `json:"from_date"`
	ToDate   string        `json:"to_date"`
	Totals   StatsTotals   `json:"totals"`
	Buckets  []StatsBucket `json:"buckets"`
}

// CircleStudent is one student in a circle summary. The nullable fields are
// null for former staff.
type CircleStudent struct {
	StudentID                 string     `json:"student_id"`
	DisplayName               string     `json:"display_name"`
	IsActiveMember            *bool      `json:"is_active_member"`
	Attendance                Rate       `json:"attendance"`
	Practice                  Rate       `json:"practice"`
	LastPracticedAt           *time.Time `json:"last_practiced_at"`
	SupportFlag               *bool      `json:"support_flag"`
	SessionsWithoutRecitation *int       `json:"sessions_without_recitation"`
}

// CircleSummary lists a circle's students with their rates over the last 30
// days, ending when former staff left.
type CircleSummary struct {
	CircleID    string          `json:"circle_id"`
	AccessUntil *time.Time      `json:"access_until"`
	Data        []CircleStudent `json:"data"`
}

// SurahInsight counts one Surah's weak grades and the distinct students behind them.
type SurahInsight struct {
	SurahID                 int    `json:"surah_id"`
	SurahNameArabic         string `json:"surah_name_arabic"`
	SurahNameTransliterated string `json:"surah_name_transliterated"`
	WeakGradeCount          int    `json:"weak_grade_count"`
	StudentCount            int    `json:"student_count"`
}

// SurahInsights ranks a circle's Surahs by weak grades, highest first.
type SurahInsights struct {
	CircleID string         `json:"circle_id"`
	Data     []SurahInsight `json:"data"`
}

// FormerCircle is a circle the caller once taught or supervised.
type FormerCircle struct {
	CircleID    string    `json:"circle_id"`
	CircleName  string    `json:"circle_name"`
	AccessUntil time.Time `json:"access_until"`
}

// FormerCircleList holds every circle where the caller keeps former-staff access.
type FormerCircleList struct {
	Data []FormerCircle `json:"data"`
}
