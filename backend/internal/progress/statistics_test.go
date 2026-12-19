package progress

import (
	"errors"
	"reflect"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
)

func date(t *testing.T, value string) time.Time {
	t.Helper()
	parsed, err := time.Parse(time.DateOnly, value)
	if err != nil {
		t.Fatalf("parse date: %v", err)
	}
	return parsed
}

func optionalDate(t *testing.T, value string) *time.Time {
	t.Helper()
	if value == "" {
		return nil
	}
	parsed := date(t, value)
	return &parsed
}

func percent(value float64) *float64 { return &value }

// attendedSession, missedSession, and excusedSession are ended sessions; the
// store decides attended, as it does for the session history.
func attendedSession(status attendance.Status, recitations int) sessionFacts {
	return sessionFacts{Status: status, Attended: true, Ended: true, RecitationCount: recitations, RecitedAyahs: 10 * recitations}
}

func missedSession(recitations int) sessionFacts {
	return sessionFacts{Status: attendance.StatusAbsent, Ended: true, RecitationCount: recitations, RecitedAyahs: 10 * recitations}
}

func excusedSession() sessionFacts {
	return sessionFacts{Status: attendance.StatusExcused, Ended: true}
}

func TestTotalSessions(t *testing.T) {
	cases := []struct {
		name     string
		sessions []sessionFacts
		want     StatsTotals
	}{
		{"nothing in the period", nil, StatsTotals{}},
		{"QS 4: present, late, absent, and excused", []sessionFacts{
			attendedSession(attendance.StatusPresent, 0), attendedSession(attendance.StatusLate, 0), missedSession(0), excusedSession(),
		}, StatsTotals{
			Attendance:       Rate{2, 3, percent(200.0 / 3)},
			Practice:         Rate{0, 2, percent(0)},
			AttendanceCounts: AttendanceCounts{Present: 1, Late: 1, Absent: 1, ExcusedWithoutRecitation: 1},
		}},
		{"QS 5: excused after a recitation", []sessionFacts{attendedSession(attendance.StatusExcused, 1)}, StatsTotals{
			Attendance:       Rate{1, 1, percent(100)},
			Practice:         Rate{1, 1, percent(100)},
			AttendanceCounts: AttendanceCounts{ExcusedWithRecitation: 1}, RecitedAyahs: 10, RecitationCount: 1,
		}},
		{"QS 6: absent after a recitation", []sessionFacts{missedSession(1)}, StatsTotals{
			Attendance:       Rate{0, 1, percent(0)},
			AttendanceCounts: AttendanceCounts{Absent: 1}, RecitedAyahs: 10, RecitationCount: 1,
		}},
		{"QS 48: only excused sessions", []sessionFacts{excusedSession(), excusedSession()}, StatsTotals{
			AttendanceCounts: AttendanceCounts{ExcusedWithoutRecitation: 2},
		}},
		{"two recitations practice one session once", []sessionFacts{attendedSession(attendance.StatusPresent, 2), attendedSession(attendance.StatusPresent, 0)}, StatsTotals{
			Attendance:       Rate{2, 2, percent(100)},
			Practice:         Rate{1, 2, percent(50)},
			AttendanceCounts: AttendanceCounts{Present: 2}, RecitedAyahs: 20, RecitationCount: 2,
		}},
		{"session that predates attendance", []sessionFacts{{RecitationCount: 1, RecitedAyahs: 10}}, StatsTotals{RecitedAyahs: 10, RecitationCount: 1}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := totalSessions(tc.sessions); !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("totals = %+v, want %+v", got, tc.want)
			}
		})
	}
}

func TestSupportCount(t *testing.T) {
	present, late := attendedSession(attendance.StatusPresent, 0), attendedSession(attendance.StatusLate, 0)
	six := []sessionFacts{present, late, present, present, late, present}
	after := func(more ...sessionFacts) []sessionFacts { return append(append([]sessionFacts{}, six...), more...) }
	live := sessionFacts{RecitationCount: 1}
	cases := []struct {
		name     string
		sessions []sessionFacts
		want     int
	}{
		{"no sessions", nil, 0},
		{"QS 42: exactly six", six, 6},
		{"QS 7: excused pauses, then present", after(excusedSession(), present), 7},
		{"QS 41: absent resets, then present", after(missedSession(0), present), 1},
		{"recitation resets", after(attendedSession(attendance.StatusPresent, 1)), 0},
		{"QS 6: recitation resets even when absent", after(missedSession(1), present), 1},
		{"excused after a recitation resets", after(attendedSession(attendance.StatusExcused, 1)), 0},
		{"session that has not ended does not count yet", after(live), 6},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := supportCount(tc.sessions); got != tc.want {
				t.Fatalf("support count = %d, want %d", got, tc.want)
			}
		})
	}
}

