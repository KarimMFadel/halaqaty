//go:build integration

package integration

import (
	"context"
	"net/http"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
)

func TestExcuseAccess_EveryRoleOnEveryEndpoint(t *testing.T) {
	a := newExcuseAPI(t)
	schedule := a.mondays()
	outsider := a.User("Outsider")
	formerTeacher, formerStudent := a.User("Former teacher"), a.User("Former student")
	a.Join(a.circle, formerTeacher, "teacher")
	a.Join(a.circle, formerStudent, "student")
	otherTeacher := a.User("Other teacher")
	a.Circle("Elsewhere", otherTeacher)

	owned := a.submit(dateTarget(schedule, excuseMonday))
	left := a.decode(a.trySubmit(formerStudent, dateTarget(schedule, excuseMonday), "Left"), http.StatusCreated)
	a.Leave(a.circle, formerTeacher)
	a.Leave(a.circle, formerStudent)

	type access struct{ submit, list, read, edit, decide int }
	for _, tc := range []struct {
		name, caller string
		request      attendance.ExcuseRequest
		want         access
	}{
		{"outsider", outsider, owned, access{403, 403, 404, 404, 404}},
		{"teacher of another circle", otherTeacher, owned, access{403, 403, 404, 404, 404}},
		{"former teacher", formerTeacher, owned, access{403, 403, 404, 404, 404}},
		{"another student", a.classmate, owned, access{201, 200, 404, 404, 404}},
		{"former student on their own request", formerStudent, left, access{403, 200, 200, 403, 403}},
		{"former student on another request", formerStudent, owned, access{403, 200, 404, 404, 404}},
		{"student", a.student, owned, access{201, 200, 200, 200, 403}},
		{"supervisor", a.supervisor, owned, access{403, 200, 200, 403, 200}},
		{"teacher", a.teacher, owned, access{403, 200, 200, 403, 200}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a.t = t
			version := int64(a.count(`SELECT version FROM attendance_excuse_requests WHERE id=$1::uuid`, tc.request.ID))
			got := access{
				submit: a.trySubmit(tc.caller, dateTarget(schedule, excuseMonday.AddDate(0, 0, 7)), "Reason").Code,
				list:   a.get(tc.caller, "/circles/"+a.circle+"/excuse-requests").Code,
				read:   a.get(tc.caller, "/excuse-requests/"+tc.request.ID).Code,
				edit:   a.tryEdit(tc.caller, tc.request.ID, "Edited", version).Code,
			}
			version = int64(a.count(`SELECT version FROM attendance_excuse_requests WHERE id=$1::uuid`, tc.request.ID))
			got.decide = a.tryDecide(tc.caller, tc.request.ID, "approved", version).Code
			if got != tc.want {
				t.Fatalf("statuses = %+v, want %+v", got, tc.want)
			}
		})
	}
	a.t = t
	for _, request := range a.list(formerStudent, "").Data {
		if *request.StudentID != formerStudent {
			t.Fatalf("former student sees %+v", request)
		}
	}
	for _, path := range []string{"/excuse-requests/" + a.circle, "/excuse-requests/none"} {
		a.expect(a.get(a.teacher, path), http.StatusNotFound)
	}
}

func TestExcuseAccess_NobodyDecidesTheirOwnAfterARoleChange(t *testing.T) {
	a := newExcuseAPI(t)
	session := a.endedSession()
	request := a.submit(sessionTarget(session))
	for _, role := range []string{"supervisor", "teacher"} {
		a.Exec(`UPDATE circle_members SET role=$3 WHERE circle_id=$1::uuid AND user_id=$2::uuid`, a.circle, a.student, role)
		for _, decision := range []string{"approved", "rejected"} {
			a.expect(a.tryDecide(a.student, request.ID, decision, request.Version), http.StatusForbidden)
		}
		a.expect(a.send(a.student, http.MethodPatch, "/sessions/"+session+"/attendance/"+a.student, map[string]any{"status": "excused", "reason": "Mine"}), http.StatusForbidden)
		a.expect(a.tryEdit(a.student, request.ID, "Edited", request.Version), http.StatusForbidden)
	}
	if a.decisions(request.ID) != 0 {
		t.Fatal("own decision was stored")
	}
	a.expectEffective(session, "absent")
	a.decide(request, "approved")
}

