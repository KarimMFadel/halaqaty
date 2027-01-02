//go:build integration

package integration

import (
	"cmp"
	"context"
	"errors"
	"fmt"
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

const (
	resetUID   = "reset-uid"
	resetEmail = resetUID + "@example.com"
	// The ID token of the older device was issued before the reset and has not expired.
	idTokenBeforeReset = "before-reset"
	idTokenAfterReset  = "after-reset"
	// The older device refreshed its ID token: issued now, for the old sign-in.
	idTokenRefreshed = "refreshed"
)

// resetFirebase stands in for the Firebase Admin client of one account. The
// verifier compares the token with the time GetUser returns.
type resetFirebase struct {
	reset      time.Time
	validAfter time.Time
	readErr    error
	endErr     error
	// provider is the way of signing in, and googleEmail the email Google has
	// for the person. The account always has a password; it has Google when
	// googleEmail is set.
	provider, googleEmail string
	// signedIn fixes the time of the newer device's sign-in. It is now otherwise.
	signedIn time.Time
	// reads counts GetUser. onRead runs before each with its number.
	reads  int
	onRead func(read int)
}

func (c *resetFirebase) VerifyIDToken(_ context.Context, token string) (*firebaseauth.Token, error) {
	signedIn, issued := time.Now(), time.Now()
	if !c.signedIn.IsZero() {
		signedIn = c.signedIn
	}
	if token != idTokenAfterReset {
		signedIn = c.reset.Add(-20 * time.Minute)
	}
	if token == idTokenBeforeReset {
		issued = signedIn
	}
	decoded := &firebaseauth.Token{UID: resetUID, AuthTime: signedIn.Unix(), IssuedAt: issued.Unix(), Expires: time.Now().Add(time.Hour).Unix(),
		Claims: map[string]any{"email": resetEmail}}
	decoded.Firebase.SignInProvider = cmp.Or(c.provider, "password")
	return decoded, nil
}

func (c *resetFirebase) VerifyIDTokenAndCheckRevoked(ctx context.Context, token string) (*firebaseauth.Token, error) {
	return c.VerifyIDToken(ctx, token)
}

func (c *resetFirebase) GetUser(_ context.Context, uid string) (*firebaseauth.UserRecord, error) {
	if uid != resetUID {
		return nil, fmt.Errorf("firebase has no user %q", uid)
	}
	c.reads++
	if c.onRead != nil {
		c.onRead(c.reads)
	}
	ways := []*firebaseauth.UserInfo{{ProviderID: "password", Email: resetEmail}}
	if c.googleEmail != "" {
		ways = append(ways, &firebaseauth.UserInfo{ProviderID: "google.com", Email: c.googleEmail})
	}
	return &firebaseauth.UserRecord{UserInfo: &firebaseauth.UserInfo{Email: resetEmail}, ProviderUserInfo: ways, TokensValidAfterMillis: c.validAfter.UnixMilli()}, c.readErr
}

// RevokeRefreshTokens ends the sign-ins. Like Firebase, it stores whole seconds.
func (c *resetFirebase) RevokeRefreshTokens(_ context.Context, uid string) error {
	if uid != resetUID {
		return fmt.Errorf("firebase has no user %q", uid)
	}
	if c.endErr == nil {
		c.validAfter = time.Now().Truncate(time.Second)
	}
	return c.endErr
}

// resetAPI serves the auth routes for one person who has an older device.
type resetAPI struct {
	*testsupport.ProgressFixture
	router       http.Handler
	firebase     *resetFirebase
	person       string
	olderSession string
}

func newResetAPI(t *testing.T, firebase *resetFirebase) *resetAPI {
	t.Helper()
	a := &resetAPI{ProgressFixture: testsupport.NewProgressFixture(t), firebase: firebase}
	a.person = a.User("Maryam")
	a.Exec(`UPDATE users SET firebase_uid = $2 WHERE id = $1::uuid`, a.person, resetUID)
	a.olderSession = testsupport.DeviceSession(t, a.Pool, a.person)
	a.Exec(`UPDATE user_sessions SET created_at = $2 WHERE session_id = $1::uuid`, a.olderSession, firebase.reset.Add(-20*time.Minute))

	repo := auth.NewSessionRepository(a.Pool)
	handler := auth.NewHandler(auth.NewService(repo, auth.NewFirebaseSignIns(firebase), nil, time.Hour))
	handler.SetDeviceTokenStore(repo)
	a.router = api.NewRouter(api.MiddlewareSet{
		Auth:        middleware.NewAuthMiddleware(auth.NewFirebaseVerifier(firebase), auth.NewSessionService(time.Hour), repo),
		AuthHandler: handler,
	}).Handler()
	return a
}

func (a *resetAPI) post(path, body, idToken, sessionID string) *httptest.ResponseRecorder {
	request := httptest.NewRequest(http.MethodPost, "/api/v1/auth/"+path, strings.NewReader(body))
	request.Header.Set(httpconst.HeaderAuthorization, httpconst.AuthSchemeBearer+" "+idToken)
	request.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	request.Header.Set(httpconst.HeaderSessionID, sessionID)
	response := httptest.NewRecorder()
	a.router.ServeHTTP(response, request)
	return response
}

func (a *resetAPI) pushTokens(t *testing.T) int {
	t.Helper()
	var count int
	if err := a.Pool.QueryRow(context.Background(), `SELECT count(*) FROM device_tokens WHERE user_id = $1::uuid`, a.person).Scan(&count); err != nil {
		t.Fatal(err)
	}
	return count
}

// FR-063 over HTTP: the revocation time Firebase reports reaches the sign-in,
// on both routes that open a session, and a failed read refuses it.
func TestSignInAfterPasswordReset_EndsTheOlderDevice(t *testing.T) {
	reset := time.Now().Add(-10 * time.Minute)
	for _, tc := range []struct {
		name, path, body string
		validAfter       time.Time
		readErr          error
		wantStatus       int
		wantOlderDevice  int
	}{
		{name: "sign-in", path: "sessions", body: `{}`, validAfter: reset, wantStatus: http.StatusOK, wantOlderDevice: http.StatusUnauthorized},
		{name: "registration replay", path: "register", body: `{"display_name":"Maryam"}`, validAfter: reset, wantStatus: http.StatusConflict, wantOlderDevice: http.StatusUnauthorized},
		{name: "sign-in without a reset", path: "sessions", body: `{}`, validAfter: reset.Add(-24 * time.Hour), wantStatus: http.StatusOK, wantOlderDevice: http.StatusNoContent},
		{name: "failed Firebase read", path: "sessions", body: `{}`, validAfter: reset, readErr: errors.New("firebase is down"), wantStatus: http.StatusUnauthorized, wantOlderDevice: http.StatusNoContent},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := newResetAPI(t, &resetFirebase{reset: reset, validAfter: tc.validAfter, readErr: tc.readErr})
			if got := a.post(tc.path, tc.body, idTokenAfterReset, ""); got.Code != tc.wantStatus {
				t.Fatalf("sign-in = %d %s, want %d", got.Code, got.Body, tc.wantStatus)
			}
			// Logout needs an active session and no revocation check.
			got := a.post("logout", "", idTokenBeforeReset, a.olderSession)
			if got.Code != tc.wantOlderDevice {
				t.Errorf("older device = %d %s, want %d", got.Code, got.Body, tc.wantOlderDevice)
			}
			if tc.wantOlderDevice == http.StatusUnauthorized && !strings.Contains(got.Body.String(), httpconst.ErrorCodeSessionRevoked) {
				t.Errorf("older device answer = %s, want %s", got.Body, httpconst.ErrorCodeSessionRevoked)
			}
		})
	}
}

