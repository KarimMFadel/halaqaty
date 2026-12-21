//go:build integration

package integration

import (
	"context"
	"net/http"
	"net/url"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// Each step runs after the session ended with the student absent. "approve"
// and "reject" use the current version.
func TestExcuse_DecisionsAndCorrectionsAfterTheSession(t *testing.T) {
	a := newExcuseAPI(t)
	for _, tc := range []struct {
		name  string
		steps []string
		want  string
	}{
		{"pending changes nothing", nil, "absent"},
		{"approval excuses an absence", []string{"approve"}, "excused"},
		{"rejecting a pending request changes nothing", []string{"reject"}, "absent"},
		{"rejecting a pending request keeps a direct Excused", []string{"excused", "reject"}, "excused"},
		{"approval keeps Present", []string{"present", "approve", "finalize"}, "present"},
		{"approval keeps Late", []string{"late", "approve"}, "late"},
		{"direct Absent after approval", []string{"approve", "absent", "finalize"}, "absent"},
		{"approval again after a direct Absent", []string{"approve", "absent", "approve"}, "excused"},
		{"rejection after approval", []string{"approve", "reject", "finalize"}, "absent"},
		{"rejection after approval and a direct Excused", []string{"approve", "excused", "reject"}, "absent"},
		{"rejection restores a direct Present", []string{"approve", "present", "excused", "reject"}, "present"},
		{"rejection keeps a direct Late", []string{"approve", "late", "reject"}, "late"},
		{"approval after rejection", []string{"reject", "approve"}, "excused"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a.t = t
			session := a.endedSession()
			request := a.submit(sessionTarget(session))
			for _, step := range tc.steps {
				switch step {
				case "approve":
					request = a.decide(request, "approved")
				case "reject":
					request = a.decide(request, "rejected")
				case "finalize":
					a.finalizeAgain(session)
				default:
					a.correct(session, a.student, step)
				}
			}
			a.expectEffective(session, tc.want)
			if got := a.read(a.student, request.ID).AttendanceStatus; got == nil || string(*got) != tc.want {
				t.Fatalf("request attendance = %v, want %s", got, tc.want)
			}
		})
	}
}

func TestExcuse_RejectionReturnsActualAttendance(t *testing.T) {
	a := newExcuseAPI(t)
	session := a.startAdHoc()
	request := a.decide(a.submit(sessionTarget(session)), "approved")
	a.join(session, a.student)
	a.end(session)
	a.expectEffective(session, "present")
	a.correct(session, a.student, "excused")
	a.decide(request, "rejected")
	a.expectEffective(session, "present")
}

func TestExcuse_EarlierApprovalAppliesOnceWhenTheSessionEnds(t *testing.T) {
	ctx := context.Background()
	for _, tc := range []struct {
		name string
		end  func(a *excuseAPI, session string)
	}{
		{"manual", func(a *excuseAPI, session string) { a.end(session) }},
		{"empty for five minutes", func(a *excuseAPI, session string) {
			a.Exec(`UPDATE sessions SET actual_start = NOW() - INTERVAL '6 minutes' WHERE id = $1::uuid`, session)
			a.Exec(`DELETE FROM session_participant_presence WHERE session_id = $1::uuid`, session)
			if ended, expired, err := a.sessions.EndExpiredSession(ctx, session, true); err != nil || !expired || ended.EndReason != sessions.EndReasonIdleTimeout {
				a.t.Fatalf("idle end = %+v, %t, %v", ended, expired, err)
			}
		}},
		{"four hours", func(a *excuseAPI, session string) {
			a.Exec(`UPDATE sessions SET actual_start = NOW() - INTERVAL '5 hours' WHERE id = $1::uuid`, session)
			if ended, expired, err := a.sessions.EndExpiredSession(ctx, session, false); err != nil || !expired || ended.EndReason != sessions.EndReasonDurationLimit {
				a.t.Fatalf("duration end = %+v, %t, %v", ended, expired, err)
			}
		}},
		{"four hours in a circle archived since", func(a *excuseAPI, session string) {
			a.archive()
			a.Exec(`UPDATE sessions SET actual_start = NOW() - INTERVAL '5 hours' WHERE id = $1::uuid`, session)
			if _, expired, err := a.sessions.EndExpiredSession(ctx, session, false); err != nil || !expired {
				a.t.Fatalf("archived end = %t, %v", expired, err)
			}
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := newExcuseAPI(t)
			schedule := a.mondays()
			request := a.submit(dateTarget(schedule, excuseMonday))
			if request.AttendanceStatus != nil || !request.IsApplicable || request.StartsAt == nil || request.SessionTitle == nil || *request.SessionTitle != "Hifz" {
				t.Fatalf("request for a future date = %+v", request)
			}
			a.decide(request, "approved")
			session := a.startOccurrence(schedule, excuseMonday)
			a.finalizeAgain(session)
			a.expectEffective(session, "")
			tc.end(a, session)
			a.expectEffective(session, "excused")
			if got := a.effective(session, a.classmate); got != "absent" {
				t.Fatalf("classmate = %q, want absent", got)
			}
			a.finalizeAgain(session)
			if got := a.count(`SELECT count(*) FROM attendance_corrections WHERE session_id=$1::uuid AND user_id=$2::uuid
				AND actor_id=$3::uuid AND reason='excuse_approved' AND excuse_decision_id IS NOT NULL`, session, a.student, a.teacher); got != 1 {
				t.Fatalf("excuse corrections = %d, want 1", got)
			}
		})
	}
}

