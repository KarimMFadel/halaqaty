package middleware

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
)

const (
	testFirebaseUID = "firebase-123"
	testLocalUserID = "11111111-1111-1111-1111-111111111111"
	testEmail       = "user@halaqaty.app"
	testValidToken  = "valid-token"
)

var testDecodedToken = &auth.DecodedToken{
	UID:   testFirebaseUID,
	Email: testEmail,
}

func TestAuthMiddleware_RequireVerifiedFirebase(t *testing.T) {
	verifier := &stubVerifier{token: testValidToken, decoded: testDecodedToken}
	repo := &stubSessionRepo{userID: testLocalUserID, failLocalUserLookup: true}
	svc := auth.NewSessionService(30 * 24 * time.Hour)
	mw := NewAuthMiddleware(verifier, svc, repo)

	okHandler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		principal, ok := CurrentPrincipal(r.Context())
		if !ok {
			t.Error("expected principal in context")
		}
		if principal.UserID != "" {
			t.Errorf("expected empty local user id for registration, got %q", principal.UserID)
		}
		if principal.FirebaseUID != testFirebaseUID {
			t.Errorf("firebase uid: got %q, want %q", principal.FirebaseUID, testFirebaseUID)
		}
		if principal.Email != testEmail {
			t.Errorf("email: got %q, want %q", principal.Email, testEmail)
		}
		w.WriteHeader(http.StatusOK)
	})

	protected := mw.RequireVerifiedFirebase(okHandler)

	cases := []struct {
		name       string
		authHeader string
		wantStatus int
		wantCode   string
	}{
		{
			name:       "verified new firebase uid is accepted without local user",
			authHeader: "Bearer " + testValidToken,
			wantStatus: http.StatusOK,
		},
		{
			name:       "missing bearer token is rejected",
			authHeader: "",
			wantStatus: http.StatusUnauthorized,
			wantCode:   httpconst.ErrorCodeUnauthorized,
		},
		{
			name:       "invalid bearer token is rejected",
			authHeader: "Bearer invalid-token",
			wantStatus: http.StatusUnauthorized,
			wantCode:   httpconst.ErrorCodeUnauthorized,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			repo.localUserLookups = 0
			req := httptest.NewRequest(http.MethodPost, "/auth/register", nil)
			if tc.authHeader != "" {
				req.Header.Set(httpconst.HeaderAuthorization, tc.authHeader)
			}

			rec := httptest.NewRecorder()
			protected.ServeHTTP(rec, req)

			if rec.Code != tc.wantStatus {
				t.Fatalf("status: got %d, want %d", rec.Code, tc.wantStatus)
			}

			if tc.wantStatus == http.StatusOK {
				if repo.localUserLookups != 0 {
					t.Fatalf("local user lookup called %d time(s), expected 0", repo.localUserLookups)
				}
				return
			}

			var envelope phttp.ErrorEnvelope
			if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil {
				t.Fatalf("invalid error envelope: %v", err)
			}
			if envelope.Error.Code != tc.wantCode {
				t.Fatalf("error code: got %q, want %q", envelope.Error.Code, tc.wantCode)
			}
		})
	}
}

func TestAuthMiddleware_RevocationUnavailableRejectsProvisioning(t *testing.T) {
	for _, tc := range []struct {
		name string
		wrap func(*AuthMiddleware, http.Handler) http.Handler
		path string
	}{
		{
			name: "registration",
			wrap: func(mw *AuthMiddleware, next http.Handler) http.Handler {
				return mw.RequireVerifiedFirebase(next)
			},
			path: "/auth/register",
		},
		{
			name: "account deletion with backend session",
			wrap: func(mw *AuthMiddleware, next http.Handler) http.Handler {
				return mw.RequireRevocationChecked(next)
			},
			path: "/auth/me",
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			verifier := &stubVerifier{token: testValidToken, err: errors.New("Firebase revocation check unavailable")}
			mw := NewAuthMiddleware(verifier, auth.NewSessionService(time.Hour), &stubSessionRepo{userID: testLocalUserID})
			handlerCalled := false
			protected := tc.wrap(mw, http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
				handlerCalled = true
				w.WriteHeader(http.StatusCreated)
			}))
			req := httptest.NewRequest(http.MethodPost, tc.path, nil)
			req.Header.Set(httpconst.HeaderAuthorization, "Bearer "+testValidToken)
			rec := httptest.NewRecorder()
			protected.ServeHTTP(rec, req)
			if rec.Code != http.StatusUnauthorized || handlerCalled {
				t.Fatalf("revocation outage: status=%d handlerCalled=%v", rec.Code, handlerCalled)
			}
		})
	}
}

