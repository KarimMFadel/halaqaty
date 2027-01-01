//go:build integration

package integration

import (
	"context"
	"errors"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/jackc/pgx/v5"
)

// homeProgress is one circle whose teacher and student joined long ago.
type homeProgress struct {
	*testsupport.ProgressFixture
	t                        *testing.T
	teacher, student, circle string
	resolver                 *progress.Resolver
	reader                   *progress.Reader
	now                      time.Time
}

func newHomeProgress(t *testing.T) *homeProgress {
	t.Helper()
	f := testsupport.NewProgressFixture(t)
	h := &homeProgress{
		ProgressFixture: f, t: t, now: time.Now(),
		resolver: progress.NewResolver(f.Pool), reader: progress.NewReader(f.Pool),
	}
	h.teacher = h.User("Teacher")
	h.circle = h.Circle("Circle", h.teacher)
	h.student = h.joined(h.circle, "Student", 300)
	return h
}

func (h *homeProgress) daysAgo(days int) time.Time { return h.now.AddDate(0, 0, -days) }

// joined adds a student who joined that many days ago.
func (h *homeProgress) joined(circle, name string, days int) string {
	h.t.Helper()
	student := h.User(name)
	h.Join(circle, student, "student")
	h.Exec(`UPDATE circle_members SET joined_at = $3 WHERE circle_id = $1::uuid AND user_id = $2::uuid`, circle, student, h.daysAgo(days))
	return student
}

// recite stores a turn, in a session of its own, that many days ago.
func (h *homeProgress) recite(circle, student string, days int, turn testsupport.Recitation) string {
	h.t.Helper()
	turn.CompletedAt = h.daysAgo(days)
	turn.StudentID, turn.SessionID = student, h.Session(circle, turn.CompletedAt.Add(-time.Minute))
	return h.Recite(turn)
}

// excuseFrom excuses a student from the circle's sessions of that many days ago.
func (h *homeProgress) excuseFrom(student string, days int) {
	h.t.Helper()
	rows, err := h.Pool.Query(context.Background(), `SELECT id::text FROM sessions WHERE circle_id = $1::uuid AND actual_start BETWEEN $2::timestamptz - INTERVAL '1 hour' AND $2::timestamptz`, h.circle, h.daysAgo(days))
	if err != nil {
		h.t.Fatal(err)
	}
	sessions, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil || len(sessions) == 0 {
		h.t.Fatalf("sessions of %d days ago = %v, %v", days, sessions, err)
	}
	for _, session := range sessions {
		h.Attend(session, student, "absent")
		h.CorrectAttendance(session, student, "excused", h.daysAgo(days))
	}
}

func (h *homeProgress) staffHome(caller, sessionCircle string) progress.StaffHome {
	h.t.Helper()
	scope, err := h.resolver.ResolveStaffCircles(context.Background(), caller)
	if err != nil {
		h.t.Fatal(err)
	}
	home, err := h.reader.StaffHome(context.Background(), scope, time.UTC, sessionCircle)
	if err != nil {
		h.t.Fatal(err)
	}
	return home
}

func (h *homeProgress) studentHome(student string, parts ...progress.AssignmentPart) progress.StudentHome {
	h.t.Helper()
	home, err := h.reader.StudentHome(context.Background(), student, parts)
	if err != nil {
		h.t.Fatal(err)
	}
	return home
}

func quietIDs(home progress.StaffHome) []string {
	ids := []string{}
	for _, student := range home.Quiet {
		ids = append(ids, student.ID)
	}
	return ids
}

func TestHomeProgress_NewStudentHasAnEmptyJourneyOnly(t *testing.T) {
	h := newHomeProgress(t)
	home := h.studentHome(h.student)
	if want := (progress.StudentHome{Journey: progress.Journey{Juz: make([]float64, 30)}}); !reflect.DeepEqual(home, want) {
		t.Fatalf("home = %+v, want %+v", home, want)
	}
}