func TestExcuse_LaterDirectAbsentSurvivesRepeatedFinalization(t *testing.T) {
	a := newExcuseAPI(t)
	session := a.startAdHoc()
	a.decide(a.submit(sessionTarget(session)), "approved")
	a.end(session)
	a.correct(session, a.student, "absent")
	a.finalizeAgain(session)
	a.finalizeAgain(session)
	a.expectEffective(session, "absent")
}

func TestExcuse_RejectedOrPendingBeforeTheSessionLeavesAbsence(t *testing.T) {
	a := newExcuseAPI(t)
	for name, decisions := range map[string][]string{"pending": nil, "rejected": {"rejected"}, "approved then rejected": {"approved", "rejected"}} {
		t.Run(name, func(t *testing.T) {
			a.t = t
			session := a.startAdHoc()
			request := a.submit(sessionTarget(session))
			for _, decision := range decisions {
				request = a.decide(request, decision)
			}
			a.end(session)
			a.expectEffective(session, "absent")
		})
	}
}

func TestExcuse_RepeatedDecisionsAreSafe(t *testing.T) {
	a := newExcuseAPI(t)
	session := a.endedSession()
	request := a.submit(sessionTarget(session))
	approved := a.decide(request, "approved")
	repeated := a.decode(a.tryDecide(a.supervisor, request.ID, "approved", request.Version), http.StatusOK)
	if repeated.Version != approved.Version || len(repeated.Decisions) != 1 || a.decisions(request.ID) != 1 || a.notices(a.student, "excuse_decided") != 1 {
		t.Fatalf("repeated approval = %+v with %d notices, want no new decision", repeated, a.notices(a.student, "excuse_decided"))
	}

	a.correct(session, a.student, "absent")
	a.expect(a.tryDecide(a.teacher, request.ID, "approved", request.Version), http.StatusConflict)
	a.expectEffective(session, "absent")

	rejected := a.decode(a.tryDecide(a.supervisor, request.ID, "rejected", approved.Version), http.StatusOK)
	a.correct(session, a.student, "excused")
	a.decode(a.tryDecide(a.teacher, request.ID, "rejected", 1), http.StatusOK)
	a.expectEffective(session, "excused")
	if rejected.Version != approved.Version+1 || a.decisions(request.ID) != 2 || a.notices(a.student, "excuse_decided") != 2 {
		t.Fatalf("after a change of decision: %+v, %d decisions", rejected, a.decisions(request.ID))
	}
	if rejected.Decisions[0].Decision != "rejected" || *rejected.Decisions[0].DecidedByName != "Supervisor" || *rejected.Decisions[1].DecidedByName != "Teacher" {
		t.Fatalf("decisions = %+v, want the newest first with names", rejected.Decisions)
	}
	a.expect(a.tryDecide(a.teacher, request.ID, "approved", 1), http.StatusConflict)
}

