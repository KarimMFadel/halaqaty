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
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/google/uuid"
)

const closureCircleID = "11111111-1111-4111-8111-111111111111"

var closureEraseAfter = time.Date(2027, 1, 19, 9, 30, 0, 0, time.FixedZone("Cairo", 2*60*60))

type closureStore struct {
	auth.AccountDeletionStore
	closures []auth.AccountClosure
	status   auth.AccountClosureStatus
	err      error
}

func (s *closureStore) CloseAccount(_ context.Context, userID string, closure auth.AccountClosure) (*time.Time, error) {
	if userID != testLocalUserID {
		return nil, errors.New("closed the wrong account")
	}
	if s.err != nil {
		return nil, s.err
	}
	s.closures = append(s.closures, closure)
	if closure.Kind == auth.ClosureDeactivation {
		return nil, nil
	}
	return &closureEraseAfter, nil
}

func (s *closureStore) AccountClosureStatus(context.Context, string) (auth.AccountClosureStatus, error) {
	return s.status, s.err
}

type noIdentityRemoval struct{ t *testing.T }

func (n noIdentityRemoval) DeleteUser(context.Context, string) error {
	n.t.Error("closing an account removed the sign-in identity")
	return nil
}

// signInAge issues a fresh token for a sign-in that happened this long ago.
type signInAge time.Duration

func (a signInAge) Verify(context.Context, string) (*auth.DecodedToken, error) {
	now := time.Now()
	return &auth.DecodedToken{UID: testDecodedToken.UID, Email: testDecodedToken.Email, AuthTime: now.Add(-time.Duration(a)), IssuedAt: now, ExpiresAt: now.Add(time.Hour)}, nil
}

func (a signInAge) VerifyAndCheckRevoked(ctx context.Context, token string) (*auth.DecodedToken, error) {
	return a.Verify(ctx, token)
}

func sendClosure(t *testing.T, store *closureStore, signedInAgo time.Duration, method, path, body string, headers bool) *httptest.ResponseRecorder {
	t.Helper()
	handler := auth.NewHandler(nil)
	handler.SetAccountDeletionService(auth.NewAccountDeletionService(store, noIdentityRemoval{t}))
	sessions := &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID, expiresAt: time.Now().Add(time.Hour)}
	router := api.NewRouter(api.MiddlewareSet{
		Auth:        middleware.NewAuthMiddleware(signInAge(signedInAgo), auth.NewSessionService(time.Hour), sessions),
		AuthHandler: handler,
	})
	req := httptest.NewRequest(method, "/api/v1"+path, strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	if headers {
		req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
		req.Header.Set(httpconst.HeaderSessionID, testSessionID)
	}
	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, req)
	return rec
}

func expectClosureError(t *testing.T, rec *httptest.ResponseRecorder, status int, code string) {
	t.Helper()
	var envelope phttp.ErrorEnvelope
	if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil {
		t.Fatalf("decode error: %v in %s", err, rec.Body.String())
	}
	if rec.Code != status || envelope.Error.Code != code {
		t.Fatalf("got %d %s, want %d %s", rec.Code, envelope.Error.Code, status, code)
	}
}

func TestAccountClosureContract_ClosingRequests(t *testing.T) {
	const valid = `{"confirm":true,"archive_circle_ids":[]}`
	for _, endpoint := range []struct{ method, path string }{
		{http.MethodDelete, "/auth/me"},
		{http.MethodPost, "/auth/me/deactivation"},
	} {
		for _, tc := range []struct {
			name        string
			body        string
			signedInAgo time.Duration
			anonymous   bool
			storeErr    error
			status      int
			code        string
		}{
			{name: "no credentials", body: valid, anonymous: true, status: 401, code: httpconst.ErrorCodeUnauthorized},
			{name: "old sign-in with a fresh token", body: valid, signedInAgo: 6 * time.Minute, status: 401, code: httpconst.ErrorCodeUnauthorized},
			{name: "sign-in from the future", body: valid, signedInAgo: -time.Minute, status: 401, code: httpconst.ErrorCodeUnauthorized},
			{name: "not confirmed", body: `{"confirm":false,"archive_circle_ids":[]}`, status: 400, code: httpconst.ErrorCodeValidationFailed},
			{name: "no circle list", body: `{"confirm":true}`, status: 400, code: httpconst.ErrorCodeValidationFailed},
			{name: "null circle list", body: `{"confirm":true,"archive_circle_ids":null}`, status: 400, code: httpconst.ErrorCodeValidationFailed},
			{name: "repeated circle", body: `{"confirm":true,"archive_circle_ids":["` + closureCircleID + `","` + closureCircleID + `"]}`, status: 400, code: httpconst.ErrorCodeValidationFailed},
			{name: "already closed", body: valid, storeErr: auth.ErrAccountDeleted, status: 401, code: httpconst.ErrorCodeUnauthorized},
			{name: "in a live session", body: valid, storeErr: auth.ErrAccountActiveSession, status: 409, code: "ERR_ACCOUNT_IN_SESSION"},
			{name: "session in an owned circle", body: valid, storeErr: auth.ErrOwnedCircleActiveSession, status: 409, code: "ERR_CIRCLE_SESSION_ACTIVE"},
			{name: "circles unsettled", body: valid, storeErr: auth.ErrCirclesUnsettled, status: 409, code: "ERR_CIRCLES_UNSETTLED"},
			{name: "owner or staff", body: valid, storeErr: auth.ErrAccountIneligible, status: 409, code: httpconst.ErrorCodeConflict},
			{name: "database failure", body: valid, storeErr: errors.New("connection to db-host refused"), status: 503, code: httpconst.ErrorCodeServiceUnavailable},
		} {
			t.Run(endpoint.method+endpoint.path+" "+tc.name, func(t *testing.T) {
				store := &closureStore{err: tc.storeErr}
				rec := sendClosure(t, store, tc.signedInAgo, endpoint.method, endpoint.path, tc.body, !tc.anonymous)
				expectClosureError(t, rec, tc.status, tc.code)
				if len(store.closures) != 0 {
					t.Fatalf("a refused request closed the account: %+v", store.closures)
				}
				if strings.Contains(rec.Body.String(), "db-host") {
					t.Fatalf("the answer shows an internal error: %s", rec.Body.String())
				}
			})
		}
		for _, body := range []string{
			`{"confirm":true,"archive_circle_ids":["not-a-uuid"]}`,
			`{"confirm":true,"archive_circle_ids":[],"supervisor_handoffs":[]}`,
			`{"confirm":true,"archive_circle_ids":[],"user_id":"` + closureCircleID + `"}`,
		} {
			t.Run(endpoint.method+endpoint.path+" "+body, func(t *testing.T) {
				store := &closureStore{}
				rec := sendClosure(t, store, 0, endpoint.method, endpoint.path, body, true)
				if rec.Code != http.StatusBadRequest || len(store.closures) != 0 {
					t.Fatalf("status=%d closures=%+v, want 400 and none", rec.Code, store.closures)
				}
			})
		}
	}
}

