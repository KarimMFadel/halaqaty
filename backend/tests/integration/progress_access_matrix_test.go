//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// tokenIsUser replaces Firebase and the session store: the bearer token, the
// session ID, and the local user ID are the same string.
type tokenIsUser struct{}

func (tokenIsUser) Verify(_ context.Context, token string) (*auth.DecodedToken, error) {
	return &auth.DecodedToken{UID: token}, nil
}

func (v tokenIsUser) VerifyAndCheckRevoked(ctx context.Context, token string) (*auth.DecodedToken, error) {
	return v.Verify(ctx, token)
}

func (tokenIsUser) GetByID(_ context.Context, id string) (auth.Session, error) {
	now := time.Now().UTC()
	return auth.Session{ID: id, UserID: id, LastActivityAt: now, ExpiresAt: now.Add(time.Hour)}, nil
}

func (tokenIsUser) Touch(context.Context, string, time.Time) error { return nil }

func (tokenIsUser) GetLocalUserIDByFirebaseUID(_ context.Context, uid string) (string, error) {
	return uid, nil
}

// progressAPI is the real router, handler, resolver, and store.
type progressAPI struct {
	*testsupport.ProgressFixture
	handler http.Handler
	// now is fixed once, so that daysBefore returns equal instants.
	now time.Time
}

func newProgressAPI(t *testing.T) *progressAPI {
	t.Helper()
	f := testsupport.NewProgressFixture(t)
	router := api.NewRouter(api.MiddlewareSet{
		Auth:            middleware.NewAuthMiddleware(tokenIsUser{}, auth.NewSessionService(time.Hour), tokenIsUser{}),
		ProgressHandler: progress.NewHandler(progress.NewReader(f.Pool), progress.NewResolver(f.Pool), progress.NewAssessor(f.Pool), progress.NewAssignments(f.Pool)),
		Logger:          slog.New(slog.DiscardHandler),
	})
	return &progressAPI{ProgressFixture: f, handler: router.Handler(), now: time.Now().UTC().Truncate(time.Second)}
}

func (a *progressAPI) daysBefore(days int) time.Time { return a.now.AddDate(0, 0, -days) }

func (a *progressAPI) request(method, callerID, path, body, key string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, "/api/v1"+path, strings.NewReader(body))
	req.Header.Set(httpconst.HeaderAuthorization, "Bearer "+callerID)
	req.Header.Set(httpconst.HeaderSessionID, callerID)
	if method != http.MethodGet {
		req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
		req.Header.Set(httpconst.HeaderIdempotencyKey, key)
	}
	rec := httptest.NewRecorder()
	a.handler.ServeHTTP(rec, req)
	return rec
}

func (a *progressAPI) get(callerID, path string) *httptest.ResponseRecorder {
	return a.request(http.MethodGet, callerID, path, "", "")
}

// readProgress decodes a successful GET.
func readProgress[T any](t *testing.T, a *progressAPI, callerID, path string) T {
	t.Helper()
	rec := a.get(callerID, path)
	var body T
	if err := json.Unmarshal(rec.Body.Bytes(), &body); rec.Code != http.StatusOK || err != nil {
		t.Fatalf("GET %s: status %d, decode error %v, body %s", path, rec.Code, err, rec.Body.String())
	}
	return body
}

// matrixWorld has a student in two circles. The former teacher left ten days
// ago, between the student's two home sessions and before the newcomer joined.
type matrixWorld struct {
	*progressAPI
	teacher, supervisor, former, otherTeacher, stranger string
	student, newcomer                                   string
	home, other                                         string
	early, late                                         string
	cutoff                                              time.Time
}

