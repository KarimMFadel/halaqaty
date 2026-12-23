//go:build contract

package contract

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
)

const contractTransferID = "99999999-9999-4999-8999-999999999999"

const transferPath = "/circles/" + contractCircleID + "/ownership-transfer"

var transferSentAt = time.Date(2026, 12, 21, 9, 30, 0, 0, time.UTC)

// transferStore keeps one transfer request beside the circle stub.
type transferStore struct {
	*circleStoreStub
	transfer *rbac.OwnershipTransfer
	failure  error
}

func (s *transferStore) WithinTransaction(_ context.Context, fn func(rbac.Store) error) error {
	if s.failure != nil {
		return s.failure
	}
	return fn(s)
}

func (s *transferStore) LockInviter(context.Context, string) error { return nil }

func (s *transferStore) SetPrimaryTeacher(_ context.Context, circleID, userID string) error {
	circle := s.circles[circleID]
	circle.TeacherID = userID
	s.circles[circleID] = circle
	return nil
}

func (s *transferStore) PendingOwnershipTransfer(context.Context, string) (rbac.OwnershipTransfer, error) {
	if s.transfer == nil {
		return rbac.OwnershipTransfer{}, rbac.ErrTransferNotFound
	}
	return *s.transfer, nil
}

func (s *transferStore) FindOwnershipTransfer(_ context.Context, id string) (rbac.OwnershipTransfer, error) {
	if s.transfer == nil || s.transfer.ID != id {
		return rbac.OwnershipTransfer{}, rbac.ErrTransferNotFound
	}
	return *s.transfer, nil
}

func (s *transferStore) LockOwnershipTransfer(ctx context.Context, id string) (rbac.OwnershipTransfer, error) {
	return s.FindOwnershipTransfer(ctx, id)
}

func (s *transferStore) InsertOwnershipTransfer(_ context.Context, circleID, fromID, toID string) (rbac.OwnershipTransfer, error) {
	sent := pendingTransfer(fromID, toID)
	sent.CircleID = circleID
	s.transfer = &sent
	return sent, nil
}

func (s *transferStore) ResolveOwnershipTransfer(_ context.Context, _, state string) error {
	s.transfer.State = state
	return nil
}

func (s *transferStore) ListReceivedOwnershipTransfers(_ context.Context, userID string) ([]rbac.OwnershipTransfer, error) {
	if s.failure != nil {
		return nil, s.failure
	}
	if s.transfer == nil || s.transfer.ToUserID != userID {
		return nil, nil
	}
	return []rbac.OwnershipTransfer{*s.transfer}, nil
}

func pendingTransfer(fromID, toID string) rbac.OwnershipTransfer {
	return rbac.OwnershipTransfer{
		ID: contractTransferID, CircleID: contractCircleID, CircleName: "Home",
		FromUserID: fromID, FromDisplayName: "Ali", ToUserID: toID, ToDisplayName: "Omar",
		State: "pending", CreatedAt: transferSentAt, ExpiresAt: transferSentAt.Add(7 * 24 * time.Hour),
	}
}

func transferJSON(fromID, toID, state string) string {
	return `{"id":"` + contractTransferID + `","circle_id":"` + contractCircleID + `","circle_name":"Home",` +
		`"from_user_id":"` + fromID + `","from_display_name":"Ali","to_user_id":"` + toID + `","to_display_name":"Omar",` +
		`"state":"` + state + `","created_at":"2026-12-21T09:30:00Z","expires_at":"2026-12-28T09:30:00Z"}`
}

// newTransferStore has a circle owned by the caller, or by someone else, with
// one supervisor and one student.
func newTransferStore(ownerID, callerRole string) *transferStore {
	store := &transferStore{circleStoreStub: newCircleStoreStub()}
	store.actorRole = callerRole
	seedCircle(store.circleStoreStub, map[string]string{
		contractTeacherAID: rbac.RoleTeacher, contractSupervisorID: rbac.RoleSupervisor, contractStudentID: rbac.RoleStudent,
	})
	store.members[contractCircleID][testLocalUserID] = callerRole
	circle := store.circles[contractCircleID]
	circle.TeacherID = ownerID
	store.circles[contractCircleID] = circle
	return store
}

// routedStore is a circle store the role middleware can read too.
type routedStore interface {
	rbac.Store
	middleware.CircleMembershipRepository
}

