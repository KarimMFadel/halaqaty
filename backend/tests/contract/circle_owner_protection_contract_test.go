//go:build contract

package contract

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
)

// TestCircleOwnerProtectionContract: another teacher can neither demote nor
// remove the circle's owner; ownership moves only by an accepted transfer (OQ-006).
func TestCircleOwnerProtectionContract(t *testing.T) {
	for _, tc := range []struct {
		name   string
		method string
		path   string
		body   string
	}{
		{"demote owner", http.MethodPut, "/circles/" + contractCircleID + "/members/" + contractSecondTeacherID + "/role", `{"role":"supervisor"}`},
		{"remove owner", http.MethodDelete, "/circles/" + contractCircleID + "/members/" + contractSecondTeacherID, ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			store := newCircleStoreStub()
			store.users[contractSecondTeacherID] = true
			store.actorRole = rbac.RoleTeacher
			store.circles[contractCircleID] = rbac.Circle{ID: contractCircleID, Name: "Circle", TeacherID: contractSecondTeacherID, CreatedAt: time.Now().UTC()}
			store.members[contractCircleID] = map[string]string{
				contractSecondTeacherID: rbac.RoleTeacher, testLocalUserID: rbac.RoleTeacher, contractStudentID: rbac.RoleStudent,
			}
			req := httptest.NewRequest(tc.method, tc.path, bytes.NewBufferString(tc.body))
			req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
			req.Header.Set(httpconst.HeaderSessionID, testSessionID)
			if tc.body != "" {
				req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
			}
			rec := httptest.NewRecorder()
			buildSecuredCircleMutationRoutes(store, &alwaysOKVerifier{}, nil).ServeHTTP(rec, req)

			if rec.Code != http.StatusConflict {
				t.Fatalf("status: got %d want %d body=%s", rec.Code, http.StatusConflict, rec.Body.String())
			}
			var envelope struct {
				Error struct {
					Code string `json:"code"`
				} `json:"error"`
			}
			if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil || envelope.Error.Code != httpconst.ErrorCodeCircleOwnerProtected {
				t.Fatalf("error code: got %q (%v) want %q", envelope.Error.Code, err, httpconst.ErrorCodeCircleOwnerProtected)
			}
			if store.members[contractCircleID][contractSecondTeacherID] != rbac.RoleTeacher || store.circles[contractCircleID].TeacherID != contractSecondTeacherID {
				t.Fatal("a refused change altered the owner")
			}
		})
	}
}