func newMatrixWorld(t *testing.T) *matrixWorld {
	t.Helper()
	a := newProgressAPI(t)
	w := &matrixWorld{progressAPI: a, cutoff: a.daysBefore(10)}
	w.teacher, w.supervisor, w.former = a.User("Teacher"), a.User("Supervisor"), a.User("Former")
	w.otherTeacher, w.stranger = a.User("Other teacher"), a.User("Stranger")
	w.student, w.newcomer = a.User("Maryam"), a.User("Newcomer")
	w.home, w.other = a.Circle("Home", w.teacher), a.Circle("Other", w.otherTeacher)
	a.Join(w.home, w.supervisor, "supervisor")
	a.Join(w.home, w.student, "student")
	a.Join(w.home, w.newcomer, "student")
	a.Join(w.other, w.student, "student")
	a.FormerStaff(w.home, w.former, w.cutoff)

	w.early, w.late = a.Session(w.home, a.daysBefore(20)), a.Session(w.home, a.daysBefore(5))
	elsewhere := a.Session(w.other, a.daysBefore(20))
	recite := func(session, student string, surah, to, days int, notes string) {
		a.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: surah, From: 1, To: to, Grade: "repeat", Notes: notes, CompletedAt: a.daysBefore(days)})
	}
	recite(w.early, w.student, 1, 7, 20, "early note")
	recite(w.late, w.student, 2, 5, 5, "late note")
	recite(w.late, w.newcomer, 2, 5, 5, "late note")
	recite(elsewhere, w.student, 3, 5, 20, "other circle")
	a.Attend(w.early, w.student, "present")
	a.Attend(w.late, w.student, "present")
	a.Attend(w.late, w.newcomer, "present")
	a.Attend(elsewhere, w.student, "present")
	return w
}

// callEndpoints returns each progress endpoint's status for one caller.
func (w *matrixWorld) callEndpoints(callerID, circleID, studentID string) map[string]int {
	circle := "/circles/" + circleID
	student := circle + "/progress/" + studentID
	got := map[string]int{
		"summary":  w.get(callerID, circle+"/progress").Code,
		"insights": w.get(callerID, circle+"/surah-insights").Code,
		"stats":    w.get(callerID, student+"/stats").Code,
		"assess":   w.request(http.MethodPost, callerID, student+"/surahs/1/assessments", `{"outcome":"deferred"}`, "matrix").Code,
	}
	for name, path := range map[string]string{"map": "", "sessions": "/sessions", "surah": "/surahs/1", "divisions": "/divisions"} {
		got[name] = w.get(callerID, student+path).Code
		got[name+" all"] = w.get(callerID, student+path+"?scope=all").Code
	}
	return got
}

// matrixRow lists the expected statuses of the circle lists, the student reads
// in one circle and in all circles, and the assessment.
func matrixRow(lists, circle, all, assess int) map[string]int {
	return map[string]int{
		"summary": lists, "insights": lists, "map": circle, "sessions": circle, "surah": circle, "divisions": circle, "stats": circle,
		"map all": all, "sessions all": all, "surah all": all, "divisions all": all, "assess": assess,
	}
}

func TestProgressAccess_EveryRoleOnEveryEndpoint(t *testing.T) {
	w := newMatrixWorld(t)
	archived := w.Circle("Archived", w.teacher)
	w.Join(archived, w.student, "student")
	w.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, archived)
	departed := w.User("Departed")
	w.Attend(w.late, departed, "present")

	const ok, created, forbidden, missing = http.StatusOK, http.StatusCreated, http.StatusForbidden, http.StatusNotFound
	unknown := "00000000-0000-0000-0000-0000000000ff"
	cases := []struct {
		name                    string
		caller, circle, student string
		want                    map[string]int
	}{
		{"student, own records", w.student, w.home, w.student, matrixRow(forbidden, ok, ok, forbidden)},
		{"current teacher", w.teacher, w.home, w.student, matrixRow(ok, ok, ok, created)},
		{"current supervisor", w.supervisor, w.home, w.student, matrixRow(ok, ok, forbidden, forbidden)},
		{"former staff", w.former, w.home, w.student, matrixRow(ok, ok, forbidden, forbidden)},
		{"QS 56: former staff, later student", w.former, w.home, w.newcomer, matrixRow(ok, forbidden, forbidden, forbidden)},
		{"teacher of another circle", w.otherTeacher, w.home, w.student, matrixRow(forbidden, forbidden, forbidden, forbidden)},
		{"another student", w.newcomer, w.home, w.student, matrixRow(forbidden, forbidden, forbidden, forbidden)},
		{"person without recorded staff activity", w.stranger, w.home, w.student, matrixRow(forbidden, forbidden, forbidden, forbidden)},
		{"teacher, circle that does not exist", w.teacher, unknown, w.student, matrixRow(forbidden, forbidden, forbidden, forbidden)},
		{"teacher, archived circle", w.teacher, archived, w.student, matrixRow(ok, ok, forbidden, forbidden)},
		{"teacher, student who left", w.teacher, w.home, departed, matrixRow(ok, ok, forbidden, forbidden)},
		{"teacher, person who was never a student", w.teacher, w.home, w.stranger, matrixRow(ok, missing, forbidden, missing)},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := w.callEndpoints(tc.caller, tc.circle, tc.student); !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("statuses = %v\nwant       %v", got, tc.want)
			}
		})
	}

	t.Run("a refusal says nothing about the record", func(t *testing.T) {
		existing := w.get(w.otherTeacher, "/circles/"+w.home+"/progress/"+w.student)
		absent := w.get(w.otherTeacher, "/circles/"+unknown+"/progress/"+unknown)
		if existing.Body.String() != absent.Body.String() {
			t.Fatalf("refusals differ: %s and %s", existing.Body.String(), absent.Body.String())
		}
	})
	t.Run("former staff who rejoin see the circle again", func(t *testing.T) {
		w.Join(w.home, w.former, "supervisor")
		if got, want := w.callEndpoints(w.former, w.home, w.newcomer), matrixRow(ok, ok, forbidden, forbidden); !reflect.DeepEqual(got, want) {
			t.Fatalf("statuses = %v, want %v", got, want)
		}
	})
}