func sendTransfer(store routedStore, method, path, body string, signedIn bool) *httptest.ResponseRecorder {
	sessions := &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID, expiresAt: time.Now().Add(time.Hour)}
	router := api.NewRouter(api.MiddlewareSet{
		Auth:        middleware.NewAuthMiddleware(&alwaysOKVerifier{}, auth.NewSessionService(time.Hour), sessions),
		Role:        middleware.NewRoleMiddleware(store),
		RBACHandler: rbac.NewHandler(rbac.NewService(store, nil)),
	})
	req := httptest.NewRequest(method, "/api/v1"+path, strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	if signedIn {
		req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
		req.Header.Set(httpconst.HeaderSessionID, testSessionID)
	}
	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, req)
	return rec
}

func expectBody(t *testing.T, rec *httptest.ResponseRecorder, status int, body string) {
	t.Helper()
	if got := strings.TrimSpace(rec.Body.String()); rec.Code != status || got != body {
		t.Fatalf("got %d %s\nwant %d %s", rec.Code, got, status, body)
	}
}

func TestOwnershipTransferContract_NeedsCredentials(t *testing.T) {
	for _, route := range []struct{ method, path string }{
		{http.MethodPost, transferPath},
		{http.MethodDelete, transferPath},
		{http.MethodGet, "/users/me/ownership-transfers"},
		{http.MethodPost, "/ownership-transfers/" + contractTransferID + "/accept"},
		{http.MethodPost, "/ownership-transfers/" + contractTransferID + "/refuse"},
	} {
		t.Run(route.method+route.path, func(t *testing.T) {
			rec := sendTransfer(newTransferStore(testLocalUserID, rbac.RoleTeacher), route.method, route.path, `{}`, false)
			expectClosureError(t, rec, http.StatusUnauthorized, httpconst.ErrorCodeUnauthorized)
		})
	}
}

func TestOwnershipTransferContract_Create(t *testing.T) {
	const toSupervisor = `{"recipient_user_id":"` + contractSupervisorID + `"}`
	store := newTransferStore(testLocalUserID, rbac.RoleTeacher)
	expectBody(t, sendTransfer(store, http.MethodPost, transferPath, toSupervisor, true),
		http.StatusCreated, transferJSON(testLocalUserID, contractSupervisorID, "pending"))

	for _, tc := range []struct {
		name    string
		prepare func(*transferStore)
		body    string
		status  int
		code    string
	}{
		{"no recipient", nil, `{}`, 400, httpconst.ErrorCodeValidationFailed},
		{"recipient is not an ID", nil, `{"recipient_user_id":"omar"}`, 400, httpconst.ErrorCodeValidationFailed},
		{"unknown field", nil, `{"recipient_user_id":"` + contractSupervisorID + `","role":"teacher"}`, 400, httpconst.ErrorCodeValidationFailed},
		{"another teacher owns the circle", func(s *transferStore) {
			*s = *newTransferStore(contractTeacherAID, rbac.RoleTeacher)
		}, toSupervisor, 403, httpconst.ErrorCodeForbidden},
		{"caller is a student", func(s *transferStore) {
			*s = *newTransferStore(contractTeacherAID, rbac.RoleStudent)
		}, toSupervisor, 403, httpconst.ErrorCodeForbidden},
		{"archived circle", func(s *transferStore) {
			circle := s.circles[contractCircleID]
			circle.IsArchived = true
			s.circles[contractCircleID] = circle
		}, toSupervisor, 409, httpconst.ErrorCodeConflict},
		{"a request is waiting", func(s *transferStore) {
			waiting := pendingTransfer(testLocalUserID, contractTeacherAID)
			s.transfer = &waiting
		}, toSupervisor, 409, httpconst.ErrorCodeConflict},
		{"oneself", nil, `{"recipient_user_id":"` + testLocalUserID + `"}`, 422, httpconst.ErrorCodeValidationFailed},
		{"a student", nil, `{"recipient_user_id":"` + contractStudentID + `"}`, 422, httpconst.ErrorCodeValidationFailed},
		{"not a member", nil, `{"recipient_user_id":"` + contractTeacherBID + `"}`, 422, httpconst.ErrorCodeValidationFailed},
		{"database failure", func(s *transferStore) { s.failure = errors.New("connection to db-host refused") }, toSupervisor, 500, httpconst.ErrorCodeInternalServerError},
	} {
		t.Run(tc.name, func(t *testing.T) {
			store := newTransferStore(testLocalUserID, rbac.RoleTeacher)
			if tc.prepare != nil {
				tc.prepare(store)
			}
			before := store.transfer
			rec := sendTransfer(store, http.MethodPost, transferPath, tc.body, true)
			expectClosureError(t, rec, tc.status, tc.code)
			if store.transfer != before {
				t.Fatalf("a refused request stored a transfer: %+v", store.transfer)
			}
			if strings.Contains(rec.Body.String(), "db-host") {
				t.Fatalf("the answer shows an internal error: %s", rec.Body.String())
			}
		})
	}
}

