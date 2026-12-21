//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

func readSessions(t *testing.T, reader *progress.Reader, scope progress.Scope, filter progress.SessionFilter, page progress.Page) progress.SessionHistoryPage {
	t.Helper()
	got, err := reader.SessionHistory(context.Background(), scope, filter, page)
	if err != nil {
		t.Fatalf("read session history: %v", err)
	}
	return got
}

// pageAfter turns a returned cursor back into the next request.
func pageAfter(t *testing.T, limit int, cursor *string) progress.Page {
	t.Helper()
	if cursor == nil {
		t.Fatal("page has no cursor")
	}
	after, err := progress.ParseCursor(*cursor)
	if err != nil {
		t.Fatalf("parse returned cursor: %v", err)
	}
	return progress.Page{Limit: limit, After: &after}
}

func TestSessionHistory_ClassifiesAttendanceAndPractice(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, student := f.User("Teacher"), f.User("Student")
	circle := f.Circle("Circle", teacher)
	f.Join(circle, student, "student")
	start := time.Date(2026, 2, 1, 18, 0, 0, 0, time.UTC)

	yes, no := true, false
	cases := []struct {
		name, base, corrected string
		recited               bool
		status                string
		attended              *bool
	}{
		{"present without a recitation", "present", "", false, "present", &yes},
		{"present with a recitation", "present", "", true, "present", &yes},
		{"present corrected to late", "present", "late", false, "late", &yes},
		{"excused after a recitation", "absent", "excused", true, "excused", &yes},
		{"excused without a recitation", "absent", "excused", false, "excused", &no},
		{"absent after a recitation", "absent", "", true, "absent", &no},
		{"session that predates attendance", "", "", true, "", nil},
	}
	sessions := make([]string, len(cases))
	for i, tc := range cases {
		at := start.AddDate(0, 0, i)
		sessions[i] = f.Session(circle, at)
		if tc.base != "" {
			f.Attend(sessions[i], student, tc.base)
		}
		if tc.corrected != "" {
			f.CorrectAttendance(sessions[i], student, tc.corrected, at.Add(2*time.Hour))
		}
		if tc.recited {
			f.Recite(testsupport.Recitation{SessionID: sessions[i], StudentID: student, Surah: 1, From: 1, To: 7, CompletedAt: at})
		}
	}
	// A session the student was not part of, and one not finalized yet.
	f.Session(circle, start.AddDate(0, 0, 20))
	f.Exec(`INSERT INTO session_attendance (session_id, user_id, roster_source) VALUES ($1::uuid, $2::uuid, 'start_snapshot')`,
		f.Session(circle, start.AddDate(0, 0, 21)), student)

	page := readSessions(t, progress.NewReader(f.Pool), progress.Self(student, nil), progress.SessionFilter{}, progress.Page{Limit: 100})
	if len(page.Data) != len(cases) || page.NextCursor != nil {
		t.Fatalf("sessions = %d, next cursor %v; want %d and none", len(page.Data), page.NextCursor, len(cases))
	}
	for i, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := page.Data[len(cases)-1-i]
			status := ""
			if got.AttendanceStatus != nil {
				status = string(*got.AttendanceStatus)
			}
			if got.SessionID != sessions[i] || status != tc.status || !reflect.DeepEqual(got.Attended, tc.attended) {
				t.Fatalf("session %+v has status %q, want %q", got, status, tc.status)
			}
			if got.Practiced != tc.recited || (len(got.Recitations) == 1) != tc.recited {
				t.Fatalf("practiced %v with %d recitations, want practiced %v", got.Practiced, len(got.Recitations), tc.recited)
			}
		})
	}
}

func TestSessionHistory_ShowsEachRecitationOfASession(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, student := f.User("Teacher"), f.User("Student")
	start := time.Date(2026, 2, 1, 18, 0, 0, 0, time.UTC)
	session := f.Session(f.Circle("Circle", teacher), start)
	f.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 2, From: 1, To: 5, Type: "new_memorization", CompletedAt: start.Add(5 * time.Minute)})
	f.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 1, From: 1, To: 7, Type: "revision", CompletedAt: start.Add(20 * time.Minute)})

	page := readSessions(t, progress.NewReader(f.Pool), progress.Self(student, nil), progress.SessionFilter{}, progress.Page{Limit: 20})
	got := []string{}
	for _, item := range page.Data {
		for _, r := range item.Recitations {
			got = append(got, fmt.Sprintf("%s %d:%d-%d", r.Type, r.SurahID, r.FromAyah, r.ToAyah))
		}
	}
	if want := []string{"revision 1:1-7", "new_memorization 2:1-5"}; len(page.Data) != 1 || !reflect.DeepEqual(got, want) {
		t.Fatalf("%d sessions with recitations %v, want one with %v", len(page.Data), got, want)
	}
}