func TestHomeProgress_StudentSeesTheirGradesAcrossCircles(t *testing.T) {
	h := newHomeProgress(t)
	other := h.Circle("Other", h.teacher)
	before := testsupport.Recitation{Surah: 67, From: 1, To: 10, Grade: "good"}
	weak := testsupport.Recitation{Surah: 67, From: 2, To: 11, Grade: "repeat", Notes: "Mind the long vowels"}
	h.recite(h.circle, h.student, 9, before)
	h.recite(h.circle, h.student, 5, testsupport.Recitation{Surah: 67, From: 1, To: 10})
	id := h.recite(other, h.student, 3, weak)
	h.recite(h.circle, h.student, 30, testsupport.Recitation{Surah: 66, From: 5, ToSurah: 67, To: 4, Grade: "needs_review"})
	h.recite(h.circle, h.student, 1, testsupport.Recitation{Surah: 66, From: 5, ToSurah: 67, To: 4, Grade: "excellent"})

	home := h.studentHome(h.student)
	if home.WeakGrade == nil || home.WeakGrade.RecitationID != id || home.WeakGrade.Note != weak.Notes {
		t.Fatalf("weak grade = %+v, want the turn of 3 days ago with its note", home.WeakGrade)
	}
	if steps := home.WeakGrade.Steps; len(steps) != 2 || steps[0].Grade != queue.GradeGood || steps[1].Grade != queue.GradeRepeat {
		t.Errorf("steps = %+v, want good then repeat, without the turn that has no grade", steps)
	}
	if home.Improvement == nil || home.Improvement.Range.SurahID != 66 || *home.Improvement.Range.ToSurahID != 67 {
		t.Errorf("improvement = %+v, want the range across two Surahs", home.Improvement)
	}
	if home.Proof == nil || home.Proof.Range.SurahID != 66 {
		t.Errorf("proof = %+v, want the range that was weak", home.Proof)
	}
}

func TestHomeProgress_AssignmentThatCompletesASurahReplacesTheMilestone(t *testing.T) {
	h := newHomeProgress(t)
	h.recite(h.circle, h.student, 2, testsupport.Recitation{Surah: 67, From: 1, To: 22})
	h.recite(h.circle, h.student, 9, testsupport.Recitation{Surah: 70, From: 1, To: 38})

	if home := h.studentHome(h.student); home.CompletesSurahID != 0 || home.Milestone == nil || home.Milestone.SurahID != 70 {
		t.Fatalf("without an assignment: %d and %+v, want no completed Surah and Surah 70, 6 Ayahs from its end", home.CompletesSurahID, home.Milestone)
	}
	part := progress.AssignmentPart{Range: progress.AssignedRange{SurahID: 70, FromAyah: 30, ToAyah: 44}}
	home := h.studentHome(h.student, part)
	if home.CompletesSurahID != 70 || home.Milestone == nil || home.Milestone.SurahID != 67 || home.Milestone.CoveredAyahs != 22 {
		t.Fatalf("with an assignment: %d and %+v, want 70 and Surah 67 with 22 Ayahs", home.CompletesSurahID, home.Milestone)
	}
}

func TestHomeProgress_RevisionAndSteadySessions(t *testing.T) {
	h := newHomeProgress(t)
	for i, days := range []int{40, 20, 10, 2} {
		surah := 110 + i
		session := h.Session(h.circle, h.daysAgo(days))
		h.Attend(session, h.student, "present")
		h.Recite(testsupport.Recitation{SessionID: session, StudentID: h.student, Surah: surah, From: 1, To: 3, Type: "revision", CompletedAt: h.daysAgo(days)})
		h.Assess(h.circle, h.student, h.teacher, surah, "memorized", h.daysAgo(41))
	}
	h.Attend(h.Session(h.circle, h.daysAgo(1)), h.student, "absent")

	home := h.studentHome(h.student)
	if want := (progress.RevisionAges{UpTo7: 1, UpTo14: 1, UpTo21: 1, Stale: 1}); home.Revision == nil || *home.Revision != want {
		t.Errorf("revision = %+v, want %+v", home.Revision, want)
	}
	if home.SteadySessions == nil || *home.SteadySessions != 4 {
		t.Errorf("steady sessions = %v, want 4", home.SteadySessions)
	}
}

