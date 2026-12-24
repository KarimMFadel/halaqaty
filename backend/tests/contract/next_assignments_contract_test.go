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

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

const (
	myAssignmentsPath     = "/students/me/assignments"
	circleAssignmentsPath = progressCircle + "/assignments"
	assignmentPath        = circleAssignmentsPath + "/" + progressStudentID
)

type assignmentStoreStub struct {
	err     error
	caller  string
	circle  string
	command progress.AssignmentCommand
}

func assignmentStubParts() []progress.AssignmentPart {
	end := 68
	return []progress.AssignmentPart{{
		Part: queue.RoundTypeRevision, Range: progress.AssignedRange{SurahID: 67, FromAyah: 1, ToSurahID: &end, ToAyah: 10},
		Rest: &progress.AssignedRange{SurahID: 68, FromAyah: 3, ToAyah: 10}, SetAt: time.Now(),
	}}
}

func (s *assignmentStoreStub) ListMine(_ context.Context, studentID string) (progress.MyAssignmentList, error) {
	s.caller = studentID
	return progress.MyAssignmentList{Data: []progress.MyAssignment{{CircleID: progressCircleID, Parts: assignmentStubParts()}}}, s.err
}

func (s *assignmentStoreStub) ListCircle(_ context.Context, callerID, circleID string) (progress.StudentAssignmentList, error) {
	s.caller, s.circle = callerID, circleID
	return progress.StudentAssignmentList{Data: []progress.StudentAssignment{{StudentID: progressStudentID, Parts: assignmentStubParts()}}}, s.err
}

func (s *assignmentStoreStub) Update(_ context.Context, command progress.AssignmentCommand) (progress.StudentAssignment, error) {
	s.command = command
	return progress.StudentAssignment{StudentID: command.StudentID, Parts: assignmentStubParts()}, s.err
}

func callAssignments(store *assignmentStoreStub, method, path, body string) *httptest.ResponseRecorder {
	return serveProgressRequest(progressDeps{assignments: store}, httptest.NewRequest(method, "/api/v1"+path, strings.NewReader(body)), true)
}

func TestAssignments_ResponsesCarryEveryContractField(t *testing.T) {
	part := []string{"part", "range", "rest", "set_at"}
	cases := []struct {
		method, path, body string
		fields             []string
		wrapped            bool
	}{
		{http.MethodGet, myAssignmentsPath, "", []string{"circle_id", "circle_name", "parts"}, true},
		{http.MethodGet, circleAssignmentsPath, "", []string{"parts", "student_id"}, true},
		{http.MethodPatch, assignmentPath, `{"revision":null}`, []string{"parts", "student_id"}, false},
	}
	for _, tc := range cases {
		t.Run(tc.method+tc.path, func(t *testing.T) {
			rec := callAssignments(&assignmentStoreStub{}, tc.method, tc.path, tc.body)
			var body map[string]any
			if err := json.Unmarshal(rec.Body.Bytes(), &body); rec.Code != http.StatusOK || err != nil {
				t.Fatalf("status %d, decode error %v, body %s", rec.Code, err, rec.Body.String())
			}
			if tc.wrapped {
				body = body["data"].([]any)[0].(map[string]any)
			}
			if got := wireKeys(t, body); !reflect.DeepEqual(got, tc.fields) {
				t.Fatalf("fields = %v, want %v", got, tc.fields)
			}
			first := body["parts"].([]any)[0].(map[string]any)
			if got := wireKeys(t, first); !reflect.DeepEqual(got, part) {
				t.Fatalf("part fields = %v, want %v", got, part)
			}
			// The end Surah is left out, never null, when the range stays in one.
			for field, want := range map[string][]string{"range": {"from_ayah", "surah_id", "to_ayah", "to_surah_id"}, "rest": {"from_ayah", "surah_id", "to_ayah"}} {
				if got := wireKeys(t, first[field]); !reflect.DeepEqual(got, want) {
					t.Fatalf("%s fields = %v, want %v", field, got, want)
				}
			}
		})
	}
}