// QS 2 and 50: a turn that ended without reciting is attendance, not practice.
func TestSessionHistory_FormerStudentSeesUnrecitedTurnAsAttendedOnly(t *testing.T) {
	for _, turnStatus := range []string{"skipped", "opted_out"} {
		t.Run(turnStatus, func(t *testing.T) {
			f := testsupport.NewProgressFixture(t)
			teacher, student := f.User("Teacher"), f.User("Student")
			circle := f.Circle("Circle", teacher)
			f.Join(circle, student, "student")
			session := f.Session(circle, time.Date(2026, 2, 1, 18, 0, 0, 0, time.UTC))
			f.Attend(session, student, "present")
			f.Exec(`WITH round AS (
					INSERT INTO recitation_queue (session_id, round_number, round_type, surah_id, from_ayah, to_ayah, grading_required, lifecycle, created_by)
					VALUES ($1::uuid, 1, 'revision', 1, 1, 7, FALSE, 'finalized', $3::uuid) RETURNING id)
				INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, resolved_by)
				SELECT id, $2::uuid, 1, $4, $3::uuid FROM round`, session, student, teacher, turnStatus)
			f.Leave(circle, student)

			page := readSessions(t, progress.NewReader(f.Pool), progress.Self(student, nil), progress.SessionFilter{}, progress.Page{Limit: 20})
			if len(page.Data) != 1 {
				t.Fatalf("sessions = %d, want the former circle's one", len(page.Data))
			}
			got := page.Data[0]
			if got.AttendanceStatus == nil || *got.AttendanceStatus != "present" || got.Practiced || len(got.Recitations) != 0 {
				t.Fatalf("session = %+v, want present and not practiced", got)
			}
		})
	}
}

func TestProgressReads_EmptyListsAreArrays(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	ctx, reader, scope, page := context.Background(), progress.NewReader(f.Pool), progress.Self(f.User("New student"), nil), progress.Page{Limit: 20}
	sessions, sessionsErr := reader.SessionHistory(ctx, scope, progress.SessionFilter{}, page)
	circles, circlesErr := reader.CircleHistory(ctx, scope, false, page)
	detail, detailErr := reader.SurahDetail(ctx, scope, 1, page)
	if err := errors.Join(sessionsErr, circlesErr, detailErr); err != nil {
		t.Fatalf("read empty progress: %v", err)
	}
	cases := []struct {
		name   string
		value  any
		fields []string
	}{
		{"sessions", sessions, []string{"data"}},
		{"circles", circles, []string{"data"}},
		{"Surah detail", detail, []string{"covered_ranges", "assessments", "recitations"}},
	}
	for _, tc := range cases {
		body, err := json.Marshal(tc.value)
		if err != nil {
			t.Fatalf("encode %s: %v", tc.name, err)
		}
		for _, field := range tc.fields {
			if !strings.Contains(string(body), `"`+field+`":[]`) {
				t.Errorf("%s: %s is not an empty array in %s", tc.name, field, body)
			}
		}
	}
}

// Sessions that start together must not repeat or disappear between pages.
func TestSessionHistory_PagesAreCompleteForEqualStartTimes(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, student := f.User("Teacher"), f.User("Student")
	circle, other := f.Circle("Circle", teacher), f.Circle("Other", teacher)
	start := time.Date(2026, 2, 1, 18, 0, 0, 0, time.UTC)
	want := map[string]bool{}
	for i := range 7 {
		session := f.Session(circle, start.AddDate(0, 0, i/4))
		f.Attend(session, student, "present")
		want[session] = true
	}
	f.Attend(f.Session(other, start), student, "present")

	reader, page := progress.NewReader(f.Pool), progress.Page{Limit: 2}
	seen := map[string]bool{}
	for _, wantRows := range []int{2, 2, 2, 1} {
		got := readSessions(t, reader, progress.Self(student, &circle), progress.SessionFilter{}, page)
		if len(got.Data) != wantRows {
			t.Fatalf("page has %d sessions, want %d", len(got.Data), wantRows)
		}
		for _, item := range got.Data {
			seen[item.SessionID] = true
		}
		if wantRows == 2 {
			page = pageAfter(t, 2, got.NextCursor)
		} else if got.NextCursor != nil {
			t.Fatal("last page has a cursor")
		}
	}
	if !reflect.DeepEqual(seen, want) {
		t.Fatalf("pages covered %d sessions, want the circle's %d", len(seen), len(want))
	}
}

