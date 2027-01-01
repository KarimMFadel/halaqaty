package api

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// An old app may fail on any answer, so every answer names the oldest build
// that still works, also a refusal and a timeout.
func TestHandler_EveryAnswerNamesTheOldestAppBuild(t *testing.T) {
	router := NewRouter(MiddlewareSet{
		PingDatabase: func(context.Context) error { return nil },
		Timeout:      10 * time.Millisecond,
		MinAppBuild:  12,
	})
	router.mux.HandleFunc("GET /slow", func(_ http.ResponseWriter, r *http.Request) { <-r.Context().Done() })

	tests := []struct {
		name, method, path string
		wantStatus         int
	}{
		{"success", http.MethodGet, "/health", http.StatusOK},
		{"unknown address", http.MethodGet, "/api/v1/gone", http.StatusNotFound},
		{"timeout", http.MethodGet, "/slow", http.StatusServiceUnavailable},
		{"upload address", http.MethodPost, routeUploadsImagePath, http.StatusNotFound},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			router.Handler().ServeHTTP(rec, httptest.NewRequest(tt.method, tt.path, nil))
			if rec.Code != tt.wantStatus {
				t.Errorf("status = %d, want %d", rec.Code, tt.wantStatus)
			}
			if got := rec.Header().Get(httpconst.HeaderMinAppBuild); got != "12" {
				t.Errorf("%s = %q, want 12", httpconst.HeaderMinAppBuild, got)
			}
		})
	}
}

// Zero stops no app, and still tells one that was stopped to continue.
func TestHandler_NamesNoOldBuildByDefault(t *testing.T) {
	rec := getHealth(func(context.Context) error { return nil })
	if got := rec.Header().Get(httpconst.HeaderMinAppBuild); got != "0" {
		t.Errorf("%s = %q, want 0", httpconst.HeaderMinAppBuild, got)
	}
}