func TestExcuse_Editing(t *testing.T) {
	a := newExcuseAPI(t)
	request := a.submit(dateTarget(a.mondays(), excuseMonday))
	edited := a.decode(a.tryEdit(a.student, request.ID, "  Second text ", request.Version), http.StatusOK)
	if edited.Reason == nil || *edited.Reason != "Second text" || edited.Version != request.Version+1 || !edited.SubmittedAt.Equal(request.SubmittedAt) {
		t.Fatalf("pending edit = %+v", edited)
	}
	if got := a.notices(a.teacher, "excuse_requested"); got != 1 {
		t.Fatalf("reviewers notified %d times, want once", got)
	}
	a.expect(a.tryDecide(a.teacher, request.ID, "approved", request.Version), http.StatusConflict)
	a.expect(a.tryEdit(a.student, request.ID, "Stale", request.Version), http.StatusConflict)

	rejected := a.decide(edited, "rejected")
	again := a.decode(a.tryEdit(a.student, request.ID, "Third text", rejected.Version), http.StatusOK)
	if again.Status != "pending" || again.Version != rejected.Version+1 || !again.SubmittedAt.After(request.SubmittedAt) || len(again.Decisions) != 1 {
		t.Fatalf("new explanation = %+v", again)
	}
	for _, reviewer := range []string{a.teacher, a.supervisor} {
		if got := a.notices(reviewer, "excuse_requested"); got != 2 {
			t.Fatalf("reviewer notified %d times, want twice", got)
		}
	}
	approved := a.decide(again, "approved")
	a.expect(a.tryEdit(a.student, request.ID, "Too late", approved.Version), http.StatusConflict)
	if got := a.read(a.teacher, request.ID); *got.Reason != "Third text" {
		t.Fatalf("reason = %q, want the last accepted one", *got.Reason)
	}
}

func TestExcuse_OneRequestPerOccurrence(t *testing.T) {
	a := newExcuseAPI(t)
	schedule := a.mondays()
	byDate := a.submit(dateTarget(schedule, excuseMonday))
	session := a.startOccurrence(schedule, excuseMonday)
	bySession := a.submit(sessionTarget(session))
	if bySession.ID != byDate.ID || bySession.Target.SessionID != nil || bySession.Target.ScheduleID == nil || *bySession.Target.ScheduleID != schedule || *bySession.Target.OriginalLocalDate != "2035-01-01" {
		t.Fatalf("request by session = %+v, want the request made by date", bySession)
	}
	a.expect(a.trySubmit(a.student, sessionTarget(session), "Different"), http.StatusConflict)
	a.expect(a.trySubmit(a.student, dateTarget(schedule, excuseMonday), "Different"), http.StatusConflict)
	if got := a.notices(a.teacher, "excuse_requested"); got != 1 {
		t.Fatalf("teacher notified %d times, want once", got)
	}

	other := a.oneOff()
	first := a.submit(sessionTarget(other))
	if first.ID == byDate.ID || first.Target.SessionID == nil || *first.Target.SessionID != other || first.SessionTitle == nil || *first.SessionTitle != "Review" {
		t.Fatalf("one-off request = %+v", first)
	}
	a.decode(a.trySubmit(a.classmate, sessionTarget(other), "PRIVATE-CANARY"), http.StatusCreated)
}

// A student in two circles may explain an absence only to the circle it belongs
// to. Otherwise the other circle's teacher could change attendance here.
func TestExcuse_TargetsStayInTheirOwnCircle(t *testing.T) {
	a := newExcuseAPI(t)
	elsewhere := a.Circle("Elsewhere", a.User("Other teacher"))
	a.Join(elsewhere, a.student, "student")
	schedule := a.mondays()
	started := excuseMonday.AddDate(0, 0, 7)
	a.end(a.startOccurrence(schedule, started))
	targets := []struct {
		name   string
		target map[string]any
	}{
		{"ended session", sessionTarget(a.endedSession())},
		{"planned session", sessionTarget(a.oneOff())},
		{"schedule date", dateTarget(schedule, excuseMonday)},
		{"schedule date that started", dateTarget(schedule, started)},
	}
	for _, tc := range targets {
		t.Run(tc.name, func(t *testing.T) {
			a.t = t
			throughElsewhere := func(reason string) {
				t.Helper()
				a.expect(a.send(a.student, http.MethodPost, "/circles/"+elsewhere+"/excuse-requests", map[string]any{"target": tc.target, "reason": reason}), http.StatusNotFound)
			}
			throughElsewhere("Reason")
			a.expect(a.trySubmit(a.student, tc.target, "Reason"), http.StatusCreated)
			// The other circle must not learn that the request exists.
			throughElsewhere("Reason")
			throughElsewhere("Another reason")
		})
	}
	if got := a.count(`SELECT count(*) FROM attendance_excuse_requests WHERE circle_id = $1::uuid`, elsewhere); got != 0 {
		t.Fatalf("the other circle holds %d requests", got)
	}
}