func TestSessionHistory_FiltersUseTheStudentsTimezone(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, student := f.User("Teacher"), f.User("Student")
	circle := f.Circle("Circle", teacher)
	f.Exec(`UPDATE profiles SET timezone = 'Asia/Riyadh' WHERE user_id = $1::uuid`, student)
	// 23:30 on 5 March and 00:30 on 6 March in Riyadh (UTC+3).
	before := f.Session(circle, time.Date(2026, 3, 5, 20, 30, 0, 0, time.UTC))
	after := f.Session(circle, time.Date(2026, 3, 5, 21, 30, 0, 0, time.UTC))
	f.Attend(before, student, "present")
	f.Attend(after, student, "present")
	f.Recite(testsupport.Recitation{SessionID: after, StudentID: student, Surah: 1, From: 1, To: 7, CompletedAt: time.Date(2026, 3, 5, 21, 45, 0, 0, time.UTC)})

	fifth, sixth := time.Date(2026, 3, 5, 0, 0, 0, 0, time.UTC), time.Date(2026, 3, 6, 0, 0, 0, 0, time.UTC)
	cases := []struct {
		name   string
		filter progress.SessionFilter
		want   []string
	}{
		{"until the 5th", progress.SessionFilter{ToDate: &fifth}, []string{before}},
		{"from the 6th", progress.SessionFilter{FromDate: &sixth}, []string{after}},
		{"both days inclusive", progress.SessionFilter{FromDate: &fifth, ToDate: &sixth}, []string{after, before}},
		{"practiced only", progress.SessionFilter{PracticedOnly: true}, []string{after}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := []string{}
			for _, item := range readSessions(t, progress.NewReader(f.Pool), progress.Self(student, nil), tc.filter, progress.Page{Limit: 20}).Data {
				got = append(got, item.SessionID)
			}
			if !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("sessions = %v, want %v", got, tc.want)
			}
		})
	}
}

func describeCircles(page progress.CircleHistoryPage) []string {
	out := []string{}
	for _, c := range page.Data {
		out = append(out, fmt.Sprintf("%s active=%v attended=%d practiced=%d dated=%v", c.CircleName, c.IsActiveMember, c.AttendedSessions, c.PracticedSessions, c.LastSessionAt != nil))
	}
	return out
}

func TestCircleHistory_CountsCurrentAndFormerCircles(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, student := f.User("Teacher"), f.User("Student")
	left, current, fresh := f.Circle("Left", teacher), f.Circle("Current", teacher), f.Circle("Fresh", teacher)
	f.Circle("Unrelated", teacher)
	for _, circle := range []string{left, current, fresh} {
		f.Join(circle, student, "student")
	}
	start := time.Date(2026, 2, 1, 18, 0, 0, 0, time.UTC)
	for i, status := range []string{"present", "late", "absent"} {
		at := start.AddDate(0, 0, i)
		session := f.Session(left, at)
		f.Attend(session, student, status)
		// The recitation in the absent session is practice, but not attendance.
		if status != "late" {
			f.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 1, From: 1, To: 7, CompletedAt: at})
		}
	}
	f.Attend(f.Session(current, start.AddDate(0, 0, 9)), student, "present")
	f.Leave(left, student)

	reader := progress.NewReader(f.Pool)
	read := func(activeOnly bool, page progress.Page) progress.CircleHistoryPage {
		t.Helper()
		got, err := reader.CircleHistory(context.Background(), progress.Self(student, nil), activeOnly, page)
		if err != nil {
			t.Fatalf("read circle history: %v", err)
		}
		return got
	}
	want := []string{
		"Current active=true attended=1 practiced=0 dated=true",
		"Left active=false attended=2 practiced=1 dated=true",
		"Fresh active=true attended=0 practiced=0 dated=false",
	}
	if got := describeCircles(read(false, progress.Page{Limit: 20})); !reflect.DeepEqual(got, want) {
		t.Fatalf("circles = %v, want %v", got, want)
	}
	if got := describeCircles(read(true, progress.Page{Limit: 20})); !reflect.DeepEqual(got, []string{want[0], want[2]}) {
		t.Fatalf("active circles = %v, want Current and Fresh", got)
	}
	second := read(false, pageAfter(t, 2, read(false, progress.Page{Limit: 2}).NextCursor))
	if got := describeCircles(second); !reflect.DeepEqual(got, want[2:]) || second.NextCursor != nil {
		t.Fatalf("second page = %v with cursor %v, want Fresh and none", got, second.NextCursor)
	}
}