// No response may mention anything that happened after former staff left.
func TestProgressAccess_FormerStaffResponsesHoldNothingLater(t *testing.T) {
	w := newMatrixWorld(t)
	w.CorrectAttendance(w.early, w.student, "absent", w.daysBefore(2))
	w.Assess(w.home, w.student, w.teacher, 1, "memorized", w.daysBefore(2))
	student := "/circles/" + w.home + "/progress/" + w.student
	// "fixture" is the stored correction reason.
	later := []string{"Newcomer", w.newcomer, w.late, "late note", "fixture", `"absent":1`, `"attendance_status":"absent"`, `"status":"memorized"`, `"outcome"`}
	for _, path := range []string{
		"/circles/" + w.home + "/progress", "/circles/" + w.home + "/surah-insights",
		student, student + "/sessions", student + "/surahs/1", student + "/surahs/2", student + "/divisions", student + "/stats",
	} {
		rec := w.get(w.former, path)
		if rec.Code != http.StatusOK {
			t.Errorf("GET %s: status %d, want 200", path, rec.Code)
		}
		for _, text := range later {
			if strings.Contains(rec.Body.String(), text) {
				t.Errorf("GET %s reveals %q", path, text)
			}
		}
	}
}

func TestCircleProgress_FormerStaffSeeTheCircleAsTheyLeftIt(t *testing.T) {
	w := newMatrixWorld(t)
	w.CorrectAttendance(w.early, w.student, "absent", w.daysBefore(2))
	w.Leave(w.home, w.student)

	got := readProgress[progress.CircleSummary](t, w.progressAPI, w.former, "/circles/"+w.home+"/progress")
	if got.AccessUntil == nil || !got.AccessUntil.Equal(w.cutoff) || len(got.Data) != 1 {
		t.Fatalf("summary until %v lists %d students, want %v and one", got.AccessUntil, len(got.Data), w.cutoff)
	}
	row := got.Data[0]
	if row.StudentID != w.student || row.DisplayName != "Maryam" || row.Attendance.Numerator != 1 || row.Attendance.Denominator != 1 || row.Practice.Numerator != 1 {
		t.Fatalf("row = %+v, want the attended and practiced early session", row)
	}
	if row.LastPracticedAt == nil || !row.LastPracticedAt.Equal(w.daysBefore(20)) {
		t.Fatalf("last practiced %v, want the early recitation", row.LastPracticedAt)
	}
	if row.IsActiveMember != nil || row.SupportFlag != nil || row.SessionsWithoutRecitation != nil {
		t.Fatalf("row = %+v reveals membership or support", row)
	}
}