func TestAuthMiddleware_SetMetrics_RecordsRejectionsAndRequests(t *testing.T) {
	verifier := &stubVerifier{token: testValidToken, decoded: testDecodedToken}
	repo := &stubSessionRepo{userID: testLocalUserID}
	mw := NewAuthMiddleware(verifier, auth.NewSessionService(30*24*time.Hour), repo)

	authMetrics := new(metrics.AuthMetrics)
	mw.SetMetrics(authMetrics)

	protected := mw.RequireVerifiedFirebase(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
	}))

	rejected := httptest.NewRequest(http.MethodPost, "/auth/register", nil) // no bearer token
	rec := httptest.NewRecorder()
	protected.ServeHTTP(rec, rejected)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("unauthenticated status: got %d, want %d", rec.Code, http.StatusUnauthorized)
	}
	if summary := authMetrics.Summary(); summary.RejectionsTotal != 1 || summary.RequestsTotal != 0 {
		t.Fatalf("after rejection: summary=%+v, want rejections=1 requests=0", summary)
	}

	accepted := httptest.NewRequest(http.MethodPost, "/auth/register", nil)
	accepted.Header.Set(httpconst.HeaderAuthorization, "Bearer "+testValidToken)
	rec = httptest.NewRecorder()
	protected.ServeHTTP(rec, accepted)
	if rec.Code != http.StatusOK {
		t.Fatalf("authenticated status: got %d, want %d", rec.Code, http.StatusOK)
	}
	if summary := authMetrics.Summary(); summary.RejectionsTotal != 1 || summary.RequestsTotal != 1 {
		t.Fatalf("after acceptance: summary=%+v, want rejections=1 requests=1", summary)
	}
}

