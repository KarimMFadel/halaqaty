package api

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// LiveKit signs its webhooks as application/webhook+json, which no other route accepts.
func TestRouter_WebhookContentTypeReachesOnlyTheWebhook(t *testing.T) {
	handler := sessions.NewHandler(nil)
	handler.SetWebhookVerifier(acceptingVerifier{})
	router := NewRouter(MiddlewareSet{SessionHandler: handler})
	for path, want := range map[string]int{
		pathWebhookLiveKit:      http.StatusNoContent,
		"/api/v1/auth/sessions": http.StatusUnsupportedMediaType,
	} {
		req := httptest.NewRequest(http.MethodPost, path, strings.NewReader("{}"))
		req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeWebhookJSON)
		rec := httptest.NewRecorder()
		router.Handler().ServeHTTP(rec, req)
		if rec.Code != want {
			t.Errorf("POST %s = %d, want %d", path, rec.Code, want)
		}
	}
}

type acceptingVerifier struct{}

func (acceptingVerifier) Verify(*http.Request) (sessions.MediaWebhookEvent, error) {
	return sessions.MediaWebhookEvent{}, nil
}
