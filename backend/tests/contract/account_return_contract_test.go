//go:build contract

package contract

import (
	"context"
	"encoding/json"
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
)

// returnStore answers sign-ins for one closed or open account.
type returnStore struct {
	createSessionStubStore
	err     error
	signIns []auth.SignIn
}

func (s *returnStore) StartSession(_ context.Context, in auth.SignIn) (string, bool, error) {
	s.signIns = append(s.signIns, in)
	if s.err != nil {
		return "", false, s.err
	}
	return testLocalUserID, in.CancelDeletion, nil
}

func (s *returnStore) ClosedAccountAnswer(context.Context, string, time.Time) error {
	return s.err
}

func (s *returnStore) UpsertUserByFirebaseUID(context.Context, string, string) (auth.User, bool, error) {
	if s.err != nil {
		return auth.User{}, false, auth.ErrAccountDeleted
	}
	return auth.User{ID: testLocalUserID, FirebaseUID: testFirebaseUID}, false, nil
}

// revocationFails accepts a token but cannot confirm that it was not revoked.
type revocationFails struct{ signInAge }

func (revocationFails) VerifyAndCheckRevoked(context.Context, string) (*auth.DecodedToken, error) {
	return nil, errors.New("revoked")
}

func sendReturn(t *testing.T, store *returnStore, verifier auth.TokenVerifier, path, body string) *httptest.ResponseRecorder {
	t.Helper()
	router := api.NewRouter(api.MiddlewareSet{
		Auth:        middleware.NewAuthMiddleware(verifier, auth.NewSessionService(time.Hour), &stubSessionRepo{}),
		AuthHandler: auth.NewHandler(auth.NewService(store, nil, time.Hour)),
	})
	req := httptest.NewRequest(http.MethodPost, "/api/v1"+path, strings.NewReader(body))
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, req)
	return rec
}

var pendingDeletion = &auth.PendingDeletionError{EraseAfter: closureEraseAfter}

// CQ6-CQ8 and CQ10 at the HTTP boundary. The bearer middleware cannot see a
// closed account, so these routes resolve the account themselves.
func TestAccountReturnContract_Answers(t *testing.T) {
	const register = `{"display_name":"Maryam"}`
	for _, tc := range []struct {
		name, path, body string
		storeErr         error
		status           int
		code             string
	}{
		{"sign-in, open or deactivated", "/auth/sessions", `{}`, nil, 200, ""},
		{"sign-in, waiting for erasure", "/auth/sessions", `{}`, pendingDeletion, 403, "ERR_ACCOUNT_PENDING_DELETION"},
		{"sign-in, old token, date passed, or unknown", "/auth/sessions", `{}`, auth.ErrAccountDeleted, 401, httpconst.ErrorCodeUnauthorized},
		{"sign-in, database failure", "/auth/sessions", `{}`, errors.New("db-host down"), 500, httpconst.ErrorCodeInternalServerError},
		{"restore", "/auth/reactivation", `{"confirm":true}`, nil, 200, ""},
		{"restore with a device name", "/auth/reactivation", `{"confirm":true,"device_name":"Pixel"}`, nil, 200, ""},
		{"restore, not confirmed", "/auth/reactivation", `{"confirm":false}`, nil, 400, httpconst.ErrorCodeValidationFailed},
		{"restore, unknown field", "/auth/reactivation", `{"confirm":true,"user_id":"x"}`, nil, 400, httpconst.ErrorCodeValidationFailed},
		{"restore, nothing waits for erasure", "/auth/reactivation", `{"confirm":true}`, auth.ErrNotPendingDeletion, 409, httpconst.ErrorCodeConflict},
		{"restore, old token or date passed", "/auth/reactivation", `{"confirm":true}`, auth.ErrAccountDeleted, 401, httpconst.ErrorCodeUnauthorized},
		{"restore, database failure", "/auth/reactivation", `{"confirm":true}`, errors.New("db-host down"), 503, httpconst.ErrorCodeServiceUnavailable},
		{"register, waiting for erasure", "/auth/register", register, pendingDeletion, 403, "ERR_ACCOUNT_PENDING_DELETION"},
		{"register, deactivated or old token", "/auth/register", register, auth.ErrAccountDeleted, 401, httpconst.ErrorCodeUnauthorized},
	} {
		t.Run(tc.name, func(t *testing.T) {
			store := &returnStore{err: tc.storeErr}
			rec := sendReturn(t, store, signInAge(time.Minute), tc.path, tc.body)
			if tc.code == "" {
				var session auth.BackendSessionResponse
				if rec.Code != tc.status || json.Unmarshal(rec.Body.Bytes(), &session) != nil || session.SessionID == "" {
					t.Fatalf("got %d %s, want %d with a session", rec.Code, rec.Body.String(), tc.status)
				}
			} else {
				expectClosureError(t, rec, tc.status, tc.code)
			}
			if strings.Contains(rec.Body.String(), "db-host") {
				t.Fatalf("the answer shows an internal error: %s", rec.Body.String())
			}
			if tc.status == 403 {
				var body struct {
					EraseAfter time.Time `json:"erase_after"`
				}
				if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || !body.EraseAfter.Equal(closureEraseAfter) {
					t.Fatalf("erase_after = %v (%v), want %v", body.EraseAfter, err, closureEraseAfter)
				}
			}
			if tc.status == 200 {
				in := store.signIns[0]
				wantCancel := tc.path == "/auth/reactivation"
				if in.FirebaseUID != testDecodedToken.UID || in.AuthTime.IsZero() || in.CancelDeletion != wantCancel {
					t.Fatalf("store got %+v, want the token's identity and sign-in time, cancel=%t", in, wantCancel)
				}
			}
		})
	}
}

// A token that may have been revoked never starts a session or a restore.
func TestAccountReturnContract_NeedsARevocationCheck(t *testing.T) {
	for _, path := range []string{"/auth/sessions", "/auth/reactivation"} {
		store := &returnStore{}
		rec := sendReturn(t, store, revocationFails{signInAge(time.Minute)}, path, `{"confirm":true}`)
		expectClosureError(t, rec, 401, httpconst.ErrorCodeUnauthorized)
		if len(store.signIns) != 0 {
			t.Fatalf("%s reached the store", path)
		}
	}
}