// A 401 makes the app sign the person out, so only a real refusal may give one.
func TestAuthMiddleware_TellsTemporaryFaultsFromRefusals(t *testing.T) {
	const sessionID = "33333333-3333-3333-3333-333333333333"
	databaseDown := fmt.Errorf("scan session: %w", errors.New("connection refused"))
	require, checked := (*AuthMiddleware).Require, (*AuthMiddleware).RequireRevocationChecked
	for _, tc := range []struct {
		name       string
		wrap       func(*AuthMiddleware, http.Handler) http.Handler
		verifier   stubVerifier
		repo       stubSessionRepo
		wantStatus int
		wantCode   string
	}{
		{name: "Firebase keys unreachable", wrap: require, verifier: stubVerifier{err: fmt.Errorf("%w: dial tcp", auth.ErrTokenCheckUnavailable)}, wantStatus: http.StatusServiceUnavailable, wantCode: httpconst.ErrorCodeServiceUnavailable},
		{name: "user lookup fails", wrap: require, repo: stubSessionRepo{lookupErr: databaseDown}, wantStatus: http.StatusServiceUnavailable, wantCode: httpconst.ErrorCodeServiceUnavailable},
		{name: "user lookup times out", wrap: require, repo: stubSessionRepo{lookupErr: context.DeadlineExceeded}, wantStatus: http.StatusServiceUnavailable, wantCode: httpconst.ErrorCodeServiceUnavailable},
		{name: "session read fails", wrap: require, repo: stubSessionRepo{readErr: databaseDown}, wantStatus: http.StatusServiceUnavailable, wantCode: httpconst.ErrorCodeServiceUnavailable},
		{name: "activity update fails", wrap: require, repo: stubSessionRepo{touchErr: databaseDown}, wantStatus: http.StatusServiceUnavailable, wantCode: httpconst.ErrorCodeServiceUnavailable},
		{name: "session read fails after the revocation check", wrap: checked, repo: stubSessionRepo{readErr: databaseDown}, wantStatus: http.StatusServiceUnavailable, wantCode: httpconst.ErrorCodeServiceUnavailable},

		{name: "expired token", wrap: require, verifier: stubVerifier{err: auth.ErrExpiredToken}, wantStatus: http.StatusUnauthorized, wantCode: httpconst.ErrorCodeUnauthorized},
		{name: "unknown or closed account", wrap: require, repo: stubSessionRepo{lookupErr: auth.ErrUserNotFound}, wantStatus: http.StatusUnauthorized, wantCode: httpconst.ErrorCodeUnauthorized},
		{name: "unknown session", wrap: require, repo: stubSessionRepo{readErr: auth.ErrSessionNotFound}, wantStatus: http.StatusUnauthorized, wantCode: httpconst.ErrorCodeSessionNotFound},
		{name: "malformed session ID", wrap: require, repo: stubSessionRepo{readErr: auth.ErrMalformedSessionID}, wantStatus: http.StatusUnauthorized, wantCode: httpconst.ErrorCodeUnauthorized},
		{name: "session removed before the activity update", wrap: require, repo: stubSessionRepo{touchErr: auth.ErrSessionNotFound}, wantStatus: http.StatusUnauthorized, wantCode: httpconst.ErrorCodeUnauthorized},
		{name: "Firebase cannot answer the revocation check (FR-064)", wrap: checked, verifier: stubVerifier{revocationErr: auth.ErrRevocationCheckUnavailable}, wantStatus: http.StatusUnauthorized, wantCode: httpconst.ErrorCodeUnauthorized},
	} {
		t.Run(tc.name, func(t *testing.T) {
			tc.verifier.token, tc.verifier.decoded = testValidToken, testDecodedToken
			tc.repo.sessionID, tc.repo.userID = sessionID, testLocalUserID
			rec, logs := serveProtected(t, tc.wrap, &tc.verifier, &tc.repo, context.Background(), sessionID)

			var envelope phttp.ErrorEnvelope
			if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil {
				t.Fatalf("invalid error envelope: %v", err)
			}
			if rec.Code != tc.wantStatus || envelope.Error.Code != tc.wantCode {
				t.Fatalf("got %d %s, want %d %s", rec.Code, envelope.Error.Code, tc.wantStatus, tc.wantCode)
			}
			fault := tc.wantStatus == http.StatusServiceUnavailable
			if fault && envelope.Error.Message != httpconst.ErrorMessageServiceUnavailable {
				t.Errorf("message = %q, want the generic one", envelope.Error.Message)
			}
			if logged := logs != ""; logged != fault {
				t.Errorf("logged = %t, want %t: %s", logged, fault, logs)
			}
			for _, private := range []string{testValidToken, sessionID, testFirebaseUID, testLocalUserID, testEmail} {
				if strings.Contains(logs, private) {
					t.Errorf("the log holds %q: %s", private, logs)
				}
			}
		})
	}
}

func TestAuthMiddleware_ClientCancellationIsNotAServerFault(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	for _, tc := range []struct {
		name     string
		verifier stubVerifier
		repo     stubSessionRepo
	}{
		{name: "while the keys are fetched", verifier: stubVerifier{err: auth.ErrTokenCheckUnavailable}},
		{name: "while the session is read", repo: stubSessionRepo{readErr: context.Canceled}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			tc.verifier.token, tc.verifier.decoded = testValidToken, testDecodedToken
			tc.repo.userID = testLocalUserID
			rec, logs := serveProtected(t, (*AuthMiddleware).Require, &tc.verifier, &tc.repo, ctx, "any")
			if rec.Code != statusClientClosedRequest || logs != "" {
				t.Fatalf("got %d, log %q; want %d and no log", rec.Code, logs, statusClientClosedRequest)
			}
		})
	}
}

