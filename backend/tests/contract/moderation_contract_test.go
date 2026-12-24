//go:build contract

package contract

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/moderation"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// Every moderation route refuses a request without a session before it reaches
// the feature: the handler here has no service behind it (F-022).
func TestModerationContract_RoutesNeedASession(t *testing.T) {
	router := api.NewRouter(api.MiddlewareSet{
		Auth:              middleware.NewAuthMiddleware(signInAge(time.Minute), auth.NewSessionService(time.Hour), &stubSessionRepo{}),
		ModerationHandler: moderation.NewHandler(nil),
	})
	for _, route := range []string{
		"GET /staff/reports",
		"GET /staff/reports/" + contractCircleID,
		"POST /staff/reports/" + contractCircleID + "/decision",
		"POST /staff/account-actions/" + contractCircleID + "/reversal",
		"GET /users/me/warnings",
		"POST /users/me/warnings/" + contractCircleID + "/acknowledgement",
	} {
		method, path, _ := strings.Cut(route, " ")
		for _, bearer := range []string{"", bearerValid} {
			req := httptest.NewRequest(method, "/api/v1"+path, strings.NewReader(`{}`))
			req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
			if bearer != "" {
				req.Header.Set(httpconst.HeaderAuthorization, bearer)
			}
			rec := httptest.NewRecorder()
			router.Handler().ServeHTTP(rec, req)
			if rec.Code != http.StatusUnauthorized {
				t.Errorf("%s, bearer=%t: %d %s", route, bearer != "", rec.Code, rec.Body)
			}
		}
	}
}