func TestHomeProgress_WhoNeedsYou(t *testing.T) {
	h := newHomeProgress(t)
	turn := testsupport.Recitation{Surah: 67, From: 1, To: 5}
	lately := h.joined(h.circle, "13 days", 300)
	h.recite(h.circle, lately, 13, turn)
	quiet := h.joined(h.circle, "14 days", 300)
	h.recite(h.circle, quiet, 14, turn)
	longer := h.joined(h.circle, "40 days", 300)
	h.recite(h.circle, longer, 40, turn)
	never := h.joined(h.circle, "Never recited", 20)
	h.joined(h.circle, "Joined 13 days ago", 13)
	returned := h.joined(h.circle, "Left and joined again", 16)
	h.recite(h.circle, returned, 100, turn)
	excused := h.joined(h.circle, "Excused", 300)
	h.recite(h.circle, excused, 15, turn)
	left := h.joined(h.circle, "Left", 300)
	h.recite(h.circle, left, 30, turn)
	h.Leave(h.circle, left)
	closed := h.joined(h.circle, "Closed account", 300)
	h.recite(h.circle, closed, 30, turn)
	h.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, closed)
	h.recite(h.circle, h.student, 1, turn)
	// Every session since their recitation excused this student.
	for _, days := range []int{14, 13, 1} {
		h.excuseFrom(excused, days)
	}

	home := h.staffHome(h.teacher, "")
	if got, want := quietIDs(home), []string{longer, never, returned, quiet}; !slices.Equal(got, want) {
		t.Fatalf("quiet = %+v, want 40 days, never recited, joined again, 14 days", home.Quiet)
	}
	if home.Quiet[0].DisplayName != "40 days" || !home.Quiet[0].HasRecited || home.Quiet[1].HasRecited || home.Quiet[2].HasRecited {
		t.Errorf("quiet = %+v, want names, and a recitation for the first one only since they joined", home.Quiet)
	}
	if got := progress.DaysSince(home.Quiet[3].Since, h.now, time.UTC); got != 14 {
		t.Errorf("days since = %d, want 14", got)
	}
}

func TestHomeProgress_QuietStudentNeedsTwoSessionsSince(t *testing.T) {
	h := newHomeProgress(t)
	h.recite(h.circle, h.student, 20, testsupport.Recitation{Surah: 67, From: 1, To: 5})
	h.Session(h.circle, h.daysAgo(10))
	if got := quietIDs(h.staffHome(h.teacher, "")); len(got) != 0 {
		t.Fatalf("quiet after one session = %v, want none: the circle did not meet", got)
	}
	h.Session(h.circle, h.daysAgo(5))
	if got := quietIDs(h.staffHome(h.teacher, "")); !slices.Equal(got, []string{h.student}) {
		t.Fatalf("quiet after two sessions = %v, want the student", got)
	}
}

func TestHomeProgress_CompletedSurahs(t *testing.T) {
	h := newHomeProgress(t)
	other := h.Circle("Other", h.teacher)
	h.Join(other, h.student, "student")
	complete := func(days int, turn testsupport.Recitation) { h.recite(h.circle, h.student, days, turn) }
	complete(50, testsupport.Recitation{Surah: 67, From: 1, To: 20})
	complete(6, testsupport.Recitation{Surah: 67, From: 21, To: 30})
	complete(8, testsupport.Recitation{Surah: 112, From: 1, To: 4})
	complete(2, testsupport.Recitation{Surah: 112, From: 1, To: 2})
	complete(31, testsupport.Recitation{Surah: 113, From: 1, To: 5})
	complete(3, testsupport.Recitation{Surah: 68, From: 1, To: 51})
	complete(1, testsupport.Recitation{Surah: 109, From: 4, ToSurah: 111, To: 2})
	h.recite(other, h.student, 3, testsupport.Recitation{Surah: 68, From: 52, To: 52})

	home := h.staffHome(h.teacher, "")
	type surah struct {
		id         int
		isGoodNews bool
	}
	got := []surah{}
	for _, c := range home.Complete {
		if c.CircleID != h.circle || c.ID != h.student || c.DisplayName != "Student" || !c.WaitsForDecision {
			t.Errorf("completed = %+v, want the student in the circle, waiting for a decision", c)
		}
		got = append(got, surah{c.SurahID, c.IsGoodNews})
	}
	if want := []surah{{110, true}, {112, false}, {67, true}}; !reflect.DeepEqual(got, want) {
		t.Fatalf("completed = %v, want %v: never from two circles together", got, want)
	}
}