// QS 62, and the 30-day window of staff who left long ago.
func TestCircleProgress_RatesCoverThirtyDays(t *testing.T) {
	a := newProgressAPI(t)
	teacher, former, student, idle := a.User("Teacher"), a.User("Former"), a.User("Student"), a.User("Amina")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, student, "student")
	a.Join(circle, idle, "student")
	a.FormerStaff(circle, former, a.daysBefore(40))
	for _, day := range []struct {
		before  int
		status  string
		recited bool
	}{{75, "absent", false}, {60, "absent", false}, {45, "present", true}, {31, "absent", false}, {29, "present", true}, {10, "late", false}, {5, "absent", false}} {
		session := a.Session(circle, a.daysBefore(day.before))
		a.Attend(session, student, day.status)
		if day.recited {
			a.Recite(testsupport.Recitation{SessionID: session, StudentID: student, Surah: 1, From: 1, To: 7, CompletedAt: a.daysBefore(day.before)})
		}
	}

	cases := []struct {
		name, caller         string
		students             []string
		attendance, practice [2]int
		lastPracticed        time.Time
	}{
		{"current teacher", teacher, []string{"Amina", "Student"}, [2]int{2, 3}, [2]int{1, 2}, a.daysBefore(29)},
		{"former staff, the days before leaving", former, []string{"Student"}, [2]int{1, 2}, [2]int{1, 1}, a.daysBefore(45)},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := readProgress[progress.CircleSummary](t, a, tc.caller, "/circles/"+circle+"/progress").Data
			names := []string{}
			for _, row := range got {
				names = append(names, row.DisplayName)
			}
			if !reflect.DeepEqual(names, tc.students) {
				t.Fatalf("students = %v, want %v", names, tc.students)
			}
			row := got[len(got)-1]
			if counts := [2]int{row.Attendance.Numerator, row.Attendance.Denominator}; counts != tc.attendance {
				t.Errorf("attendance = %v, want %v", counts, tc.attendance)
			}
			if counts := [2]int{row.Practice.Numerator, row.Practice.Denominator}; counts != tc.practice {
				t.Errorf("practice = %v, want %v", counts, tc.practice)
			}
			if row.LastPracticedAt == nil || !row.LastPracticedAt.Equal(tc.lastPracticed) {
				t.Errorf("last practiced %v, want %v", row.LastPracticedAt, tc.lastPracticed)
			}
		})
	}
	t.Run("a student without sessions has unavailable rates", func(t *testing.T) {
		row := readProgress[progress.CircleSummary](t, a, teacher, "/circles/"+circle+"/progress").Data[0]
		if row.Attendance.Percent != nil || row.Practice.Percent != nil || row.LastPracticedAt != nil || row.IsActiveMember == nil || !*row.IsActiveMember {
			t.Fatalf("row = %+v, want null rates for a current student", row)
		}
	})
}

