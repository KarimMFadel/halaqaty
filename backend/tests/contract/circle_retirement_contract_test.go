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
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
)

func buildCircleRetirementRoute(store *circleStoreStub) http.Handler {
	handler := rbac.NewHandler(rbac.NewService(store, nil))
	repo := &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID}
	authMW := middleware.NewAuthMiddleware(&alwaysOKVerifier{}, auth.NewSessionService(30*24*time.Hour), repo)
	mux := http.NewServeMux()
	mux.Handle("DELETE /circles/{circleId}", authMW.Require(http.HandlerFunc(handler.ArchiveCircle)))
	mux.Handle("GET /circles/{circleId}", authMW.Require(http.HandlerFunc(handler.GetCircle)))
	return mux
}

func TestCircleRetirementContract_ArchiveOnlyDelete(t *testing.T) {
	store := newCircleStoreStub()
	store.circles[contractCircleID] = rbac.Circle{
		ID:        contractCircleID,
		Name:      "Retired Circle",
		CreatedAt: time.Now().UTC(),
	}
	store.members[contractCircleID] = map[string]string{testLocalUserID: rbac.RoleTeacher}
	route := buildCircleRetirementRoute(store)

	for _, name := range []string{"teacher archives the circle", "archive is idempotent"} {
		t.Run(name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodDelete, "/circles/"+contractCircleID, nil)
			req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
			req.Header.Set(httpconst.HeaderSessionID, testSessionID)
			rec := httptest.NewRecorder()

			route.ServeHTTP(rec, req)

			if rec.Code != http.StatusNoContent {
				t.Fatalf("status: got %d, want %d body=%s", rec.Code, http.StatusNoContent, rec.Body.String())
			}
			if rec.Body.Len() != 0 {
				t.Fatalf("archive response body: got %q, want empty", rec.Body.String())
			}
			circle, exists := store.circles[contractCircleID]
			if !exists || !circle.IsArchived {
				t.Fatal("DELETE must retain the circle and mark it archived")
			}
			if role := store.members[contractCircleID][testLocalUserID]; role != rbac.RoleTeacher {
				t.Fatalf("archive must retain membership history: got role %q", role)
			}
		})
	}

	readReq := httptest.NewRequest(http.MethodGet, "/circles/"+contractCircleID, nil)
	readReq.Header.Set(httpconst.HeaderAuthorization, bearerValid)
	readReq.Header.Set(httpconst.HeaderSessionID, testSessionID)
	readRec := httptest.NewRecorder()
	route.ServeHTTP(readRec, readReq)
	if readRec.Code != http.StatusOK {
		t.Fatalf("archived read status: got %d, want %d body=%s", readRec.Code, http.StatusOK, readRec.Body.String())
	}
}

func TestCircleRetirementContract_ActiveSessionRefusesArchive(t *testing.T) {
	for _, tc := range []struct {
		name, circleID, role, wantCode, wantMessage string
		archived                                    bool
		wantStatus                                  int
	}{
		{name: "teacher", circleID: contractCircleID, role: rbac.RoleTeacher, wantStatus: http.StatusConflict,
			wantCode: httpconst.ErrorCodeCircleSessionActive, wantMessage: httpconst.ErrorMessageCircleSessionActive},
		{name: "already archived stays idempotent", circleID: contractCircleID, role: rbac.RoleTeacher, archived: true,
			wantStatus: http.StatusNoContent},
		{name: "supervisor learns nothing about the session", circleID: contractCircleID, role: rbac.RoleSupervisor,
			wantStatus: http.StatusForbidden, wantCode: httpconst.ErrorCodeForbidden, wantMessage: httpconst.ErrorMessageForbidden},
		{name: "missing circle", circleID: "00000000-0000-0000-0000-00000000dead", role: rbac.RoleTeacher,
			wantStatus: http.StatusNotFound, wantCode: httpconst.ErrorCodeNotFound, wantMessage: httpconst.ErrorMessageCircleNotFound},
	} {
		t.Run(tc.name, func(t *testing.T) {
			store := newCircleStoreStub()
			store.activeSession = true
			store.circles[contractCircleID] = rbac.Circle{ID: contractCircleID, Name: "Live Circle", IsArchived: tc.archived, CreatedAt: time.Now().UTC()}
			store.members[contractCircleID] = map[string]string{testLocalUserID: tc.role}

			req := httptest.NewRequest(http.MethodDelete, "/circles/"+tc.circleID, nil)
			req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
			req.Header.Set(httpconst.HeaderSessionID, testSessionID)
			rec := httptest.NewRecorder()
			buildCircleRetirementRoute(store).ServeHTTP(rec, req)

			if rec.Code != tc.wantStatus {
				t.Fatalf("status: got %d, want %d body=%s", rec.Code, tc.wantStatus, rec.Body.String())
			}
			if got := store.circles[contractCircleID].IsArchived; got != tc.archived {
				t.Fatalf("is_archived after request: got %t, want %t", got, tc.archived)
			}
			if tc.wantCode == "" {
				return
			}
			var env phttp.ErrorEnvelope
			if err := json.NewDecoder(rec.Body).Decode(&env); err != nil {
				t.Fatalf("decode error envelope: %v", err)
			}
			if env.Error.Code != tc.wantCode || env.Error.Message != tc.wantMessage {
				t.Fatalf("error: got %q %q, want %q %q", env.Error.Code, env.Error.Message, tc.wantCode, tc.wantMessage)
			}
		})
	}
}

func TestCircleRetirementContract_NonTeacherCannotArchive(t *testing.T) {
	store := newCircleStoreStub()
	store.circles[contractCircleID] = rbac.Circle{ID: contractCircleID, Name: "Active Circle", CreatedAt: time.Now().UTC()}
	store.members[contractCircleID] = map[string]string{testLocalUserID: rbac.RoleSupervisor}

	req := httptest.NewRequest(http.MethodDelete, "/circles/"+contractCircleID, nil)
	req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
	req.Header.Set(httpconst.HeaderSessionID, testSessionID)
	rec := httptest.NewRecorder()
	buildCircleRetirementRoute(store).ServeHTTP(rec, req)

	if rec.Code != http.StatusForbidden {
		t.Fatalf("status: got %d, want %d body=%s", rec.Code, http.StatusForbidden, rec.Body.String())
	}
	var env phttp.ErrorEnvelope
	if err := json.NewDecoder(rec.Body).Decode(&env); err != nil {
		t.Fatalf("decode error envelope: %v", err)
	}
	if env.Error.Code != httpconst.ErrorCodeForbidden {
		t.Fatalf("error code: got %q, want %q", env.Error.Code, httpconst.ErrorCodeForbidden)
	}
	if store.circles[contractCircleID].IsArchived {
		t.Fatal("non-teacher archive attempt must not retire the circle")
	}
}
