//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/home"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/google/uuid"
)

// homeAccess has two circles with a live session each. Every student completed
// a Surah three days ago, so whoever may see them sees them by name.
type homeAccess struct {
	*homeProgress
	handler                                  http.Handler
	supervisor, classmate, other, otherOwner string
	otherCircle                              string
}

func newHomeAccess(t *testing.T) *homeAccess {
	t.Helper()
	a := &homeAccess{homeProgress: newHomeProgress(t)}
	a.handler = api.NewRouter(api.MiddlewareSet{
		Auth:        middleware.NewAuthMiddleware(tokenIsUser{}, auth.NewSessionService(time.Hour), tokenIsUser{}),
		HomeHandler: home.NewHandler(home.NewService(home.NewSources(a.Pool))),
		Logger:      slog.New(slog.DiscardHandler),
	}).Handler()
	a.supervisor = a.User("Supervisor")
	a.Join(a.circle, a.supervisor, "supervisor")
	a.Exec(`UPDATE profiles SET display_name = 'STUDENT-ONE' WHERE user_id = $1::uuid`, a.student)
	a.classmate = a.joined(a.circle, "STUDENT-TWO", 300)
	a.otherOwner = a.User("Other owner")
	a.otherCircle = a.Circle("Other circle", a.otherOwner)
	a.other = a.joined(a.otherCircle, "STUDENT-ELSEWHERE", 300)
	for student, circle := range map[string]string{a.student: a.circle, a.classmate: a.circle, a.other: a.otherCircle} {
		a.recite(circle, student, 3, testsupport.Recitation{Surah: 112, From: 1, To: 4})
	}
	for _, circle := range []string{a.circle, a.otherCircle} {
		a.Exec(`UPDATE sessions SET status = 'active', actual_end = NULL WHERE id = $1::uuid`, a.Session(circle, a.now.Add(-time.Minute)))
	}
	return a
}

func (a *homeAccess) read(caller string) (home.Home, string) {
	a.t.Helper()
	req := httptest.NewRequest(http.MethodGet, "/api/v1/users/me/home", nil)
	req.Header.Set(httpconst.HeaderAuthorization, "Bearer "+caller)
	req.Header.Set(httpconst.HeaderSessionID, caller)
	rec := httptest.NewRecorder()
	a.handler.ServeHTTP(rec, req)
	var answer home.Home
	if err := json.Unmarshal(rec.Body.Bytes(), &answer); rec.Code != http.StatusOK || err != nil {
		a.t.Fatalf("status %d, decode error %v, body %s", rec.Code, err, rec.Body.String())
	}
	return answer, rec.Body.String()
}

// expect checks the sides and exactly which students the answer names.
func (a *homeAccess) expect(who, caller, sides string, students ...string) home.Home {
	a.t.Helper()
	answer, body := a.read(caller)
	got := []string{}
	if answer.Learning != nil {
		got = append(got, "learning")
	}
	if answer.Circles != nil {
		got = append(got, "circles")
	}
	if answer.Start != nil {
		got = append(got, "start")
	}
	if strings.Join(got, " ") != sides {
		a.t.Errorf("%s: sides %v, want %s", who, got, sides)
	}
	for _, name := range []string{"STUDENT-ONE", "STUDENT-TWO", "STUDENT-ELSEWHERE"} {
		wanted := false
		for _, student := range students {
			wanted = wanted || student == name
		}
		if strings.Contains(body, name) != wanted {
			a.t.Errorf("%s: names %s = %v, want %v in %s", who, name, !wanted, wanted, body)
		}
	}
	return answer
}

func TestHomeAccess_EachRoleSeesOnlyItsOwn(t *testing.T) {
	a := newHomeAccess(t)
	teacher := a.expect("teacher", a.teacher, "circles", "STUDENT-ONE", "STUDENT-TWO")
	if waiting := teacher.Circles.Waiting.Assessments; len(waiting) != 2 {
		t.Errorf("teacher's assessments = %+v, want both students", waiting)
	}
	if readiness := teacher.Circles.Readiness; readiness == nil || readiness.StudentCount != 2 || len(readiness.WithoutAssignment) != 2 {
		t.Errorf("readiness = %+v, want both students without an assignment", readiness)
	}
	supervisor := a.expect("supervisor", a.supervisor, "circles", "STUDENT-ONE", "STUDENT-TWO")
	if waiting := supervisor.Circles.Waiting.Assessments; len(waiting) != 0 {
		t.Errorf("supervisor's assessments = %+v, want none: only teachers decide", waiting)
	}
	if !teacher.Circles.CanAssess || supervisor.Circles.CanAssess {
		t.Errorf("can assess: teacher %v, supervisor %v, want only the teacher", teacher.Circles.CanAssess, supervisor.Circles.CanAssess)
	}
	student := a.expect("student", a.student, "learning")
	if student.Learning.Journey.Juz[29] == 0 || student.Learning.Session == nil || student.Learning.Session.CircleID != a.circle {
		t.Errorf("student = %+v, want their own journey and session", student.Learning)
	}
	a.expect("nobody", a.User("Nobody"), "start")
}

func TestHomeAccess_TwoRolesStayApart(t *testing.T) {
	a := newHomeAccess(t)
	a.Join(a.otherCircle, a.student, "supervisor")
	answer := a.expect("student who supervises elsewhere", a.student, "learning circles", "STUDENT-ELSEWHERE")
	if answer.Learning.Session.CircleID != a.circle || answer.Circles.Session.CircleID != a.otherCircle {
		t.Errorf("sessions = %+v and %+v, want one per side", answer.Learning.Session, answer.Circles.Session)
	}
}