func TestAssignments_ForwardTheCallerAndOnlyTheSentParts(t *testing.T) {
	store := &assignmentStoreStub{}
	callAssignments(store, http.MethodGet, myAssignmentsPath, "")
	if store.caller != testLocalUserID {
		t.Fatalf("my assignments asked as %q", store.caller)
	}
	store = &assignmentStoreStub{}
	callAssignments(store, http.MethodGet, circleAssignmentsPath, "")
	if store.caller != testLocalUserID || store.circle != progressCircleID {
		t.Fatalf("circle assignments asked as %q for %q", store.caller, store.circle)
	}
	callAssignments(store, http.MethodPatch, assignmentPath, `{"new_memorization":{"surah_id":67,"from_ayah":1,"to_ayah":15},"old_revision":null}`)
	want := progress.AssignmentCommand{
		StaffID: testLocalUserID, CircleID: progressCircleID, StudentID: progressStudentID,
		Parts: map[queue.RoundType]*progress.AssignedRange{
			queue.RoundTypeNewMemorization: {SurahID: 67, FromAyah: 1, ToAyah: 15},
			queue.RoundTypeOldRevision:     nil,
		},
	}
	if !reflect.DeepEqual(store.command, want) {
		t.Fatalf("command = %+v, want %+v", store.command, want)
	}
}

func TestAssignments_MapFailures(t *testing.T) {
	const valid = `{"revision":null}`
	cases := []struct {
		name, method, path, body string
		err                      error
		status                   int
		text                     string
	}{
		{"no part", http.MethodPatch, assignmentPath, `{}`, nil, http.StatusBadRequest, "body"},
		{"null body", http.MethodPatch, assignmentPath, `null`, nil, http.StatusBadRequest, "body"},
		{"empty body", http.MethodPatch, assignmentPath, ``, nil, http.StatusBadRequest, "body"},
		{"a test is not a part", http.MethodPatch, assignmentPath, `{"test":null}`, nil, http.StatusBadRequest, "body"},
		{"unknown field in a range", http.MethodPatch, assignmentPath, `{"revision":{"surah_id":1,"from_ayah":1,"to_ayah":7,"note":"x"}}`, nil, http.StatusBadRequest, "body"},
		{"malformed student ID", http.MethodPatch, circleAssignmentsPath + "/nope", valid, nil, http.StatusBadRequest, "user_id"},
		{"malformed circle ID", http.MethodGet, "/circles/nope/assignments", "", nil, http.StatusBadRequest, "circle_id"},
		{"range outside the Quran", http.MethodPatch, assignmentPath, valid, progress.ErrInvalidRange, http.StatusUnprocessableEntity, "range"},
		{"change not allowed", http.MethodPatch, assignmentPath, valid, progress.ErrForbidden, http.StatusForbidden, "ERR_"},
		{"read not allowed", http.MethodGet, circleAssignmentsPath, "", progress.ErrForbidden, http.StatusForbidden, "ERR_"},
		{"store failure", http.MethodGet, myAssignmentsPath, "", errors.New("database down"), http.StatusInternalServerError, "ERR_"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := callAssignments(&assignmentStoreStub{err: tc.err}, tc.method, tc.path, tc.body)
			if rec.Code != tc.status || !strings.Contains(rec.Body.String(), tc.text) || strings.Contains(rec.Body.String(), "database") {
				t.Fatalf("status %d, body %s; want %d with %q", rec.Code, rec.Body.String(), tc.status, tc.text)
			}
		})
	}
}

func TestAssignments_NeedASignedInCaller(t *testing.T) {
	for path, method := range map[string]string{myAssignmentsPath: http.MethodGet, circleAssignmentsPath: http.MethodGet, assignmentPath: http.MethodPatch} {
		if rec := serveProgressRequest(progressDeps{}, httptest.NewRequest(method, "/api/v1"+path, nil), false); rec.Code != http.StatusUnauthorized {
			t.Errorf("%s: status %d, want 401", path, rec.Code)
		}
	}
}