func TestExcuse_TargetsThatCannotBeExcused(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	schedule, cancelledOneOff := a.mondays(), a.oneOff()
	cancelled := true
	if _, err := a.planned.Change(ctx, scheduling.ChangePlannedSessionCommand{ActorID: a.teacher, SessionID: cancelledOneOff, IdempotencyKey: a.key(), ExpectedVersion: 1, Cancelled: &cancelled}); err != nil {
		t.Fatal(err)
	}
	cancelledDate := excuseMonday.AddDate(0, 0, 7)
	if _, err := a.schedules.ChangeOccurrence(ctx, scheduling.ChangeOccurrenceCommand{ActorID: a.teacher, CircleID: a.circle, ScheduleID: schedule, IdempotencyKey: a.key(), OriginalLocalDate: cancelledDate, ExpectedSeriesVersion: 1, Cancelled: &cancelled}); err != nil {
		t.Fatal(err)
	}
	missed := a.endedSession()
	newcomer := a.User("Newcomer")
	a.Join(a.circle, newcomer, "student")
	elsewhere := a.Circle("Elsewhere", a.User("Other teacher"))
	foreign := a.Session(elsewhere, a.daysBefore(1))

	for _, tc := range []struct {
		name, caller string
		target       map[string]any
	}{
		{"unknown session", a.student, sessionTarget(a.circle)},
		{"session of another circle", a.student, sessionTarget(foreign)},
		{"cancelled one-off", a.student, sessionTarget(cancelledOneOff)},
		{"cancelled occurrence", a.student, dateTarget(schedule, cancelledDate)},
		{"date outside the series", a.student, dateTarget(schedule, excuseMonday.AddDate(0, 0, 1))},
		{"unknown schedule", a.student, dateTarget(a.circle, excuseMonday)},
		{"ended session before joining", newcomer, sessionTarget(missed)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a.t = t
			a.expect(a.trySubmit(tc.caller, tc.target, "Reason"), http.StatusNotFound)
		})
	}
	if got := a.count(`SELECT count(*) FROM attendance_excuse_requests`); got != 0 {
		t.Fatalf("refused submissions stored %d requests", got)
	}
}

func TestExcuse_ChangedPlans(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	schedule := a.mondays()
	kept := a.submit(dateTarget(schedule, excuseMonday))
	moved := a.submit(dateTarget(schedule, excuseMonday.AddDate(0, 0, 7)))
	removed := a.submit(dateTarget(schedule, excuseMonday.AddDate(0, 0, 14)))
	approved := a.decide(a.submit(dateTarget(schedule, excuseMonday.AddDate(0, 0, 21))), "approved")

	newDate := excuseMonday.AddDate(0, 0, 9)
	if _, err := a.schedules.ChangeOccurrence(ctx, scheduling.ChangeOccurrenceCommand{ActorID: a.teacher, CircleID: a.circle, ScheduleID: schedule, IdempotencyKey: a.key(), OriginalLocalDate: excuseMonday.AddDate(0, 0, 7), ExpectedSeriesVersion: 1, ReplacementLocalDate: &newDate}); err != nil {
		t.Fatal(err)
	}
	tuesdays := weeklyPlan(2, excuseMonday.AddDate(0, 0, 15))
	tuesdays.EffectiveLocalDate = excuseMonday.AddDate(0, 0, 14)
	if _, err := a.schedules.Change(ctx, scheduling.ChangeScheduleCommand{ActorID: a.teacher, CircleID: a.circle, ScheduleID: schedule, IdempotencyKey: a.key(), ExpectedVersion: 1, EffectiveLocalDate: tuesdays.EffectiveLocalDate, Plan: tuesdays}); err != nil {
		t.Fatal(err)
	}

	a.decide(a.read(a.teacher, kept.ID), "approved")
	stillMoved := a.read(a.student, moved.ID)
	if !stillMoved.IsApplicable || !stillMoved.StartsAt.Equal(newDate.Add(17*60*60*1e9)) {
		t.Fatalf("moved occurrence = %+v, want it applicable on the new date", stillMoved)
	}
	a.decide(stillMoved, "rejected")

	stale := a.read(a.student, removed.ID)
	if stale.IsApplicable || stale.Status != "pending" || stale.StartsAt == nil || stale.SessionTitle == nil || *stale.SessionTitle != "Hifz" {
		t.Fatalf("removed occurrence = %+v, want history that no longer applies", stale)
	}
	a.expect(a.tryDecide(a.teacher, removed.ID, "approved", stale.Version), http.StatusConflict)
	a.expect(a.tryEdit(a.student, removed.ID, "New text", stale.Version), http.StatusConflict)
	a.expect(a.trySubmit(a.student, dateTarget(schedule, excuseMonday.AddDate(0, 0, 28)), "Removed date"), http.StatusNotFound)
	a.expect(a.tryDecide(a.teacher, approved.ID, "rejected", approved.Version), http.StatusConflict)
	a.expect(a.tryDecide(a.teacher, approved.ID, "approved", 1), http.StatusOK)
	a.submit(dateTarget(schedule, excuseMonday.AddDate(0, 0, 15)))

	oneOff := a.submit(sessionTarget(a.oneOff()))
	cancelled := true
	if _, err := a.planned.Change(ctx, scheduling.ChangePlannedSessionCommand{ActorID: a.teacher, SessionID: *oneOff.Target.SessionID, IdempotencyKey: a.key(), ExpectedVersion: 1, Cancelled: &cancelled}); err != nil {
		t.Fatal(err)
	}
	if a.read(a.teacher, oneOff.ID).IsApplicable {
		t.Fatal("cancelled one-off is still applicable")
	}
	a.expect(a.tryDecide(a.teacher, oneOff.ID, "approved", oneOff.Version), http.StatusConflict)
}

