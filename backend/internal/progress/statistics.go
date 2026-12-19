package progress

import (
	"errors"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
)

const (
	// supportThreshold is how many attended sessions without a recitation
	// raise the support flag.
	supportThreshold = 7
	// recentWindow is the period behind circle summaries and Surah insights.
	recentWindow = 30 * 24 * time.Hour
	// defaultBuckets is how many weeks or months statistics show by default.
	defaultBuckets = 12
	maxRangeDays   = 366
)

var (
	errDateRangeInverted = errors.New("progress date range is inverted")
	errDateRangeTooLong  = errors.New("progress date range is too long")
)

// sessionFacts is one session as the rates need it.
// Status is empty when attendance was never recorded or is not shared.
type sessionFacts struct {
	StartedAt       time.Time
	Status          attendance.Status
	Attended        bool
	RecitationCount int
	RecitedAyahs    int
}

func newRate(numerator, denominator int) Rate {
	rate := Rate{Numerator: numerator, Denominator: denominator}
	if denominator > 0 {
		percent := float64(numerator) * 100 / float64(denominator)
		rate.Percent = &percent
	}
	return rate
}

// totalSessions counts every recitation, but keeps sessions without attendance
// out of both rates.
func totalSessions(sessions []sessionFacts) StatsTotals {
	var totals StatsTotals
	attended, practiced := 0, 0
	for _, session := range sessions {
		totals.RecitationCount += session.RecitationCount
		totals.RecitedAyahs += session.RecitedAyahs
		totals.AttendanceCounts.add(session)
		if session.Attended {
			attended++
			if session.RecitationCount > 0 {
				practiced++
			}
		}
	}
	totals.Attendance = newRate(attended, attended+totals.AttendanceCounts.Absent)
	totals.Practice = newRate(practiced, attended)
	return totals
}

func (c *AttendanceCounts) add(session sessionFacts) {
	switch session.Status {
	case attendance.StatusPresent:
		c.Present++
	case attendance.StatusLate:
		c.Late++
	case attendance.StatusAbsent:
		c.Absent++
	case attendance.StatusExcused:
		if session.RecitationCount > 0 {
			c.ExcusedWithRecitation++
		} else {
			c.ExcusedWithoutRecitation++
		}
	}
}

// dateRange is an inclusive range of calendar days, held as UTC midnights so
// that day arithmetic ignores daylight saving.
type dateRange struct{ from, to time.Time }

func (r dateRange) contains(day time.Time) bool { return !day.Before(r.from) && !day.After(r.to) }

// localDate returns the calendar day of an instant in a timezone.
func localDate(at time.Time, zone *time.Location) time.Time {
	year, month, day := at.In(zone).Date()
	return time.Date(year, month, day, 0, 0, 0, 0, time.UTC)
}

// resolveDateRange applies the defaults and limits. Without an end date the
// range ends on lastDay, the student's current day or the day staff left.
func resolveDateRange(filter StatsFilter, lastDay time.Time) (dateRange, error) {
	days := dateRange{to: lastDay}
	if filter.ToDate != nil {
		days.to = *filter.ToDate
	}
	if filter.FromDate != nil {
		days.from = *filter.FromDate
	} else {
		days.from = filter.Period.shift(filter.Period.start(days.to), 1-defaultBuckets)
	}
	if days.from.After(days.to) {
		return dateRange{}, errDateRangeInverted
	}
	if days.to.After(days.from.AddDate(0, 0, maxRangeDays-1)) {
		return dateRange{}, errDateRangeTooLong
	}
	return days, nil
}

// start returns the first day of the week or month that holds the given day.
func (p Period) start(day time.Time) time.Time {
	if p == PeriodMonth {
		return day.AddDate(0, 0, 1-day.Day())
	}
	sinceSaturday := (int(day.Weekday()) + 1) % 7
	return day.AddDate(0, 0, -sinceSaturday)
}

// shift moves the first day of a week or month by whole weeks or months.
func (p Period) shift(start time.Time, count int) time.Time {
	if p == PeriodMonth {
		return start.AddDate(0, count, 0)
	}
	return start.AddDate(0, 0, 7*count)
}

// summarizePeriod places each session, with all its recitations, on the local
// day it started, and returns every bucket that touches the range.
func summarizePeriod(period Period, days dateRange, zone *time.Location, sessions []sessionFacts) Stats {
	included := []sessionFacts{}
	byBucket := map[time.Time][]sessionFacts{}
	for _, session := range sessions {
		day := localDate(session.StartedAt, zone)
		if !days.contains(day) {
			continue
		}
		included = append(included, session)
		byBucket[period.start(day)] = append(byBucket[period.start(day)], session)
	}
	stats := Stats{
		Period: period, Timezone: zone.String(),
		FromDate: days.from.Format(time.DateOnly), ToDate: days.to.Format(time.DateOnly),
		Totals: totalSessions(included), Buckets: []StatsBucket{},
	}
	for start := period.start(days.from); !start.After(days.to); start = period.shift(start, 1) {
		stats.Buckets = append(stats.Buckets, StatsBucket{BucketStart: start.Format(time.DateOnly), StatsTotals: totalSessions(byBucket[start])})
	}
	return stats
}

// latest is the end of the period a caller sees by default: now, or when former
// staff left.
func (s Scope) latest(now time.Time) time.Time {
	if s.accessUntil != nil {
		return *s.accessUntil
	}
	return now
}

// recentSince is where the 30-day window starts.
func (s Scope) recentSince(now time.Time) time.Time { return s.latest(now).Add(-recentWindow) }

// studentSession pairs a student with one of their sessions, or with zero facts
// when they have none.
type studentSession struct {
	student CircleStudent
	facts   sessionFacts
}

// summarizeStudents turns rows grouped by student into one summary each. The
// support count is null when the store withheld it.
func summarizeStudents(rows []studentSession) []CircleStudent {
	students := []CircleStudent{}
	for start := 0; start < len(rows); {
		student := rows[start].student
		sessions := []sessionFacts{}
		for ; start < len(rows) && rows[start].student.StudentID == student.StudentID; start++ {
			sessions = append(sessions, rows[start].facts)
		}
		totals := totalSessions(sessions)
		student.Attendance, student.Practice = totals.Attendance, totals.Practice
		if count := student.SessionsWithoutRecitation; count != nil {
			flagged := *count >= supportThreshold
			student.SupportFlag = &flagged
		}
		students = append(students, student)
	}
	return students
}