// The server's own deadline also ends the request context, but it is a fault.
func TestAuthMiddleware_ExpiredDeadlineIsAServerFault(t *testing.T) {
	ctx, cancel := context.WithDeadline(context.Background(), time.Now().Add(-time.Second))
	defer cancel()
	verifier := &stubVerifier{token: testValidToken, decoded: testDecodedToken}
	repo := &stubSessionRepo{userID: testLocalUserID, readErr: context.DeadlineExceeded}
	rec, logs := serveProtected(t, (*AuthMiddleware).Require, verifier, repo, ctx, "any")
	if rec.Code != http.StatusServiceUnavailable {
		t.Errorf("status = %d, want 503", rec.Code)
	}
	if strings.Count(logs, "\n") != 1 || !strings.Contains(logs, `"level":"ERROR"`) {
		t.Errorf("log = %q, want one error line", logs)
	}
}

// serveProtected sends one signed-in request that must not reach the handler,
// and returns the answer and what was logged.
func serveProtected(t *testing.T, wrap func(*AuthMiddleware, http.Handler) http.Handler, verifier *stubVerifier, repo *stubSessionRepo, ctx context.Context, sessionID string) (*httptest.ResponseRecorder, string) {
	t.Helper()
	var logs bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })

	mw := NewAuthMiddleware(verifier, auth.NewSessionService(time.Hour), repo)
	protected := wrap(mw, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		t.Error("the request reached the handler")
	}))
	req := httptest.NewRequestWithContext(ctx, http.MethodGet, "/auth/me", nil)
	req.Header.Set(httpconst.HeaderAuthorization, "Bearer "+testValidToken)
	req.Header.Set(httpconst.HeaderSessionID, sessionID)
	rec := httptest.NewRecorder()
	protected.ServeHTTP(rec, req)
	return rec, logs.String()
}

type stubVerifier struct {
	token   string
	decoded *auth.DecodedToken
	err     error
	// revocationErr fails only the check with Firebase.
	revocationErr error
}

func (v *stubVerifier) Verify(_ context.Context, bearerToken string) (*auth.DecodedToken, error) {
	if bearerToken != v.token {
		return nil, errors.New("invalid token")
	}
	if v.err != nil {
		return nil, v.err
	}
	return v.decoded, nil
}

func (v *stubVerifier) VerifyAndCheckRevoked(ctx context.Context, token string) (*auth.DecodedToken, error) {
	if v.revocationErr != nil {
		return nil, v.revocationErr
	}
	return v.Verify(ctx, token)
}

type stubSessionRepo struct {
	sessionID           string
	userID              string
	revokedAt           *time.Time
	expiresAt           time.Time
	touched             bool
	rejectFirebaseUID   bool
	failLocalUserLookup bool
	localUserLookups    int
	lookupErr           error
	readErr             error
	touchErr            error
}

func (r *stubSessionRepo) GetByID(_ context.Context, sessionID string) (auth.Session, error) {
	if r.readErr != nil {
		return auth.Session{}, r.readErr
	}
	if strings.TrimSpace(sessionID) == "" || sessionID != r.sessionID {
		return auth.Session{}, auth.ErrSessionNotFound
	}
	return auth.Session{
		ID:             r.sessionID,
		UserID:         r.userID,
		LastActivityAt: time.Now().UTC().Add(-time.Minute),
		ExpiresAt:      r.expiresAt,
		RevokedAt:      r.revokedAt,
	}, nil
}

func (r *stubSessionRepo) Touch(_ context.Context, _ string, _ time.Time) error {
	r.touched = true
	return r.touchErr
}

func (r *stubSessionRepo) GetLocalUserIDByFirebaseUID(_ context.Context, firebaseUID string) (string, error) {
	r.localUserLookups++
	if r.lookupErr != nil {
		return "", r.lookupErr
	}
	if r.failLocalUserLookup {
		return "", errors.New("local user lookup should not be called")
	}
	if r.rejectFirebaseUID {
		return "", auth.ErrUserNotFound
	}
	if firebaseUID == testFirebaseUID {
		return r.userID, nil
	}
	return "", auth.ErrUserNotFound
}