func TestExcuse_ArchivedCircleIsReadOnly(t *testing.T) {
	a := newExcuseAPI(t)
	schedule := a.mondays()
	pending := a.submit(dateTarget(schedule, excuseMonday))
	approved := a.decide(a.submit(dateTarget(schedule, excuseMonday.AddDate(0, 0, 7))), "approved")
	a.archive()

	a.expect(a.trySubmit(a.student, dateTarget(schedule, excuseMonday.AddDate(0, 0, 14)), "Reason"), http.StatusForbidden)
	a.expect(a.tryEdit(a.student, pending.ID, "New text", pending.Version), http.StatusForbidden)
	a.expect(a.tryDecide(a.teacher, pending.ID, "approved", pending.Version), http.StatusConflict)
	a.expect(a.tryDecide(a.teacher, approved.ID, "rejected", approved.Version), http.StatusConflict)
	a.expect(a.tryDecide(a.teacher, approved.ID, "approved", 1), http.StatusOK)
	if got := a.read(a.supervisor, pending.ID); got.Status != "pending" || got.Reason == nil {
		t.Fatalf("archived request = %+v, want it readable", got)
	}
}

func TestExcuse_InvalidInput(t *testing.T) {
	a := newExcuseAPI(t)
	request := a.submit(sessionTarget(a.endedSession()))
	submissions, decisions, target := "/circles/"+a.circle+"/excuse-requests", "/excuse-requests/"+request.ID+"/decisions", `"target":{"session_id":"`+a.circle+`"}`
	for _, tc := range []struct {
		name, caller, method, path, body string
		want                             int
	}{
		{"malformed JSON", a.student, http.MethodPost, submissions, `{`, 400},
		{"unknown field", a.student, http.MethodPost, submissions, `{"reason":"r","status":"approved",` + target + `}`, 400},
		{"invalid circle", a.student, http.MethodPost, "/circles/none/excuse-requests", `{"reason":"r",` + target + `}`, 400},
		{"blank reason", a.student, http.MethodPost, submissions, `{"reason":"  ",` + target + `}`, 422},
		{"missing reason", a.student, http.MethodPost, submissions, `{` + target + `}`, 422},
		{"reason over 500 characters", a.student, http.MethodPost, submissions, `{"reason":"` + strings.Repeat("ع", 501) + `",` + target + `}`, 422},
		{"reason with a null character", a.student, http.MethodPost, submissions, `{"reason":"a\u0000b",` + target + `}`, 422},
		{"no target", a.student, http.MethodPost, submissions, `{"reason":"r"}`, 422},
		{"two targets", a.student, http.MethodPost, submissions, `{"reason":"r","target":{"session_id":"` + a.circle + `","schedule_id":"` + a.circle + `","original_local_date":"2035-01-01"}}`, 422},
		{"schedule without a date", a.student, http.MethodPost, submissions, `{"reason":"r","target":{"schedule_id":"` + a.circle + `"}}`, 422},
		{"invalid session", a.student, http.MethodPost, submissions, `{"reason":"r","target":{"session_id":"none"}}`, 422},
		{"invalid date", a.student, http.MethodPost, submissions, `{"reason":"r","target":{"schedule_id":"` + a.circle + `","original_local_date":"2035-02-30"}}`, 422},
		{"edit without a version", a.student, http.MethodPatch, "/excuse-requests/" + request.ID, `{"reason":"r"}`, 422},
		{"edit with a blank reason", a.student, http.MethodPatch, "/excuse-requests/" + request.ID, `{"reason":"","expected_version":1}`, 422},
		{"unknown decision", a.teacher, http.MethodPost, decisions, `{"decision":"pending","expected_version":1}`, 422},
		{"decision without a version", a.teacher, http.MethodPost, decisions, `{"decision":"approved"}`, 422},
		{"decision with a reason", a.teacher, http.MethodPost, decisions, `{"decision":"approved","expected_version":1,"reason":"r"}`, 400},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a.t = t
			a.expect(a.send(tc.caller, tc.method, tc.path, tc.body), tc.want)
		})
	}
	a.decode(a.trySubmit(a.classmate, sessionTarget(a.endedSession()), strings.Repeat("ع", 500)), http.StatusCreated)
}

