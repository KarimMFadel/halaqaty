//go:build contract

package contract

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
)

const contractSecondTeacherID = "99999999-9999-9999-9999-999999999999"

func buildCircleLeaveRoute(store *circleStoreStub) http.Handler {
	handler := rbac.NewHandler(rbac.NewService(store, nil))
	sessionRepo := &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID}
	authMW := middleware.NewAuthMiddleware(&alwaysOKVerifier{}, auth.NewSessionService(30*24*time.Hour), sessionRepo)
	roleMW := middleware.NewRoleMiddleware(store)
	mux := http.NewServeMux()
	mux.Handle("POST /circles/{circleId}/leave", authMW.Require(
		roleMW.RequireAny(rbac.RoleStudent, rbac.RoleSupervisor, rbac.RoleTeacher)(http.HandlerFunc(handler.LeaveCircle))))
	return mux
}

func TestCircleLeaveContract(t *testing.T) {
	cases := []struct {
		name       string
		role       string
		members    map[string]string
		archived   bool
		owner      bool
		authorized bool
		wantStatus int
		wantCode   string
	}{
		{name: "no credentials", wantStatus: http.StatusUnauthorized, wantCode: httpconst.ErrorCodeUnauthorized},
		{name: "not a member", authorized: true, members: map[string]string{contractSecondTeacherID: rbac.RoleTeacher}, wantStatus: http.StatusForbidden, wantCode: httpconst.ErrorCodeForbidden},
		{name: "student leaves", authorized: true, role: rbac.RoleStudent, members: map[string]string{contractSecondTeacherID: rbac.RoleTeacher, testLocalUserID: rbac.RoleStudent}, wantStatus: http.StatusNoContent},
		{name: "supervisor leaves", authorized: true, role: rbac.RoleSupervisor, members: map[string]string{contractSecondTeacherID: rbac.RoleTeacher, testLocalUserID: rbac.RoleSupervisor}, wantStatus: http.StatusNoContent},
		{name: "teacher with another teacher leaves", authorized: true, role: rbac.RoleTeacher, members: map[string]string{contractSecondTeacherID: rbac.RoleTeacher, testLocalUserID: rbac.RoleTeacher}, wantStatus: http.StatusNoContent},
		{name: "owner", authorized: true, role: rbac.RoleTeacher, owner: true, members: map[string]string{contractSecondTeacherID: rbac.RoleTeacher, testLocalUserID: rbac.RoleTeacher}, wantStatus: http.StatusConflict, wantCode: httpconst.ErrorCodeCircleOwnerLeave},
		{name: "archived circle", authorized: true, role: rbac.RoleStudent, archived: true, members: map[string]string{contractSecondTeacherID: rbac.RoleTeacher, testLocalUserID: rbac.RoleStudent}, wantStatus: http.StatusConflict, wantCode: httpconst.ErrorCodeConflict},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			store := newCircleStoreStub()
			store.users[contractSecondTeacherID] = true
			store.actorRole = tc.role
			store.actorRoleErr = tc.role == ""
			owner := contractSecondTeacherID
			if tc.owner {
				owner = testLocalUserID
			}
			store.circles[contractCircleID] = rbac.Circle{ID: contractCircleID, Name: "Circle", TeacherID: owner, IsArchived: tc.archived, CreatedAt: time.Now().UTC()}
			store.members[contractCircleID] = tc.members
			req := httptest.NewRequest(http.MethodPost, "/circles/"+contractCircleID+"/leave", nil)
			if tc.authorized {
				req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
				req.Header.Set(httpconst.HeaderSessionID, testSessionID)
			}
			rec := httptest.NewRecorder()
			buildCircleLeaveRoute(store).ServeHTTP(rec, req)

			if rec.Code != tc.wantStatus {
				t.Fatalf("status: got %d want %d body=%s", rec.Code, tc.wantStatus, rec.Body.String())
			}
			if tc.wantCode != "" {
				var envelope struct {
					Error struct {
						Code string `json:"code"`
					} `json:"error"`
				}
				if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil || envelope.Error.Code != tc.wantCode {
					t.Fatalf("error code: got %q (%v) want %q", envelope.Error.Code, err, tc.wantCode)
				}
			}
			if tc.wantStatus == http.StatusNoContent {
				if _, still := store.members[contractCircleID][testLocalUserID]; still {
					t.Fatal("caller is still a member after leaving")
				}
			}
		})
	}
}