func TestHomeProgress_GoodNewsWaitsForAGradeThatIsNotWeak(t *testing.T) {
	type turn struct {
		days, from, to int
		grade          string
	}
	for name, test := range map[string]struct {
		turns []turn
		want  bool
	}{
		"not graded":                                        {[]turn{{2, 1, 52, ""}}, true},
		"acceptable":                                        {[]turn{{2, 1, 52, "acceptable"}}, true},
		"the last part is to be repeated":                   {[]turn{{40, 1, 33, "good"}, {2, 34, 52, "repeat"}}, false},
		"an older part needs review":                        {[]turn{{40, 1, 33, "needs_review"}, {2, 34, 52, "good"}}, false},
		"a good grade after the weak one":                   {[]turn{{3, 1, 52, "repeat"}, {2, 1, 52, "good"}}, true},
		"the weak part made up weeks later":                 {[]turn{{40, 1, 33, "good"}, {20, 34, 52, "repeat"}, {2, 30, 52, "good"}}, true},
		"only some of the weak part made up":                {[]turn{{3, 1, 52, "repeat"}, {2, 1, 40, "good"}}, false},
		"the weak part made up in two turns":                {[]turn{{4, 1, 52, "repeat"}, {3, 1, 26, "good"}, {2, 27, 52, "good"}}, true},
		"recited again without a grade":                     {[]turn{{3, 1, 52, "repeat"}, {2, 1, 52, ""}}, false},
		"a weak grade after the good one":                   {[]turn{{3, 1, 52, "good"}, {2, 1, 10, "repeat"}}, false},
		"complete before, weak and made up again this week": {[]turn{{40, 1, 52, "good"}, {3, 1, 52, "repeat"}, {2, 1, 52, "good"}}, false},
		"weak and made up before this week":                 {[]turn{{40, 1, 52, "good"}, {20, 1, 52, "repeat"}, {10, 1, 52, "good"}, {2, 1, 52, ""}}, false},
	} {
		t.Run(name, func(t *testing.T) {
			h := newHomeProgress(t)
			for _, r := range test.turns {
				h.recite(h.circle, h.student, r.days, testsupport.Recitation{Surah: 68, From: r.from, To: r.to, Grade: r.grade})
			}
			complete := h.staffHome(h.teacher, "").Complete
			if len(complete) != 1 || !complete[0].WaitsForDecision {
				t.Fatalf("completed = %+v, want the Surah waiting for a decision whatever its grade", complete)
			}
			if got := complete[0].IsGoodNews; got != test.want {
				t.Errorf("good news = %t, want %t", got, test.want)
			}
		})
	}
}

func TestHomeProgress_WeakGradeAcrossSurahsHoldsBackEachOfThem(t *testing.T) {
	h := newHomeProgress(t)
	h.recite(h.circle, h.student, 3, testsupport.Recitation{Surah: 112, From: 1, ToSurah: 114, To: 6, Grade: "repeat"})
	h.recite(h.circle, h.student, 2, testsupport.Recitation{Surah: 113, From: 1, To: 5, Grade: "good"})
	got := map[int]bool{}
	for _, c := range h.staffHome(h.teacher, "").Complete {
		got[c.SurahID] = c.IsGoodNews
	}
	if want := map[int]bool{112: false, 113: true, 114: false}; !reflect.DeepEqual(got, want) {
		t.Errorf("good news by Surah = %v, want %v: only the one made up", got, want)
	}
}