func TestRecitation_ReturnsOnlyTheStudentsOwn(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, student, other := f.User("Teacher"), f.User("Student"), f.User("Other")
	circle := f.Circle("Circle", teacher)
	at := time.Date(2026, 2, 1, 18, 0, 0, 0, time.UTC)
	session := f.Session(circle, at)
	mine := f.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 2, From: 1, To: 10, Type: "revision", Grade: "good", Notes: "well done", CompletedAt: at})
	theirs := f.Recite(testsupport.Recitation{SessionID: session, StudentID: other, Surah: 2, From: 1, To: 10, Grade: "repeat", CompletedAt: at})
	f.Regrade(mine, "excellent", at.Add(time.Hour))

	reader := progress.NewReader(f.Pool)
	got, err := reader.Recitation(context.Background(), progress.Self(student, nil), mine)
	if err != nil {
		t.Fatalf("read recitation: %v", err)
	}
	if got.Grade == nil || *got.Grade != "excellent" || got.Notes == nil || *got.Notes != "well done" || got.UpdatedAfterAccess {
		t.Fatalf("recitation = %+v, want the corrected grade and the note", got)
	}
	if got.ID != mine || got.SessionID != session || got.CircleName != "Circle" || got.SurahID != 2 || got.FromAyah != 1 || got.ToAyah != 10 || got.Type != "revision" || !got.CompletedAt.Equal(at) {
		t.Fatalf("recitation = %+v", got)
	}
	if _, err := reader.Recitation(context.Background(), progress.Self(student, nil), theirs); !errors.Is(err, progress.ErrNotFound) {
		t.Fatalf("another student's recitation error = %v, want ErrNotFound", err)
	}
}

func readSurahs(t *testing.T, reader *progress.Reader, scope progress.Scope) []progress.SurahProgress {
	t.Helper()
	got, err := reader.Map(context.Background(), scope)
	if err != nil || len(got.Surahs) != 114 {
		t.Fatalf("read map: %d Surahs, %v", len(got.Surahs), err)
	}
	return got.Surahs
}

func TestQuranMap_CombinesAndFiltersCircles(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, student := f.User("Teacher"), f.User("Student")
	first, second := f.Circle("First", teacher), f.Circle("Second", teacher)
	january, march := time.Date(2026, 1, 5, 18, 0, 0, 0, time.UTC), time.Date(2026, 3, 5, 18, 0, 0, 0, time.UTC)
	one, two := f.Session(first, january), f.Session(second, march)
	recite := func(session string, surah, to int, kind string, at time.Time) string {
		return f.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: surah, From: 1, To: to, Type: kind, CompletedAt: at})
	}
	recite(one, 2, 10, "revision", january)
	recite(one, 2, 10, "revision", january.Add(time.Minute))
	recite(one, 114, 6, "test", january)
	// Corrected in April, but still older than the March recitation.
	old := recite(one, 3, 5, "new_memorization", january)
	recite(two, 3, 5, "revision", march)
	f.Regrade(old, "repeat", march.AddDate(0, 1, 0))
	f.Assess(first, student, teacher, 1, "memorized", march)
	f.Assess(second, student, teacher, 1, "needs_revision", march.AddDate(0, 0, 9))

	reader := progress.NewReader(f.Pool)
	combined := readSurahs(t, reader, progress.Self(student, nil))
	inFirst := readSurahs(t, reader, progress.Self(student, &first))
	inSecond := readSurahs(t, reader, progress.Self(student, &second))

	if s := combined[1]; s.SurahID != 2 || s.AyahCount != 286 || s.CoveredAyahs != 10 || s.RecitationCount != 2 {
		t.Fatalf("Al-Baqarah = %+v, want 10 covered Ayahs from two recitations", s)
	}
	if s := combined[113]; s.CoveragePercent != 100 || s.Status != progress.StatusNotStarted {
		t.Fatalf("test-only Surah = %+v, want full coverage and not started", s)
	}
	statuses := []progress.SurahStatus{combined[0].Status, inFirst[0].Status, inSecond[0].Status}
	if want := []progress.SurahStatus{progress.StatusNeedsRecap, progress.StatusMemorized, progress.StatusNeedsRecap}; !reflect.DeepEqual(statuses, want) {
		t.Fatalf("assessed Surah combined/first/second = %v, want %v", statuses, want)
	}
	if combined[2].Status != progress.StatusInRevision || inFirst[2].Status != progress.StatusInProgress {
		t.Fatalf("corrected January grade: combined %s, first circle %s", combined[2].Status, inFirst[2].Status)
	}
}