// QS 6, 7, 41, and 42, each as one student's ended sessions, oldest first.
func TestCircleProgress_SupportCount(t *testing.T) {
	type visit struct {
		status  string
		recited bool
	}
	present, late, excused, absent := visit{"present", false}, visit{"late", false}, visit{"excused", false}, visit{"absent", false}
	six := []visit{present, late, present, present, late, present}
	after := func(more ...visit) []visit { return append(append([]visit{}, six...), more...) }
	cases := []struct {
		name   string
		visits []visit
		count  int
		flag   bool
	}{
		{"no sessions", nil, 0, false},
		{"QS 42: exactly six", six, 6, false},
		{"QS 7: excused pauses, then present", after(excused, present), 7, true},
		{"QS 41: absent resets, then present", after(absent, present), 1, false},
		{"recitation resets", after(visit{"present", true}), 0, false},
		{"QS 6: recitation resets even when absent", after(visit{"absent", true}, present), 1, false},
		{"excused after a recitation resets", after(visit{"excused", true}), 0, false},
	}
	a := newProgressAPI(t)
	teacher := a.User("Teacher")
	circle := a.Circle("Circle", teacher)
	sessions := []string{}
	for i := range 8 {
		sessions = append(sessions, a.Session(circle, a.daysBefore(60-i)))
	}
	for _, tc := range cases {
		student := a.User(tc.name)
		a.Join(circle, student, "student")
		for i, visit := range tc.visits {
			if visit.status == "excused" {
				a.Attend(sessions[i], student, "absent")
				a.CorrectAttendance(sessions[i], student, "excused", a.daysBefore(1))
			} else {
				a.Attend(sessions[i], student, visit.status)
			}
			if visit.recited {
				a.Recite(testsupport.Recitation{SessionID: sessions[i], StudentID: student, Surah: 1, From: 1, To: 7, CompletedAt: a.daysBefore(60 - i)})
			}
		}
	}
	// Two sessions with the same start follow their IDs.
	first, second := "00000000-0000-0000-0000-000000000001", "00000000-0000-0000-0000-000000000002"
	for _, id := range []string{first, second} {
		a.Exec(`UPDATE sessions SET id = $2::uuid WHERE id = $1::uuid`, a.Session(circle, a.daysBefore(40)), id)
	}
	for name, statuses := range map[string][2]string{"absent first": {"absent", "present"}, "absent second": {"present", "absent"}, "recited in both": {"present", "present"}} {
		student := a.User(name)
		a.Join(circle, student, "student")
		for i, id := range []string{first, second} {
			a.Attend(id, student, statuses[i])
			if name == "recited in both" {
				a.Recite(testsupport.Recitation{SessionID: id, StudentID: student, Surah: 1, From: 1, To: 7, CompletedAt: a.daysBefore(40)})
			}
		}
	}

	rows := map[string]progress.CircleStudent{}
	for _, row := range readProgress[progress.CircleSummary](t, a, teacher, "/circles/"+circle+"/progress").Data {
		rows[row.DisplayName] = row
	}
	check := func(name string, count int, flag bool) {
		t.Run(name, func(t *testing.T) {
			row := rows[name]
			if row.SessionsWithoutRecitation == nil || row.SupportFlag == nil {
				t.Fatalf("row = %+v, want a support count", row)
			}
			if *row.SessionsWithoutRecitation != count || *row.SupportFlag != flag {
				t.Fatalf("count %d, flag %v; want %d and %v", *row.SessionsWithoutRecitation, *row.SupportFlag, count, flag)
			}
		})
	}
	for _, tc := range cases {
		check(tc.name, tc.count, tc.flag)
	}
	check("absent first", 1, false)
	check("absent second", 0, false)
	check("recited in both", 0, false)
}

