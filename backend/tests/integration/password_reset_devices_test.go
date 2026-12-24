//go:build integration

package integration

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	firebaseauth "firebase.google.com/go/v4/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// resetFirebase stands in for the Firebase Admin client of one account.
type resetFirebase struct {
	uid        string
	validAfter time.Time
	readErr    error
}

func (c *resetFirebase) VerifyIDToken(context.Context, string) (*firebaseauth.Token, error) {
	now := time.Now()
	return &firebaseauth.Token{UID: c.uid, AuthTime: now.Unix(), IssuedAt: now.Unix(), Expires: now.Add(time.Hour).Unix(),
		Claims: map[string]any{"email": c.uid + "@example.com"}}, nil
}

func (c *resetFirebase) VerifyIDTokenAndCheckRevoked(ctx context.Context, token string) (*firebaseauth.Token, error) {
	return c.VerifyIDToken(ctx, token)
}

func (c *resetFirebase) GetUser(context.Context, string) (*firebaseauth.UserRecord, error) {
	return &firebaseauth.UserRecord{TokensValidAfterMillis: c.validAfter.UnixMilli()}, c.readErr
}

// FR-063 over HTTP: the revocation time Firebase reports reaches the sign-in,
// on both routes that open a session, and a failed read refuses it.
func TestSignInAfterPasswordReset_EndsTheOlderDevice(t *testing.T) {
	reset := time.Now().Add(-30 * time.Minute)
	for _, tc := range []struct {
		name, path, body string
		validAfter       time.Time
		readErr          error
		wantStatus       int
		wantOldDevice    int
	}{
		{name: "sign-in", path: "/api/v1/auth/sessions", body: `{}`, validAfter: reset, wantStatus: http.StatusOK, wantOldDevice: http.StatusUnauthorized},
		{name: "registration replay", path: "/api/v1/auth/register", body: `{"display_name":"Maryam"}`, validAfter: reset, wantStatus: http.StatusConflict, wantOldDevice: http.StatusUnauthorized},
		{name: "sign-in without a reset", path: "/api/v1/auth/sessions", body: `{}`, validAfter: reset.Add(-24 * time.Hour), wantStatus: http.StatusOK, wantOldDevice: http.StatusOK},
		{name: "failed Firebase read", path: "/api/v1/auth/sessions", body: `{}`, validAfter: reset, readErr: errors.New("firebase is down"), wantStatus: http.StatusUnauthorized, wantOldDevice: http.StatusOK},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := testsupport.NewProgressFixture(t)
			student := f.User("Maryam")
			f.Exec(`UPDATE users SET firebase_uid = 'reset-uid' WHERE id = $1::uuid`, student)
			old := testsupport.DeviceSession(t, f.Pool, student)
			f.Exec(`UPDATE user_sessions SET created_at = $2 WHERE session_id = $1::uuid`, old, reset.Add(-time.Hour))

			repo := auth.NewSessionRepository(f.Pool)
			verifier := auth.NewFirebaseVerifier(&resetFirebase{uid: "reset-uid", validAfter: tc.validAfter, readErr: tc.readErr})
			handler := auth.NewHandler(auth.NewService(repo, nil, time.Hour))
			handler.SetDeviceTokenStore(repo)
			router := api.NewRouter(api.MiddlewareSet{
				Auth:        middleware.NewAuthMiddleware(verifier, auth.NewSessionService(time.Hour), repo),
				AuthHandler: handler,
			}).Handler()
			call := func(path, body, sessionID string) *httptest.ResponseRecorder {
				request := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
				request.Header.Set(httpconst.HeaderAuthorization, httpconst.AuthSchemeBearer+" token")
				request.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
				request.Header.Set(httpconst.HeaderSessionID, sessionID)
				response := httptest.NewRecorder()
				router.ServeHTTP(response, request)
				return response
			}

			if got := call(tc.path, tc.body, ""); got.Code != tc.wantStatus {
				t.Fatalf("sign-in = %d %s, want %d", got.Code, got.Body, tc.wantStatus)
			}
			got := call("/api/v1/auth/fcm-token", `{"token":"old-phone","platform":"android"}`, old)
			if got.Code != tc.wantOldDevice {
				t.Errorf("older device = %d %s, want %d", got.Code, got.Body, tc.wantOldDevice)
			}
			if tc.wantOldDevice == http.StatusUnauthorized && !strings.Contains(got.Body.String(), httpconst.ErrorCodeSessionRevoked) {
				t.Errorf("older device answer = %s, want %s", got.Body, httpconst.ErrorCodeSessionRevoked)
			}
		})
	}
}
