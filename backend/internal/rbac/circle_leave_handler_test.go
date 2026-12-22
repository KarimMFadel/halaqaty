package rbac

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

func TestLeaveCircleHandler_MapsOutcomes(t *testing.T) {
	cases := []struct {
		name     string
		userID   string
		members  map[string]string
		wantCode int
		wantErr  string
	}{
		{"student leaves", unitStudentID, map[string]string{unitTeacherAID: RoleTeacher, unitStudentID: RoleStudent}, http.StatusNoContent, ""},
		{"last teacher", unitTeacherAID, map[string]string{unitTeacherAID: RoleTeacher, unitStudentID: RoleStudent}, http.StatusConflict, httpconst.ErrorCodeCircleLastTeacher},
		{"not a member", unitCreatorID, map[string]string{unitTeacherAID: RoleTeacher}, http.StatusForbidden, httpconst.ErrorCodeForbidden},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			store := leaveTestStore(tc.members)
			req := withUserPrincipal(newHandlerRequest(http.MethodPost, "/circles/{circleId}/leave", ""), tc.userID)
			req.SetPathValue("circleId", unitCircleID)
			rec := httptest.NewRecorder()
			NewHandler(NewService(store, nil)).LeaveCircle(rec, req)
			if rec.Code != tc.wantCode {
				t.Fatalf("status: got %d want %d — body: %s", rec.Code, tc.wantCode, rec.Body.String())
			}
			if tc.wantErr == "" {
				return
			}
			var envelope struct {
				Error struct{ Code string } `json:"error"`
			}
			if err := json.NewDecoder(rec.Body).Decode(&envelope); err != nil || envelope.Error.Code != tc.wantErr {
				t.Fatalf("error code: got %q (%v) want %q", envelope.Error.Code, err, tc.wantErr)
			}
		})
	}
}

func TestLeaveCircleHandler_RequiresPrincipal(t *testing.T) {
	req := newHandlerRequest(http.MethodPost, "/circles/{circleId}/leave", "")
	req.SetPathValue("circleId", unitCircleID)
	rec := httptest.NewRecorder()
	NewHandler(NewService(newStubStore(), nil)).LeaveCircle(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("status: got %d want 401", rec.Code)
	}
}