func (a *excuseAPI) list(caller, query string) attendance.ExcuseRequestPage {
	a.t.Helper()
	return readProgress[attendance.ExcuseRequestPage](a.t, a.progressAPI, caller, "/circles/"+a.circle+"/excuse-requests"+query)
}

func excuseIDs(page attendance.ExcuseRequestPage) string {
	ids := make([]string, 0, len(page.Data))
	for _, request := range page.Data {
		ids = append(ids, request.ID)
	}
	return strings.Join(ids, " ")
}

func TestExcuse_ListFiltersAndPages(t *testing.T) {
	a := newExcuseAPI(t)
	schedule, ended := a.mondays(), a.endedSession()
	byDate := a.submit(dateTarget(schedule, excuseMonday))
	bySession := a.decide(a.submit(sessionTarget(ended)), "approved")
	classmates := a.decode(a.trySubmit(a.classmate, dateTarget(schedule, excuseMonday), "Other"), http.StatusCreated)
	started := a.startOccurrence(schedule, excuseMonday)
	all := classmates.ID + " " + bySession.ID + " " + byDate.ID

	for _, tc := range []struct{ name, caller, query, want string }{
		{"staff see everyone", a.supervisor, "", all},
		{"a student sees their own", a.student, "", bySession.ID + " " + byDate.ID},
		{"status", a.teacher, "?status=approved", bySession.ID},
		{"session", a.teacher, "?session_id=" + ended, bySession.ID},
		{"session of a recurring occurrence", a.teacher, "?session_id=" + started, classmates.ID + " " + byDate.ID},
		{"schedule and date", a.teacher, "?schedule_id=" + schedule + "&original_local_date=2035-01-01", classmates.ID + " " + byDate.ID},
		{"another date", a.teacher, "?schedule_id=" + schedule + "&original_local_date=2035-01-08", ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a.t = t
			if got := excuseIDs(a.list(tc.caller, tc.query)); got != tc.want {
				t.Fatalf("requests = %q, want %q", got, tc.want)
			}
		})
	}
	a.t = t
	for _, query := range []string{"?status=closed", "?session_id=x", "?schedule_id=" + schedule, "?original_local_date=2035-01-01", "?schedule_id=" + schedule + "&original_local_date=x", "?limit=0", "?limit=101", "?cursor=x"} {
		a.expect(a.get(a.teacher, "/circles/"+a.circle+"/excuse-requests"+query), http.StatusBadRequest)
	}

	// Equal submission times must neither repeat nor skip a request.
	a.Exec(`UPDATE attendance_excuse_requests SET submitted_at = '2035-01-01T00:00:00.123456Z'`)
	seen, query := map[string]int{}, "?limit=1"
	for pages := 0; ; pages++ {
		page := a.list(a.teacher, query)
		for _, request := range page.Data {
			seen[request.ID]++
		}
		if page.NextCursor == nil {
			break
		}
		if pages > 3 {
			t.Fatal("paging does not end")
		}
		query = "?limit=1&cursor=" + url.QueryEscape(*page.NextCursor)
	}
	if len(seen) != 3 || seen[byDate.ID] != 1 || seen[bySession.ID] != 1 || seen[classmates.ID] != 1 {
		t.Fatalf("paged requests = %v, want each once", seen)
	}
}