func TestAccountClosureContract_Deletion(t *testing.T) {
	store := &closureStore{}
	rec := sendClosure(t, store, 4*time.Minute, http.MethodDelete, "/auth/me", `{"confirm":true,"archive_circle_ids":["`+closureCircleID+`"],"keep_name":false}`, true)
	if rec.Code != http.StatusAccepted {
		t.Fatalf("status=%d body=%s", rec.Code, rec.Body.String())
	}
	if got, want := strings.TrimSpace(rec.Body.String()), `{"status":"pending_deletion","erase_after":"2027-01-19T07:30:00Z"}`; got != want {
		t.Errorf("body = %s, want %s", got, want)
	}
	keep := false
	want := auth.AccountClosure{Kind: auth.ClosureDeletion, ArchiveCircleIDs: []uuid.UUID{uuid.MustParse(closureCircleID)}, KeepName: &keep}
	if len(store.closures) != 1 || !reflect.DeepEqual(store.closures[0], want) {
		t.Errorf("closures = %+v, want %+v", store.closures, want)
	}

	unanswered := sendClosure(t, &closureStore{err: auth.ErrNameAnswerRequired}, 0, http.MethodDelete, "/auth/me", `{"confirm":true,"archive_circle_ids":[]}`, true)
	expectClosureError(t, unanswered, http.StatusBadRequest, httpconst.ErrorCodeValidationFailed)
	if !strings.Contains(unanswered.Body.String(), "keep_name") {
		t.Errorf("the answer does not name the missing field: %s", unanswered.Body.String())
	}
}

func TestAccountClosureContract_Deactivation(t *testing.T) {
	store := &closureStore{}
	rec := sendClosure(t, store, 0, http.MethodPost, "/auth/me/deactivation", `{"confirm":true,"archive_circle_ids":[]}`, true)
	if rec.Code != http.StatusNoContent || rec.Body.Len() != 0 {
		t.Fatalf("status=%d body=%s, want an empty 204", rec.Code, rec.Body.String())
	}
	if len(store.closures) != 1 || store.closures[0].Kind != auth.ClosureDeactivation || store.closures[0].KeepName != nil {
		t.Fatalf("closures = %+v, want one deactivation", store.closures)
	}
	withName := sendClosure(t, &closureStore{}, 0, http.MethodPost, "/auth/me/deactivation", `{"confirm":true,"archive_circle_ids":[],"keep_name":true}`, true)
	if withName.Code != http.StatusBadRequest {
		t.Fatalf("deactivation with keep_name = %d, want 400", withName.Code)
	}
}

func TestAccountClosureContract_Status(t *testing.T) {
	store := &closureStore{status: auth.AccountClosureStatus{AskKeepName: true, OwnedCircles: []auth.OwnedCircle{{ID: uuid.MustParse(closureCircleID), Name: "Home", HasActiveSession: true}}}}
	// Reading the status needs no fresh sign-in.
	rec := sendClosure(t, store, time.Hour, http.MethodGet, "/auth/me/closure", "", true)
	want := `{"available":false,"in_live_session":false,"ask_keep_name":true,"owned_circles":[{"circle_id":"` + closureCircleID + `","name":"Home","has_active_session":true}]}`
	if rec.Code != http.StatusOK || strings.TrimSpace(rec.Body.String()) != want {
		t.Fatalf("status=%d body=%s, want %s", rec.Code, rec.Body.String(), want)
	}

	transfer := pendingTransfer(testLocalUserID, contractSupervisorID)
	store.status.Available = true
	store.status.OwnedCircles[0].HasActiveSession = false
	store.status.OwnedCircles[0].Transfer = &transfer
	rec = sendClosure(t, store, time.Hour, http.MethodGet, "/auth/me/closure", "", true)
	want = `{"available":true,"in_live_session":false,"ask_keep_name":true,"owned_circles":[{"circle_id":"` + closureCircleID + `","name":"Home","has_active_session":false,"transfer":` + transferJSON(testLocalUserID, contractSupervisorID, "pending") + `}]}`
	if rec.Code != http.StatusOK || strings.TrimSpace(rec.Body.String()) != want {
		t.Fatalf("status=%d body=%s, want %s", rec.Code, rec.Body.String(), want)
	}
	expectClosureError(t, sendClosure(t, store, 0, http.MethodGet, "/auth/me/closure", "", false), http.StatusUnauthorized, httpconst.ErrorCodeUnauthorized)
}