// Security review of PR 102, 2026-12-24: an older device registered a push token
// after the reset and logged out, so the next sign-in found no session to end
// and the token stayed.
func TestPasswordReset_OlderDeviceCannotLeaveAPushTokenBehind(t *testing.T) {
	const olderPhone = `{"token":"older-phone","platform":"android"}`
	reset := time.Now().Add(-10 * time.Minute)
	a := newResetAPI(t, &resetFirebase{reset: reset, validAfter: reset})

	if got := a.post("fcm-token", olderPhone, idTokenBeforeReset, a.olderSession); got.Code != http.StatusUnauthorized {
		t.Errorf("push registration after the reset = %d, want 401", got.Code)
	}
	if got := a.pushTokens(t); got != 0 {
		t.Errorf("push tokens after the refused registration = %d, want 0", got)
	}
	if got := a.post("logout", "", idTokenBeforeReset, a.olderSession); got.Code != http.StatusNoContent {
		t.Fatalf("older device logout = %d %s", got.Code, got.Body)
	}
	if got := a.post("sessions", `{}`, idTokenAfterReset, ""); got.Code != http.StatusOK {
		t.Fatalf("sign-in = %d %s", got.Code, got.Body)
	}
	if got := a.pushTokens(t); got != 0 {
		t.Errorf("push tokens after the sign-in = %d, want 0", got)
	}
}

func TestRegisterFcmToken_WithoutAReset(t *testing.T) {
	now := time.Now()
	for _, tc := range []struct {
		name       string
		readErr    error
		wantStatus int
		wantStored int
	}{
		{name: "signed-in device", wantStatus: http.StatusOK, wantStored: 1},
		{name: "failed Firebase read stores nothing", readErr: errors.New("firebase is down"), wantStatus: http.StatusUnauthorized},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := newResetAPI(t, &resetFirebase{reset: now, validAfter: now.Add(-24 * time.Hour), readErr: tc.readErr})
			if got := a.post("fcm-token", `{"token":"phone","platform":"android"}`, idTokenBeforeReset, a.olderSession); got.Code != tc.wantStatus {
				t.Errorf("push registration = %d %s, want %d", got.Code, got.Body, tc.wantStatus)
			}
			if got := a.pushTokens(t); got != tc.wantStored {
				t.Errorf("push tokens = %d, want %d", got, tc.wantStored)
			}
		})
	}
}