func TestExcuseAccess_FormerStaffLoseRequestsAndReasons(t *testing.T) {
	a := newExcuseAPI(t)
	request := a.submit(sessionTarget(a.endedSession()))
	if got := a.read(a.supervisor, request.ID); got.Reason == nil || *got.Reason != "PRIVATE-CANARY" || *got.StudentName != "Maryam" || got.CircleName != "Home" {
		t.Fatalf("supervisor reads %+v", got)
	}
	a.Leave(a.circle, a.supervisor)
	for _, path := range []string{"/excuse-requests/" + request.ID, "/circles/" + a.circle + "/excuse-requests", "/circles/" + a.circle + "/progress", "/circles/" + a.circle + "/progress/" + a.student + "/sessions"} {
		if body := a.get(a.supervisor, path).Body.String(); strings.Contains(body, "PRIVATE-CANARY") || strings.Contains(body, request.ID) {
			t.Fatalf("former supervisor reads the excuse from %s: %s", path, body)
		}
	}
}

func TestExcusePrivacy_ReasonStaysInTheRequest(t *testing.T) {
	a := newExcuseAPI(t)
	session := a.endedSession()
	request := a.submit(sessionTarget(session))
	conflict := a.trySubmit(a.student, sessionTarget(session), "SECOND-CANARY")
	a.expect(conflict, http.StatusConflict)
	a.decide(request, "approved")

	attendancePath := "/sessions/" + session + "/attendance"
	studentProgress := "/circles/" + a.circle + "/progress/" + a.student
	bodies := map[string]string{"conflict": conflict.Body.String(), "logs": a.logs.String()}
	for _, path := range []string{attendancePath, studentProgress, studentProgress + "/sessions", studentProgress + "/stats", "/circles/" + a.circle + "/progress", "/circles/" + a.circle + "/surah-insights"} {
		rec := a.get(a.teacher, path)
		a.expect(rec, http.StatusOK)
		bodies[path] = rec.Body.String()
	}
	var stored string
	if err := a.Pool.QueryRow(context.Background(), `SELECT concat_ws(' ',
		(SELECT string_agg(n::text, ' ') FROM notifications n),
		(SELECT string_agg(c::text, ' ') FROM attendance_corrections c),
		(SELECT string_agg(d::text, ' ') FROM attendance_excuse_decisions d))`).Scan(&stored); err != nil {
		t.Fatal(err)
	}
	bodies["stored records"] = stored
	for place, text := range bodies {
		if strings.Contains(text, "CANARY") {
			t.Errorf("the private reason appears in %s", place)
		}
	}
	if !strings.Contains(bodies[attendancePath], `"reason":"excuse_approved"`) {
		t.Errorf("attendance does not explain the change: %s", bodies[attendancePath])
	}
}