func TestHomeProgress_GradeInAnotherCircleDoesNotMakeUpForAWeakOne(t *testing.T) {
	h := newHomeProgress(t)
	other := h.Circle("Other", h.teacher)
	h.Join(other, h.student, "student")
	h.recite(h.circle, h.student, 3, testsupport.Recitation{Surah: 112, From: 1, To: 4, Grade: "repeat"})
	h.recite(other, h.student, 2, testsupport.Recitation{Surah: 112, From: 1, To: 4, Grade: "good"})
	got := map[string]bool{}
	for _, c := range h.staffHome(h.teacher, "").Complete {
		got[c.CircleID] = c.IsGoodNews
	}
	if want := map[string]bool{h.circle: false, other: true}; !reflect.DeepEqual(got, want) {
		t.Errorf("good news by circle = %v, want %v", got, want)
	}
}

func TestHomeProgress_AssessmentWaitsUntilATeacherDecides(t *testing.T) {
	h := newHomeProgress(t)
	supervisor := h.User("Supervisor")
	h.Join(h.circle, supervisor, "supervisor")
	h.recite(h.circle, h.student, 5, testsupport.Recitation{Surah: 112, From: 1, To: 4})
	waits := func(caller string) bool {
		t.Helper()
		complete := h.staffHome(caller, "").Complete
		if len(complete) != 1 {
			t.Fatalf("completed = %+v, want one Surah", complete)
		}
		return complete[0].WaitsForDecision
	}
	if !waits(h.teacher) || waits(supervisor) {
		t.Fatal("a new complete Surah must wait for the teacher, and not for the supervisor")
	}
	h.Assess(h.circle, h.student, h.teacher, 112, "deferred", h.daysAgo(4))
	if waits(h.teacher) {
		t.Fatal("a deferred Surah waits again before a new recitation")
	}
	h.recite(h.circle, h.student, 3, testsupport.Recitation{Surah: 112, From: 1, To: 4})
	if !waits(h.teacher) {
		t.Fatal("a deferred Surah does not wait after a new recitation")
	}
	h.Assess(h.circle, h.student, h.teacher, 112, "memorized", h.daysAgo(2))
	h.recite(h.circle, h.student, 1, testsupport.Recitation{Surah: 112, From: 1, To: 4})
	if waits(h.teacher) {
		t.Fatal("a memorized Surah still waits")
	}
}

func TestHomeProgress_SurahToWatchIsTheFirstInsightWithTwoStudents(t *testing.T) {
	h := newHomeProgress(t)
	second, third := h.joined(h.circle, "Second", 300), h.joined(h.circle, "Third", 300)
	weak := func(circle, student string, surah, days int) {
		h.recite(circle, student, days, testsupport.Recitation{Surah: surah, From: 1, To: 3, Grade: "repeat"})
	}
	for range 4 {
		weak(h.circle, h.student, 114, 2)
	}
	weak(h.circle, h.student, 67, 2)
	weak(h.circle, second, 67, 31)
	if got := h.staffHome(h.teacher, "").SurahToWatch; got != nil {
		t.Fatalf("surah to watch = %+v, want none from one student", got)
	}
	weak(h.circle, second, 67, 3)
	weak(h.circle, third, 67, 3)
	other := h.Circle("Other", h.teacher)
	weak(other, h.student, 67, 2)
	weak(other, second, 67, 2)

	want := progress.WeakSurah{CircleID: h.circle, SurahID: 67, WeakGradeCount: 3, StudentCount: 3}
	if got := h.staffHome(h.teacher, "").SurahToWatch; got == nil || *got != want {
		t.Fatalf("surah to watch = %+v, want %+v without adding circles", got, want)
	}
	circle, err := h.resolver.ResolveActiveCircle(context.Background(), h.teacher, h.circle)
	if err != nil {
		t.Fatal(err)
	}
	insights, err := h.reader.SurahInsights(context.Background(), circle)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.ContainsFunc(insights.Data, func(i progress.SurahInsight) bool {
		return i.SurahID == 67 && i.WeakGradeCount == want.WeakGradeCount && i.StudentCount == want.StudentCount
	}) {
		t.Errorf("the circle's insights = %+v, want the same numbers as Home", insights.Data)
	}
}

