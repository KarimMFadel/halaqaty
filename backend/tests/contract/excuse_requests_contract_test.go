//go:build contract

package contract

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

const (
	excuseRequestID = "00000000-0000-0000-0000-0000000000e1"
	excuseCollected = "/circles/" + progressCircleID + "/excuse-requests"
	excuseItem      = "/excuse-requests/" + excuseRequestID
	excuseDecisions = excuseItem + "/decisions"
)

// excuseStub answers the submit, get, and list calls without a database.
type excuseStub struct {
	attendance.ExcuseCommands
	err    error
	filter attendance.ExcuseFilter
}

func (s *excuseStub) request() attendance.ExcuseRequest {
	return attendance.ExcuseRequest{
		ID: excuseRequestID, Status: attendance.ExcusePending, Version: 1,
		Decisions: []attendance.ExcuseDecision{{Decision: attendance.ExcuseRejected}},
	}
}

func (s *excuseStub) Submit(context.Context, attendance.ExcuseSubmission) (attendance.ExcuseRequest, error) {
	return s.request(), s.err
}

func (s *excuseStub) Get(context.Context, string, string) (attendance.ExcuseRequest, error) {
	return s.request(), s.err
}

func (s *excuseStub) List(_ context.Context, _, _ string, filter attendance.ExcuseFilter) (attendance.ExcuseRequestPage, error) {
	s.filter = filter
	return attendance.ExcuseRequestPage{Data: []attendance.ExcuseRequest{s.request()}}, s.err
}

func serveExcuse(commands attendance.ExcuseCommands, method, path, body string) *httptest.ResponseRecorder {
	router := api.NewRouter(api.MiddlewareSet{
		Auth:          middleware.NewAuthMiddleware(&alwaysOKVerifier{}, auth.NewSessionService(30*24*time.Hour), &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID}),
		ExcuseHandler: attendance.NewExcuseHandler(commands),
	})
	req := httptest.NewRequest(method, "/api/v1"+path, strings.NewReader(body))
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
	req.Header.Set(httpconst.HeaderSessionID, testSessionID)
	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, req)
	return rec
}

func TestExcuseRequests_ResponsesCarryEveryContractField(t *testing.T) {
	fields := []string{"attendance_status", "circle_id", "circle_name", "decisions", "id", "is_applicable", "reason", "session_title", "starts_at", "status", "student_id", "student_name", "submitted_at", "target", "version"}
	decision := []string{"decided_at", "decided_by_name", "decision"}

	for _, tc := range []struct {
		method, path, body string
		status             int
	}{
		{http.MethodPost, excuseCollected, `{"target":{"session_id":"` + testSessionID + `"},"reason":"Ill"}`, http.StatusCreated},
		{http.MethodGet, excuseItem, "", http.StatusOK},
		{http.MethodGet, excuseCollected, "", http.StatusOK},
	} {
		t.Run(tc.method+" "+tc.path, func(t *testing.T) {
			rec := serveExcuse(&excuseStub{}, tc.method, tc.path, tc.body)
			var body map[string]any
			if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || rec.Code != tc.status {
				t.Fatalf("status %d, want %d: %v, body %s", rec.Code, tc.status, err, rec.Body.String())
			}
			request := any(body)
			if page, ok := body["data"]; ok {
				if got := wireKeys(t, body); !reflect.DeepEqual(got, []string{"data", "next_cursor"}) {
					t.Fatalf("page fields = %v", got)
				}
				request = page.([]any)[0]
			}
			if got := wireKeys(t, request); !reflect.DeepEqual(got, fields) {
				t.Fatalf("request fields = %v, want %v", got, fields)
			}
			if got := wireKeys(t, request.(map[string]any)["decisions"]); !reflect.DeepEqual(got, decision) {
				t.Fatalf("decision fields = %v, want %v", got, decision)
			}
		})
	}
}