func TestExcuseNotifications_ReachCurrentStaffAndTheStudentOnly(t *testing.T) {
	a := newExcuseAPI(t)
	former, closedStaff := a.User("Former"), a.User("Closed")
	a.Join(a.circle, former, "teacher")
	a.Leave(a.circle, former)
	a.Join(a.circle, closedStaff, "supervisor")
	a.Exec(`UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, closedStaff)
	request := a.decide(a.submit(sessionTarget(a.endedSession())), "approved")
	a.decide(request, "rejected")

	for user, want := range map[string][2]int{a.teacher: {1, 0}, a.supervisor: {1, 0}, a.student: {0, 2}, a.classmate: {0, 0}, former: {0, 0}, closedStaff: {0, 0}} {
		if got := [2]int{a.notices(user, "excuse_requested"), a.notices(user, "excuse_decided")}; got != want {
			t.Errorf("notices = %v, want %v", got, want)
		}
	}
	if got := a.count(`SELECT count(*) FROM notifications WHERE source_ref_type='excuse_request' AND source_ref_id=$1::uuid
		AND title || body !~* 'maryam|approved|rejected|absent|excused|home'`, request.ID); got != 4 {
		t.Errorf("neutral notices = %d, want 4", got)
	}
}

func TestExcuseNotifications_PushEligibility(t *testing.T) {
	ctx := context.Background()
	for _, tc := range []struct {
		name               string
		change             func(a *excuseAPI)
		requested, decided bool
	}{
		{"unchanged", func(*excuseAPI) {}, true, true},
		{"archived circle", func(a *excuseAPI) { a.archive() }, false, false},
		{"reviewer left", func(a *excuseAPI) { a.Leave(a.circle, a.teacher) }, false, true},
		{"reviewer demoted", func(a *excuseAPI) {
			a.Exec(`UPDATE circle_members SET role='student' WHERE circle_id=$1::uuid AND user_id=$2::uuid`, a.circle, a.teacher)
		}, false, true},
		{"reviewer account closed", func(a *excuseAPI) { a.Exec(`UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, a.teacher) }, false, true},
		{"student left", func(a *excuseAPI) { a.Leave(a.circle, a.student) }, true, true},
		{"student account closed", func(a *excuseAPI) { a.Exec(`UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, a.student) }, false, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := newExcuseAPI(t)
			request := a.submit(dateTarget(a.mondays(), excuseMonday))
			tc.change(a)
			eligible := func(kind notifications.EventType, user string, source notifications.SourceRefType) bool {
				ok, err := a.excuses.NotificationEligible(ctx, notifications.DispatchIntent{Type: kind, UserID: uuid.MustParse(user), SourceRef: notifications.SourceRef{Type: source, ID: uuid.MustParse(request.ID)}})
				if err != nil {
					t.Fatal(err)
				}
				return ok
			}
			if got := eligible(notifications.EventExcuseRequested, a.teacher, notifications.SourceExcuseRequest); got != tc.requested {
				t.Errorf("request push = %t, want %t", got, tc.requested)
			}
			if got := eligible(notifications.EventExcuseDecided, a.student, notifications.SourceExcuseRequest); got != tc.decided {
				t.Errorf("decision push = %t, want %t", got, tc.decided)
			}
			if eligible(notifications.EventExcuseDecided, a.classmate, notifications.SourceExcuseRequest) || eligible(notifications.EventExcuseRequested, a.student, notifications.SourceExcuseRequest) || eligible(notifications.EventExcuseRequested, a.teacher, notifications.SourceCircle) {
				t.Error("a push is eligible for the wrong person or source")
			}
		})
	}
}

func TestExcuse_AccountClosureKeepsTheReason(t *testing.T) {
	a := newExcuseAPI(t)
	session := a.endedSession()
	request := a.submit(sessionTarget(session))
	if _, err := auth.NewSessionRepository(a.Pool).CloseAccount(context.Background(), a.student, auth.AccountClosure{Kind: auth.ClosureDeletion}); err != nil {
		t.Fatalf("close account: %v", err)
	}
	closed := a.read(a.teacher, request.ID)
	if closed.Reason == nil {
		t.Fatal("closing the account erased the reason before the 30 days passed")
	}
	a.expect(a.tryEdit(a.student, request.ID, "Again", request.Version), http.StatusForbidden)
	a.expect(a.trySubmit(a.student, sessionTarget(a.endedSession()), "Again"), http.StatusForbidden)
	a.decide(closed, "approved")
	a.expectEffective(session, "excused")
	if got := a.notices(a.student, "excuse_decided"); got != 0 {
		t.Fatalf("closed account received %d notices", got)
	}
}
