//go:build integration

package integration

import (
	"net/http"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// QS 4, 5, 6, and 47, read from stored attendance and recitations.
func TestStats_ClassifyStoredSessions(t *testing.T) {
	a := newProgressAPI(t)
	teacher, student := a.User("Teacher"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	for i, stored := range []struct {
		base, corrected string
		recited         bool
	}{
		{"present", "late", false},
		{"absent", "", false},
		{"absent", "excused", false},
		{"absent", "excused", true},
		{"present", "absent", true},
	} {
		start := a.daysBefore(10 - i)
		session := a.Session(circle, start)
		a.Attend(session, student, stored.base)
		if stored.corrected != "" {
			a.CorrectAttendance(session, student, stored.corrected, a.daysBefore(1))
		}
		if stored.recited {
			a.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 2, From: 1, To: 10, CompletedAt: start})
		}
	}
	got := readProgress[progress.Stats](t, a, student, "/students/me/progress/stats").Totals
	wantCounts := progress.AttendanceCounts{Late: 1, Absent: 2, ExcusedWithRecitation: 1, ExcusedWithoutRecitation: 1}
	if got.AttendanceCounts != wantCounts || got.Attendance.Numerator != 2 || got.Attendance.Denominator != 4 {
		t.Fatalf("totals = %+v, want counts %+v and attendance 2/4", got, wantCounts)
	}
	if got.Practice.Numerator != 1 || got.Practice.Denominator != 2 || got.RecitedAyahs != 20 || got.RecitationCount != 2 {
		t.Fatalf("totals = %+v, want practice 1/2 and 20 Ayahs in 2 recitations", got)
	}
}

// QS 13 through the stored timezone. 6 March 2026 is a Friday.
func TestStats_UseTheStudentsTimezone(t *testing.T) {
	a := newProgressAPI(t)
	teacher, student := a.User("Teacher"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, student, "student")
	a.Exec(`UPDATE profiles SET timezone = 'Asia/Riyadh' WHERE user_id = $1::uuid`, student)
	// 23:30 on Friday, recited after midnight, and 00:30 on Saturday (UTC+3).
	friday, saturday := time.Date(2026, 3, 6, 20, 30, 0, 0, time.UTC), time.Date(2026, 3, 6, 21, 30, 0, 0, time.UTC)
	for _, start := range []time.Time{friday, saturday} {
		session := a.Session(circle, start)
		a.Attend(session, student, "present")
		a.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 1, From: 1, To: 7, CompletedAt: start.Add(45 * time.Minute)})
	}
	// The teacher is in UTC and still sees the student's weeks.
	for caller, path := range map[string]string{student: "/students/me/progress/stats", teacher: "/circles/" + circle + "/progress/" + student + "/stats"} {
		got := readProgress[progress.Stats](t, a, caller, path+"?period=week&from_date=2026-03-01&to_date=2026-03-10")
		weeks := map[string]int{}
		for _, bucket := range got.Buckets {
			weeks[bucket.BucketStart] = bucket.RecitedAyahs
		}
		if want := map[string]int{"2026-02-28": 7, "2026-03-07": 7}; got.Timezone != "Asia/Riyadh" || !reflect.DeepEqual(weeks, want) {
			t.Errorf("%s: weeks %v in %s, want %v", path, weeks, got.Timezone, want)
		}
	}
}

func TestStats_StayInsideTheScope(t *testing.T) {
	w := newMatrixWorld(t)
	staffPath := "/circles/" + w.home + "/progress/" + w.student + "/stats"
	cases := []struct {
		name, caller, path           string
		recitations, attended, ayahs int
	}{
		{"student, every circle", w.student, "/students/me/progress/stats", 3, 3, 17},
		{"student, one circle", w.student, "/students/me/progress/stats?circle_id=" + w.other, 1, 1, 5},
		{"teacher, even when asking for all circles", w.teacher, staffPath + "?scope=all", 2, 2, 12},
		{"former staff", w.former, staffPath, 1, 1, 7},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := readProgress[progress.Stats](t, w.progressAPI, tc.caller, tc.path).Totals
			if got.RecitationCount != tc.recitations || got.Attendance.Numerator != tc.attended || got.RecitedAyahs != tc.ayahs {
				t.Fatalf("totals = %+v, want %d recitations, %d attended, %d Ayahs", got, tc.recitations, tc.attended, tc.ayahs)
			}
		})
	}
}

// The cutoff is 23:30 UTC, which is already the next day for the student.
func TestStats_FormerStaffDefaultRangeEndsWhenTheyLeft(t *testing.T) {
	a := newProgressAPI(t)
	teacher, former, student := a.User("Teacher"), a.User("Former"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Exec(`UPDATE profiles SET timezone = 'Asia/Riyadh' WHERE user_id = $1::uuid`, student)
	a.FormerStaff(circle, former, time.Date(2025, 3, 5, 23, 30, 0, 0, time.UTC))
	for _, day := range []int{4, 8} {
		a.Attend(a.Session(circle, time.Date(2025, 3, day, 12, 0, 0, 0, time.UTC)), student, "present")
	}
	path := "/circles/" + circle + "/progress/" + student + "/stats"
	cases := []struct{ name, query, from, to string }{
		{"default weeks", "", "2024-12-14", "2025-03-06"},
		{"default months", "?period=month", "2024-04-01", "2025-03-06"},
		{"only a start", "?from_date=2025-03-01", "2025-03-01", "2025-03-06"},
		{"explicit range past the cutoff", "?from_date=2025-03-01&to_date=2025-03-31", "2025-03-01", "2025-03-31"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := readProgress[progress.Stats](t, a, former, path+tc.query)
			if got.FromDate != tc.from || got.ToDate != tc.to || got.Totals.Attendance.Numerator != 1 {
				t.Fatalf("%s to %s with %d attended, want %s to %s with only the session before leaving", got.FromDate, got.ToDate, got.Totals.Attendance.Numerator, tc.from, tc.to)
			}
		})
	}
}

// QS 60.
func TestStats_LimitTheRange(t *testing.T) {
	a := newProgressAPI(t)
	student := a.User("Student")
	cases := []struct {
		query, message string
		status         int
	}{
		{"?from_date=2026-03-02&to_date=2026-03-01", "must not be after", http.StatusBadRequest},
		{"?from_date=2999-01-01", "must not be after", http.StatusBadRequest},
		{"?from_date=2024-01-01&to_date=2025-01-01", "366 days", http.StatusBadRequest},
		{"?from_date=2020-01-01", "366 days", http.StatusBadRequest},
		{"?from_date=2024-01-01&to_date=2024-12-31", `"from_date":"2024-01-01"`, http.StatusOK},
		{"?period=month&to_date=2020-02-29", `"from_date":"2019-03-01"`, http.StatusOK},
	}
	for _, tc := range cases {
		t.Run(tc.query, func(t *testing.T) {
			rec := a.get(student, "/students/me/progress/stats"+tc.query)
			if rec.Code != tc.status || !strings.Contains(rec.Body.String(), tc.message) {
				t.Fatalf("status %d, body %s; want %d with %q", rec.Code, rec.Body.String(), tc.status, tc.message)
			}
		})
	}
}