func TestHomeProgress_LastSessions(t *testing.T) {
	h := newHomeProgress(t)
	second := h.joined(h.circle, "Second", 300)
	if got := h.staffHome(h.teacher, "").LastSessions; got.CircleID != "" || len(got.Sessions) != 0 {
		t.Fatalf("last sessions = %+v, want none", got)
	}
	sessions := []string{}
	for week := 8; week >= 1; week-- {
		session := h.Session(h.circle, h.daysAgo(7*week))
		h.Attend(session, h.student, "present")
		h.Attend(session, second, "absent")
		sessions = append(sessions, session)
	}
	h.Session(h.circle, h.daysAgo(3))
	last := sessions[len(sessions)-1]
	h.Recite(testsupport.Recitation{SessionID: last, StudentID: h.student, Surah: 67, From: 1, To: 5, CompletedAt: h.daysAgo(7)})
	h.CorrectAttendance(last, second, "excused", h.daysAgo(6))
	h.Exec(`UPDATE users SET deleted_at = NOW(), erase_after = NOW(), erased_at = NOW() WHERE id = $1::uuid`, second)
	other := h.Circle("Other", h.teacher)
	h.Attend(h.Session(other, h.daysAgo(1)), h.student, "late")

	got := h.staffHome(h.teacher, h.circle).LastSessions
	if got.CircleID != h.circle || len(got.Sessions) != 6 || got.Sessions[0].SessionID != sessions[2] {
		t.Fatalf("last sessions = %+v, want the last six with students, oldest first", got)
	}
	if want := (progress.SessionTotals{SessionID: last, Attended: 1, Recited: 1, Students: 2}); got.Sessions[5] != want {
		t.Errorf("last session = %+v, want %+v with the erased person", got.Sessions[5], want)
	}
	if want := (progress.SessionTotals{SessionID: sessions[6], Attended: 1, Students: 2}); got.Sessions[4] != want {
		t.Errorf("session before = %+v, want %+v", got.Sessions[4], want)
	}
	if got := h.staffHome(h.teacher, "").LastSessions; got.CircleID != other || len(got.Sessions) != 1 {
		t.Errorf("without a session's circle = %+v, want the circle that met last", got)
	}
}

func TestHomeProgress_StaffReadOnlyTheirActiveCircles(t *testing.T) {
	h := newHomeProgress(t)
	for _, days := range []int{30, 20, 18} {
		h.recite(h.circle, h.student, days, testsupport.Recitation{Surah: 112, From: 1, To: 4, Grade: "repeat"})
	}
	h.recite(h.circle, h.joined(h.circle, "Second", 300), 18, testsupport.Recitation{Surah: 112, From: 1, To: 4, Grade: "repeat"})
	h.Session(h.circle, h.daysAgo(3))
	h.Session(h.circle, h.daysAgo(2))
	former := h.User("Former teacher")
	h.FormerStaff(h.circle, former, h.daysAgo(1))
	stranger := h.User("Stranger")
	h.Circle("Their own", stranger)

	for name, caller := range map[string]string{"former staff": former, "a stranger": stranger, "a student": h.student} {
		home := h.staffHome(caller, "")
		if len(home.Quiet)+len(home.Complete)+len(home.LastSessions.Sessions) != 0 || home.SurahToWatch != nil {
			t.Errorf("%s reads %+v, want nothing", name, home)
		}
	}
	scope, err := h.resolver.ResolveStaffCircles(context.Background(), stranger)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := h.reader.StaffHome(context.Background(), scope, time.UTC, h.circle); !errors.Is(err, progress.ErrForbidden) {
		t.Errorf("sessions of another circle: %v, want forbidden", err)
	}
	if home := h.staffHome(h.teacher, ""); len(home.Quiet) != 2 || len(home.Complete) != 2 || home.SurahToWatch == nil {
		t.Fatalf("the teacher reads %+v, want both students", home)
	}
	h.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, h.circle)
	if home := h.staffHome(h.teacher, ""); len(home.Quiet)+len(home.Complete) != 0 {
		t.Errorf("an archived circle shows %+v", home)
	}
}