func TestOwnershipTransferContract_Cancel(t *testing.T) {
	store := newTransferStore(testLocalUserID, rbac.RoleTeacher)
	waiting := pendingTransfer(testLocalUserID, contractSupervisorID)
	store.transfer = &waiting
	expectBody(t, sendTransfer(store, http.MethodDelete, transferPath, "", true), http.StatusNoContent, "")
	if store.transfer.State != "cancelled" {
		t.Fatalf("state = %s, want cancelled", store.transfer.State)
	}

	nothing := newTransferStore(testLocalUserID, rbac.RoleTeacher)
	expectClosureError(t, sendTransfer(nothing, http.MethodDelete, transferPath, "", true), http.StatusNotFound, httpconst.ErrorCodeNotFound)

	other := newTransferStore(contractTeacherAID, rbac.RoleTeacher)
	theirs := pendingTransfer(contractTeacherAID, contractSupervisorID)
	other.transfer = &theirs
	expectClosureError(t, sendTransfer(other, http.MethodDelete, transferPath, "", true), http.StatusForbidden, httpconst.ErrorCodeForbidden)
}

func TestOwnershipTransferContract_ListIsAnArray(t *testing.T) {
	store := newTransferStore(contractTeacherAID, rbac.RoleSupervisor)
	expectBody(t, sendTransfer(store, http.MethodGet, "/users/me/ownership-transfers", "", true), http.StatusOK, `[]`)
	waiting := pendingTransfer(contractTeacherAID, testLocalUserID)
	store.transfer = &waiting
	expectBody(t, sendTransfer(store, http.MethodGet, "/users/me/ownership-transfers", "", true),
		http.StatusOK, `[`+transferJSON(contractTeacherAID, testLocalUserID, "pending")+`]`)
}

func TestOwnershipTransferContract_Answer(t *testing.T) {
	for _, tc := range []struct {
		name   string
		answer string
		to     string
		state  string
		id     string
		status int
		code   string
	}{
		{name: "accept", answer: "accept", to: testLocalUserID, state: "pending", status: 200},
		{name: "refuse", answer: "refuse", to: testLocalUserID, state: "pending", status: 204},
		{name: "accept a request for someone else", answer: "accept", to: contractSupervisorID, state: "pending", status: 404, code: httpconst.ErrorCodeNotFound},
		{name: "refuse a request for someone else", answer: "refuse", to: contractSupervisorID, state: "pending", status: 404, code: httpconst.ErrorCodeNotFound},
		{name: "accept an unknown request", answer: "accept", to: testLocalUserID, state: "pending", id: contractCircleID, status: 404, code: httpconst.ErrorCodeNotFound},
		{name: "accept with a malformed ID", answer: "accept", to: testLocalUserID, state: "pending", id: "one", status: 404, code: httpconst.ErrorCodeNotFound},
		{name: "accept twice", answer: "accept", to: testLocalUserID, state: "accepted", status: 409, code: httpconst.ErrorCodeConflict},
		{name: "accept after it expired", answer: "accept", to: testLocalUserID, state: "expired", status: 409, code: httpconst.ErrorCodeConflict},
		{name: "refuse after it became impossible", answer: "refuse", to: testLocalUserID, state: "unavailable", status: 409, code: httpconst.ErrorCodeConflict},
	} {
		t.Run(tc.name, func(t *testing.T) {
			store := newTransferStore(contractTeacherAID, rbac.RoleSupervisor)
			waiting := pendingTransfer(contractTeacherAID, tc.to)
			waiting.State = tc.state
			store.transfer = &waiting
			id := contractTransferID
			if tc.id != "" {
				id = tc.id
			}
			rec := sendTransfer(store, http.MethodPost, "/ownership-transfers/"+id+"/"+tc.answer, "", true)
			owner := store.circles[contractCircleID].TeacherID
			switch tc.status {
			case http.StatusOK:
				expectBody(t, rec, tc.status, transferJSON(contractTeacherAID, testLocalUserID, "accepted"))
				if owner != testLocalUserID || store.members[contractCircleID][testLocalUserID] != rbac.RoleTeacher {
					t.Fatalf("owner = %s, members = %v", owner, store.members[contractCircleID])
				}
				return
			case http.StatusNoContent:
				expectBody(t, rec, tc.status, "")
			default:
				expectClosureError(t, rec, tc.status, tc.code)
			}
			if owner != contractTeacherAID {
				t.Fatalf("ownership moved to %s without acceptance", owner)
			}
		})
	}
}