func TestResolveDateRange(t *testing.T) {
	// A Wednesday.
	today := date(t, "2026-04-01")
	cases := []struct {
		name             string
		period           Period
		from, to         string
		wantFrom, wantTo string
		wantErr          error
	}{
		{"twelve weeks ending today", PeriodWeek, "", "", "2026-01-10", "2026-04-01", nil},
		{"twelve months ending today", PeriodMonth, "", "", "2025-05-01", "2026-04-01", nil},
		{"twelve weeks ending on a chosen day", PeriodWeek, "", "2025-12-31", "2025-10-11", "2025-12-31", nil},
		{"from a chosen day until today", PeriodWeek, "2026-03-30", "", "2026-03-30", "2026-04-01", nil},
		{"one day", PeriodWeek, "2026-03-30", "2026-03-30", "2026-03-30", "2026-03-30", nil},
		{"366 days, both ends included", PeriodMonth, "2024-01-01", "2024-12-31", "2024-01-01", "2024-12-31", nil},
		{"QS 60: 367 days", PeriodMonth, "2024-01-01", "2025-01-01", "", "", errDateRangeTooLong},
		{"QS 60: inverted", PeriodWeek, "2026-03-02", "2026-03-01", "", "", errDateRangeInverted},
		{"starting after today without an end", PeriodWeek, "2026-04-02", "", "", "", errDateRangeInverted},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, err := resolveDateRange(StatsFilter{Period: tc.period, FromDate: optionalDate(t, tc.from), ToDate: optionalDate(t, tc.to)}, today)
			if !errors.Is(err, tc.wantErr) {
				t.Fatalf("error = %v, want %v", err, tc.wantErr)
			}
			if err == nil && (got.from.Format(time.DateOnly) != tc.wantFrom || got.to.Format(time.DateOnly) != tc.wantTo) {
				t.Fatalf("range = %v to %v, want %s to %s", got.from, got.to, tc.wantFrom, tc.wantTo)
			}
		})
	}
}

func TestSummarizePeriod_PlacesSessionsByTheStudentsLocalStart(t *testing.T) {
	cairo, err := time.LoadLocation("Africa/Cairo")
	if err != nil {
		t.Fatalf("load timezone: %v", err)
	}
	local := func(month time.Month, day, hour, minute int) sessionFacts {
		facts := attendedSession(attendance.StatusPresent, 1)
		facts.StartedAt = time.Date(2026, month, day, hour, minute, 0, 0, cairo).UTC()
		return facts
	}
	cases := []struct {
		name     string
		period   Period
		from, to string
		sessions []sessionFacts
		want     map[string]int
	}{
		// 6 March 2026 is a Friday.
		{"QS 13: Friday night and early Saturday", PeriodWeek, "2026-02-28", "2026-03-13",
			[]sessionFacts{local(3, 6, 23, 30), local(3, 7, 0, 30)}, map[string]int{"2026-02-28": 1, "2026-03-07": 1}},
		{"QS 63: either side of a month's end", PeriodMonth, "2026-01-01", "2026-02-28",
			[]sessionFacts{local(1, 31, 23, 50), local(2, 1, 0, 10)}, map[string]int{"2026-01-01": 1, "2026-02-01": 1}},
		{"first and last buckets cover only the requested days", PeriodWeek, "2026-03-03", "2026-03-08",
			[]sessionFacts{local(3, 2, 20, 0), local(3, 3, 0, 0), local(3, 8, 23, 59), local(3, 9, 0, 0)}, map[string]int{"2026-02-28": 1, "2026-03-07": 1}},
		{"empty buckets are kept", PeriodMonth, "2026-01-15", "2026-03-15", nil, map[string]int{"2026-01-01": 0, "2026-02-01": 0, "2026-03-01": 0}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			stats := summarizePeriod(tc.period, dateRange{date(t, tc.from), date(t, tc.to)}, cairo, tc.sessions)
			got, inBuckets := map[string]int{}, 0
			for _, bucket := range stats.Buckets {
				got[bucket.BucketStart] = bucket.RecitationCount
				inBuckets += bucket.RecitationCount
			}
			if !reflect.DeepEqual(got, tc.want) || len(stats.Buckets) != len(tc.want) || stats.Totals.RecitationCount != inBuckets {
				t.Fatalf("buckets %v, total %d; want %v", got, stats.Totals.RecitationCount, tc.want)
			}
			if stats.Timezone != "Africa/Cairo" || stats.FromDate != tc.from || stats.ToDate != tc.to {
				t.Fatalf("stats describe %s to %s in %s", stats.FromDate, stats.ToDate, stats.Timezone)
			}
		})
	}
}