func TestExcuseRequests_RejectInvalidInput(t *testing.T) {
	service := attendance.NewExcuseService(nil)
	submission := func(target, reason string) string {
		return `{"target":` + target + `,"reason":"` + reason + `"}`
	}
	session := `{"session_id":"` + testSessionID + `"}`
	long := strings.Repeat("ع", 501)
	for _, tc := range []struct {
		name, method, path, body string
		status                   int
		field                    string
	}{
		{"malformed body", http.MethodPost, excuseCollected, `{`, http.StatusBadRequest, ""},
		{"unknown field", http.MethodPost, excuseCollected, `{"student_id":"x"}`, http.StatusBadRequest, ""},
		{"malformed circle", http.MethodPost, "/circles/x/excuse-requests", submission(session, "Ill"), http.StatusBadRequest, "circle_id"},
		{"blank reason", http.MethodPost, excuseCollected, submission(session, "  "), http.StatusUnprocessableEntity, "reason"},
		{"invisible reason", http.MethodPost, excuseCollected, submission(session, `\u200b\u200f\u2060`), http.StatusUnprocessableEntity, "reason"},
		{"long reason", http.MethodPost, excuseCollected, submission(session, long), http.StatusUnprocessableEntity, "reason"},
		{"reason with a null character", http.MethodPost, excuseCollected, submission(session, `a\u0000b`), http.StatusUnprocessableEntity, "reason"},
		{"no target", http.MethodPost, excuseCollected, submission(`{}`, "Ill"), http.StatusUnprocessableEntity, "target"},
		{"two targets", http.MethodPost, excuseCollected, submission(`{"session_id":"`+testSessionID+`","schedule_id":"`+testSessionID+`","original_local_date":"2035-01-01"}`, "Ill"), http.StatusUnprocessableEntity, "target"},
		{"schedule without a date", http.MethodPost, excuseCollected, submission(`{"schedule_id":"`+testSessionID+`"}`, "Ill"), http.StatusUnprocessableEntity, "target"},
		{"impossible date", http.MethodPost, excuseCollected, submission(`{"schedule_id":"`+testSessionID+`","original_local_date":"2035-02-30"}`, "Ill"), http.StatusUnprocessableEntity, "target"},
		{"edit without a version", http.MethodPatch, excuseItem, `{"reason":"Ill"}`, http.StatusUnprocessableEntity, "expected_version"},
		{"edit with a blank reason", http.MethodPatch, excuseItem, `{"reason":"","expected_version":1}`, http.StatusUnprocessableEntity, "reason"},
		{"decision back to pending", http.MethodPost, excuseDecisions, `{"decision":"pending","expected_version":1}`, http.StatusUnprocessableEntity, "decision"},
		{"decision without a version", http.MethodPost, excuseDecisions, `{"decision":"approved"}`, http.StatusUnprocessableEntity, "expected_version"},
		{"unknown status filter", http.MethodGet, excuseCollected + "?status=open", "", http.StatusBadRequest, "status"},
		{"limit above the maximum", http.MethodGet, excuseCollected + "?limit=101", "", http.StatusBadRequest, "limit"},
		{"malformed cursor", http.MethodGet, excuseCollected + "?cursor=x", "", http.StatusBadRequest, "cursor"},
		{"schedule filter without a date", http.MethodGet, excuseCollected + "?schedule_id=" + testSessionID, "", http.StatusBadRequest, "schedule_id"},
		{"malformed session filter", http.MethodGet, excuseCollected + "?session_id=x", "", http.StatusBadRequest, "session_id"},
		{"malformed date filter", http.MethodGet, excuseCollected + "?original_local_date=x&schedule_id=" + testSessionID, "", http.StatusBadRequest, "original_local_date"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rec := serveExcuse(service, tc.method, tc.path, tc.body)
			var body struct {
				Error struct {
					Fields map[string]string `json:"fields"`
				} `json:"error"`
			}
			if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || rec.Code != tc.status {
				t.Fatalf("status %d, want %d: %v, body %s", rec.Code, tc.status, err, rec.Body.String())
			}
			if tc.field != "" && body.Error.Fields[tc.field] == "" {
				t.Fatalf("fields = %v, want one for %s", body.Error.Fields, tc.field)
			}
		})
	}
}

func TestExcuseRequests_ErrorsAreSafe(t *testing.T) {
	for _, tc := range []struct {
		err    error
		status int
	}{
		{attendance.ErrExcuseForbidden, http.StatusForbidden},
		{attendance.ErrExcuseNotFound, http.StatusNotFound},
		{attendance.ErrExcuseExists, http.StatusConflict},
		{attendance.ErrExcuseConflict, http.StatusConflict},
		{errors.New("SECRET-CANARY"), http.StatusInternalServerError},
	} {
		t.Run(tc.err.Error(), func(t *testing.T) {
			rec := serveExcuse(&excuseStub{err: tc.err}, http.MethodGet, excuseItem, "")
			if rec.Code != tc.status || strings.Contains(rec.Body.String(), "CANARY") {
				t.Fatalf("status %d, want %d, body %s", rec.Code, tc.status, rec.Body.String())
			}
		})
	}
	if rec := serveExcuse(&excuseStub{}, http.MethodGet, "/excuse-requests/x", ""); rec.Code != http.StatusNotFound {
		t.Fatalf("malformed request ID = %d, want 404 like an unknown one", rec.Code)
	}
}

func TestExcuseRequests_ListPassesItsFilters(t *testing.T) {
	stub := &excuseStub{}
	rec := serveExcuse(stub, http.MethodGet, excuseCollected+"?status=approved&limit=5&schedule_id="+testSessionID+"&original_local_date=2035-01-01", "")
	status := attendance.ExcuseApproved
	want := attendance.ExcuseFilter{Status: &status, Limit: 5, Target: &attendance.ExcuseKey{ScheduleID: testSessionID, Date: time.Date(2035, 1, 1, 0, 0, 0, 0, time.UTC)}}
	if rec.Code != http.StatusOK || !reflect.DeepEqual(stub.filter, want) {
		t.Fatalf("status %d, filter %+v, want %+v", rec.Code, stub.filter, want)
	}
}