func TestQuranMap_NewStudentHasEverySurahNotStarted(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	for i, surah := range readSurahs(t, progress.NewReader(f.Pool), progress.Self(f.User("New student"), nil)) {
		if surah.SurahID != i+1 || surah.Status != progress.StatusNotStarted || surah.RecitationCount != 0 || surah.LastPracticedAt != nil {
			t.Fatalf("Surah %d = %+v, want not started", i+1, surah)
		}
	}
}

func TestSurahDetail_PagesRecitationsAndRepeatsAssessments(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	ctx := context.Background()
	teacher, student := f.User("Teacher"), f.User("Student")
	circle := f.Circle("Circle", teacher)
	f.Join(circle, student, "student")
	at := time.Date(2026, 2, 1, 18, 0, 0, 0, time.UTC)
	session := f.Session(circle, at)
	// Three turns completed at the same instant exercise the tie-breaker.
	for _, ayahs := range [][2]int{{1, 2}, {2, 3}, {4, 4}} {
		f.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 112, From: ayahs[0], To: ayahs[1], CompletedAt: at})
	}
	// Another Surah must not appear in this one.
	f.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 2, From: 5, To: 9, CompletedAt: at})
	f.Assess(circle, student, teacher, 2, "memorized", at)
	f.Assess(circle, student, teacher, 112, "needs_revision", at.AddDate(0, 0, -2))
	f.Assess(circle, student, teacher, 112, "deferred", at.AddDate(0, 0, -1))

	reader := progress.NewReader(f.Pool)
	scope, err := progress.NewResolver(f.Pool).ResolveStudent(ctx, progress.StudentAccess{CallerID: teacher, CircleID: circle, StudentID: student, View: progress.ViewCircle})
	if err != nil {
		t.Fatalf("resolve teacher scope: %v", err)
	}
	first, err := reader.SurahDetail(ctx, scope, 112, progress.Page{Limit: 2})
	if err != nil {
		t.Fatalf("read first page: %v", err)
	}
	second, err := reader.SurahDetail(ctx, scope, 112, pageAfter(t, 2, first.NextCursor))
	if err != nil {
		t.Fatalf("read second page: %v", err)
	}

	seen := map[string]bool{}
	for _, detail := range []progress.SurahDetail{first, second} {
		for _, recitation := range detail.Recitations {
			seen[recitation.ID] = true
		}
		if detail.Surah.RecitationCount != 3 || detail.Surah.CoveragePercent != 100 || !reflect.DeepEqual(detail.CoveredRanges, []progress.AyahRange{{FromAyah: 1, ToAyah: 4}}) {
			t.Fatalf("coverage = %v%% in %v, want the whole Surah on every page", detail.Surah.CoveragePercent, detail.CoveredRanges)
		}
		if len(detail.Assessments) != 2 || detail.Assessments[0].Outcome != progress.OutcomeDeferred || *detail.Assessments[0].TeacherName != "Teacher" {
			t.Fatalf("assessments = %+v, want both on every page, newest first", detail.Assessments)
		}
		if !detail.CanAssess || !detail.AssessmentSuggested {
			t.Fatalf("teacher: can assess %v, suggested %v", detail.CanAssess, detail.AssessmentSuggested)
		}
	}
	if len(first.Recitations) != 2 || len(second.Recitations) != 1 || len(seen) != 3 || second.NextCursor != nil {
		t.Fatalf("pages hold %d and %d recitations, %d distinct", len(first.Recitations), len(second.Recitations), len(seen))
	}

	own, err := reader.SurahDetail(ctx, progress.Self(student, nil), 112, progress.Page{Limit: 20})
	if err != nil || own.CanAssess || own.AssessmentSuggested {
		t.Fatalf("student: can assess %v, suggested %v, error %v", own.CanAssess, own.AssessmentSuggested, err)
	}
}