func TestHomeAccess_ArchivedCircleHasNoSession(t *testing.T) {
	a := newHomeAccess(t)
	a.Join(a.otherCircle, a.student, "student")
	a.planned(a.otherCircle, false)
	planned := a.now.AddDate(0, 0, 2).UTC().Format(time.DateOnly)
	if days := a.expect("student of two circles", a.student, "learning").Learning.SessionDays; !slices.Contains(days, planned) {
		t.Fatalf("days = %v, want %s", days, planned)
	}
	a.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, a.otherCircle)
	if days := a.expect("student after archiving", a.student, "learning").Learning.SessionDays; slices.Contains(days, planned) {
		t.Errorf("days = %v, want none of the archived circle", days)
	}
}

func TestHomeAccess_NewsNamesOnlyWhatThePersonMaySee(t *testing.T) {
	a := newHomeAccess(t)
	a.Exec(`UPDATE circles SET name = 'CIRCLE-NAME' WHERE id = $1::uuid`, a.circle)
	a.Exec(`UPDATE profiles SET display_name = 'WRITER-NAME' WHERE user_id = $1::uuid`, a.teacher)
	grade := a.recite(a.circle, a.student, 1, testsupport.Recitation{Surah: 112, From: 1, To: 2})
	foreign := a.recite(a.circle, a.classmate, 1, testsupport.Recitation{Surah: 110, From: 1, To: 2})
	news := func(when string, mayRead bool, want ...string) {
		t.Helper()
		answer, body := a.read(a.student)
		got := []string{}
		for _, line := range answer.News {
			got = append(got, string(line.Type))
			if (line.CircleName != nil || line.Person != nil) != mayRead {
				t.Errorf("%s: %+v names someone or a circle = %v, want %v", when, line, !mayRead, mayRead)
			}
		}
		if !slices.Equal(got, want) {
			t.Errorf("%s: news %v, want %v", when, got, want)
		}
		if !mayRead && (strings.Contains(body, "CIRCLE-NAME") || strings.Contains(body, "WRITER-NAME")) {
			t.Errorf("%s: the answer still names the circle or the writer: %s", when, body)
		}
	}
	a.message(a.teacher, a.circle, "", a.student, a.daysAgo(1))
	a.message(a.teacher, "", a.student, a.student, a.daysAgo(2))
	a.notice(a.student, notifications.EventGradePosted, notifications.SourceRecitation, grade, a.daysAgo(3))
	excuse := uuid.NewString()
	a.Exec(`INSERT INTO attendance_excuse_requests (id, circle_id, student_id, session_id, reason, submitted_at)
		VALUES ($1::uuid, $2::uuid, $3::uuid, $4::uuid, 'reason', NOW())`, excuse, a.circle, a.student, a.planned(a.circle, false))
	a.notice(a.student, notifications.EventExcuseDecided, notifications.SourceExcuseRequest, excuse, a.daysAgo(4))
	news("member", true, "group_message", "private_message", "grade_posted")

	a.Exec(`INSERT INTO user_blocks (blocker_user_id, blocked_user_id) VALUES ($1::uuid, $2::uuid)`, a.student, a.teacher)
	news("after blocking the writer", true, "grade_posted", "excuse_decided")
	a.Exec(`DELETE FROM user_blocks`)
	a.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, a.circle)
	news("after archiving", false, "grade_posted", "excuse_decided")
	a.Exec(`UPDATE circles SET is_archived = FALSE WHERE id = $1::uuid`, a.circle)
	a.Leave(a.circle, a.student)
	news("after leaving", false, "grade_posted", "excuse_decided")

	a.Exec(`DELETE FROM notifications`)
	a.notice(a.student, notifications.EventGradePosted, notifications.SourceRecitation, foreign, a.daysAgo(1))
	if answer, _ := a.read(a.student); len(answer.News) != 1 || answer.News[0].Range != nil {
		t.Errorf("a notice of someone else's grade tells %+v, want no range", answer.News)
	}
}

func TestHomeAccess_EndsWithTheMembership(t *testing.T) {
	a := newHomeAccess(t)
	a.Leave(a.circle, a.supervisor)
	a.expect("former supervisor", a.supervisor, "start")
	a.Leave(a.circle, a.classmate)
	a.expect("teacher after a student left", a.teacher, "circles", "STUDENT-ONE")
	left := a.expect("student who left", a.classmate, "start")
	if left.Start.Journey.Juz[29] == 0 {
		t.Error("the student who left lost the journey, which is theirs")
	}
	a.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, a.circle)
	a.expect("teacher of an archived circle", a.teacher, "start")
	a.expect("student of an archived circle", a.student, "start")
}

func TestHomeAccess_ClosedAndErasedPeople(t *testing.T) {
	a := newHomeAccess(t)
	service := home.NewService(home.NewSources(a.Pool))
	closed := func(when, student string) {
		t.Helper()
		a.expect("teacher after a student's account was "+when, a.teacher, "circles", "STUDENT-TWO")
		answer, err := service.Get(context.Background(), student)
		if err != nil || answer.Learning != nil || answer.Circles != nil {
			t.Errorf("%s account still has %+v, %v", when, answer, err)
		}
	}
	a.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, a.student)
	closed("closed", a.student)
	a.Exec(`UPDATE users SET erase_after = NOW(), erased_at = NOW() WHERE id = $1::uuid`, a.student)
	closed("erased", a.student)
	a.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, a.teacher)
	if answer, err := service.Get(context.Background(), a.teacher); err != nil || answer.Circles != nil {
		t.Errorf("closed teacher still sees %+v, %v", answer.Circles, err)
	}
}