func TestProgress_ClosedAccounts(t *testing.T) {
	a := newProgressAPI(t)
	teacher, former, recorded, unrecorded := a.User("Teacher"), a.User("Former"), a.User("Recorded"), a.User("Unrecorded")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, recorded, "student")
	a.Join(circle, unrecorded, "student")
	a.Attend(a.Session(circle, a.daysBefore(20)), recorded, "present")
	a.FormerStaff(circle, former, a.daysBefore(10))
	a.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = ANY($1::uuid[])`, []string{former, recorded, unrecorded})

	students := readProgress[progress.CircleSummary](t, a, teacher, "/circles/"+circle+"/progress").Data
	if len(students) != 1 || students[0].StudentID != recorded || students[0].IsActiveMember == nil || *students[0].IsActiveMember {
		t.Errorf("students = %+v, want only the recorded one, not active", students)
	}
	if circles := readProgress[progress.FormerCircleList](t, a, former, "/progress/former-circles").Data; len(circles) != 0 {
		t.Errorf("closed account still has former circles %+v", circles)
	}
}

// QS 7 and 42: seven raises the flag, and a correction recomputes it.
func TestCircleProgress_SupportFlagFollowsCorrections(t *testing.T) {
	a := newProgressAPI(t)
	teacher, supervisor, student := a.User("Teacher"), a.User("Supervisor"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, supervisor, "supervisor")
	a.Join(circle, student, "student")
	attend := func(days int, status string) string {
		session := a.Session(circle, a.daysBefore(days))
		a.Attend(session, student, status)
		return session
	}
	check := func(state string, count int, flag bool) {
		t.Helper()
		for _, caller := range []string{teacher, supervisor} {
			row := readProgress[progress.CircleSummary](t, a, caller, "/circles/"+circle+"/progress").Data[0]
			if row.SessionsWithoutRecitation == nil || *row.SessionsWithoutRecitation != count || *row.SupportFlag != flag {
				t.Fatalf("%s: row = %+v, want count %d and flag %v", state, row, count, flag)
			}
		}
	}
	// Older than the 30-day window, which must not limit the count.
	sessions := []string{}
	for i := range 6 {
		sessions = append(sessions, attend(60-i, "present"))
	}
	check("six sessions", 6, false)
	a.CorrectAttendance(attend(50, "absent"), student, "excused", a.daysBefore(1))
	attend(49, "present")
	check("excused, then present", 7, true)
	a.CorrectAttendance(sessions[2], student, "absent", a.daysBefore(1))
	check("third session corrected to absent", 4, false)
	running := attend(1, "present")
	a.Exec(`UPDATE sessions SET status = 'active', actual_end = NULL WHERE id = $1::uuid`, running)
	a.Recite(testsupport.Recitation{SessionID: running, StudentID: student, Surah: 1, From: 1, To: 3, Grade: "good", CompletedAt: a.daysBefore(1)})
	check("attendance and a recitation in a session that has not ended", 4, false)
}

// QS 45, with withheld grades and the window that ends when staff left.
func TestSurahInsights_RankRecentVisibleWeakGrades(t *testing.T) {
	a := newProgressAPI(t)
	teacher, former, first, second := a.User("Teacher"), a.User("Former"), a.User("First"), a.User("Second")
	circle, other := a.Circle("Circle", teacher), a.Circle("Other", teacher)
	a.FormerStaff(circle, former, a.daysBefore(20))
	recite := func(circleID, student string, surah, days int, grade string) string {
		return a.Recite(testsupport.Recitation{SessionID: a.Session(circleID, a.daysBefore(days)), StudentID: student, Surah: surah, From: 1, To: 3, Grade: grade, CompletedAt: a.daysBefore(days)})
	}
	recite(circle, first, 2, 29, "repeat")
	recite(circle, first, 2, 28, "needs_review")
	recite(circle, first, 3, 31, "repeat")
	recite(circle, first, 4, 5, "repeat")
	recite(circle, second, 5, 5, "acceptable")
	recite(other, second, 6, 5, "repeat")
	// Graded while the former teacher was there; corrected after they left.
	a.Regrade(recite(circle, second, 2, 27, "repeat"), "needs_review", a.daysBefore(1))
	a.Regrade(recite(circle, second, 7, 27, "good"), "repeat", a.daysBefore(1))

	cases := []struct {
		name, caller string
		want         [][3]int
	}{
		{"current teacher", teacher, [][3]int{{2, 3, 2}, {4, 1, 1}, {7, 1, 1}}},
		{"former staff", former, [][3]int{{2, 2, 1}, {3, 1, 1}}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := [][3]int{}
			for _, row := range readProgress[progress.SurahInsights](t, a, tc.caller, "/circles/"+circle+"/surah-insights").Data {
				got = append(got, [3]int{row.SurahID, row.WeakGradeCount, row.StudentCount})
			}
			if !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("surah, weak grades, students = %v, want %v", got, tc.want)
			}
		})
	}
}

func TestFormerCircles_ListOnlyCirclesTheCallerLeft(t *testing.T) {
	a := newProgressAPI(t)
	teacher, former := a.User("Teacher"), a.User("Former")
	left, rejoined, current := a.Circle("Left", teacher), a.Circle("Rejoined", teacher), a.Circle("Current", teacher)
	a.FormerStaff(left, former, a.daysBefore(90))
	a.FormerStaff(left, former, a.daysBefore(30))
	a.FormerStaff(rejoined, former, a.daysBefore(20))
	a.Join(rejoined, former, "supervisor")
	a.Join(current, former, "teacher")

	got := readProgress[progress.FormerCircleList](t, a, former, "/progress/former-circles").Data
	if len(got) != 1 || got[0].CircleID != left || got[0].CircleName != "Left" || !got[0].AccessUntil.Equal(a.daysBefore(30)) {
		t.Fatalf("former circles = %+v, want Left until the latest departure", got)
	}
	// Someone who became a student there is still former staff.
	a.Exec(`UPDATE circle_members SET role = 'student' WHERE circle_id = $1::uuid AND user_id = $2::uuid`, current, former)
	if got := readProgress[progress.FormerCircleList](t, a, former, "/progress/former-circles").Data; len(got) != 2 || got[0].CircleID != current {
		t.Fatalf("former circles = %+v, want Current first", got)
	}
	if body := a.get(teacher, "/progress/former-circles").Body.String(); strings.TrimSpace(body) != `{"data":[]}` {
		t.Fatalf("current staff body = %s, want an empty list", body)
	}
}
