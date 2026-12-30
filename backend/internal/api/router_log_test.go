package api

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/profile"
)

// orderedChecks records which access checks ran, in order.
type orderedChecks struct {
	wiringVerifier
	wiringSessionRepo
	ran []string
}

func (c *orderedChecks) Verify(ctx context.Context, token string) (*auth.DecodedToken, error) {
	c.ran = append(c.ran, "token")
	return c.wiringVerifier.Verify(ctx, token)
}

func (c *orderedChecks) GetByID(ctx context.Context, sessionID string) (auth.Session, error) {
	c.ran = append(c.ran, "session")
	return c.wiringSessionRepo.GetByID(ctx, sessionID)
}

func (c *orderedChecks) RoleForUserInCircle(context.Context, string, string) (string, error) {
	c.ran = append(c.ran, "role")
	return "student", nil
}

// Each refusal must stop the request before the next check: IP limit, token,
// session, per-user limit, role.
func TestRouter_AccessChecksRunInOrder(t *testing.T) {
	const path = "/api/v1/circles/" + wiringCircleID + "/join-requests"
	tests := map[string]struct {
		perIP, perUser, requests int
		token, session           string
		wantStatus               int
		wantRan                  []string
	}{
		"IP limit before token":        {1, 0, 2, "wrong", wiringSessionID, http.StatusTooManyRequests, []string{"token"}},
		"token before session":         {0, 0, 1, "wrong", wiringSessionID, http.StatusUnauthorized, []string{"token"}},
		"session before role":          {0, 0, 1, wiringBearerToken, "unknown", http.StatusUnauthorized, []string{"token", "session"}},
		"role after token and session": {0, 0, 1, wiringBearerToken, wiringSessionID, http.StatusForbidden, []string{"token", "session", "role"}},
		"user limit before role":       {0, 1, 2, wiringBearerToken, wiringSessionID, http.StatusTooManyRequests, []string{"token", "session", "role", "token", "session"}},
	}
	for name, tt := range tests {
		t.Run(name, func(t *testing.T) {
			checks := &orderedChecks{}
			handler := NewRouter(MiddlewareSet{
				Auth:      middleware.NewAuthMiddleware(checks, auth.NewSessionService(time.Hour), checks),
				Role:      middleware.NewRoleMiddleware(checks),
				RateLimit: middleware.NewRateLimitMiddleware(tt.perIP, tt.perUser),
			}).Handler()
			var rec *httptest.ResponseRecorder
			for range tt.requests {
				req := httptest.NewRequest(http.MethodGet, path, nil)
				req.Header.Set(httpconst.HeaderAuthorization, "Bearer "+tt.token)
				req.Header.Set(httpconst.HeaderSessionID, tt.session)
				rec = httptest.NewRecorder()
				handler.ServeHTTP(rec, req)
			}
			if rec.Code != tt.wantStatus || !slices.Equal(checks.ran, tt.wantRan) {
				t.Errorf("status = %d, ran = %v; want %d, %v", rec.Code, checks.ran, tt.wantStatus, tt.wantRan)
			}
		})
	}
}

// failingProfileStore fails a read with an error that quotes personal data, or
// panics when err is nil.
type failingProfileStore struct {
	wiringProfileStore
	err error
}

func (s *failingProfileStore) GetByUserID(context.Context, string) (profile.Record, error) {
	if s.err == nil {
		panic("profile of wiring@halaqaty.app is broken")
	}
	return profile.Record{}, s.err
}

func TestRouter_LogsFailuresWithIDsOnly(t *testing.T) {
	for name, failure := range map[string]error{
		"error": fmt.Errorf("read profile: %w", errors.New(`bad row "wiring@halaqaty.app"`)),
		"panic": nil,
	} {
		t.Run(name, func(t *testing.T) {
			var logs bytes.Buffer
			rec := httptest.NewRecorder()
			NewRouter(MiddlewareSet{
				Auth:           wiringAuthMiddleware(),
				ProfileHandler: profile.NewHandler(profile.NewService(&failingProfileStore{err: failure})),
				Logger:         slog.New(slog.NewJSONHandler(&logs, nil)),
			}).Handler().ServeHTTP(rec, wiringAuthenticatedRequest(http.MethodGet, "/api/v1/auth/me", ""))

			if rec.Code != http.StatusInternalServerError {
				t.Fatalf("status = %d, want 500", rec.Code)
			}
			for line := range strings.Lines(logs.String()) {
				if !strings.Contains(line, `"request_id":"`+rec.Header().Get(httpconst.HeaderRequestID)+`"`) {
					t.Errorf("line without the answer's request ID: %s", line)
				}
			}
			for _, want := range []string{`"level":"ERROR"`, `"status":500`, `"user_id":"` + wiringLocalUserID + `"`} {
				if !strings.Contains(logs.String(), want) {
					t.Errorf("log lacks %s: %s", want, &logs)
				}
			}
			for _, secret := range []string{"wiring@halaqaty.app", wiringBearerToken, wiringFirebaseUID, wiringSessionID} {
				if strings.Contains(logs.String(), secret) {
					t.Errorf("log holds %q: %s", secret, &logs)
				}
			}
		})
	}
}
