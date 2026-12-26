package api

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"testing/synctest"
	"time"
)

func getHealth(ping func(context.Context) error) *httptest.ResponseRecorder {
	rec := httptest.NewRecorder()
	NewRouter(MiddlewareSet{PingDatabase: ping}).Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/health", nil))
	return rec
}

func TestHealth_AnswersForTheDatabase(t *testing.T) {
	tests := []struct {
		name string
		ping func(context.Context) error
		want int
	}{
		{"database answers", func(context.Context) error { return nil }, http.StatusOK},
		{"database is down", func(context.Context) error { return errors.New("dial postgres-host: refused") }, http.StatusServiceUnavailable},
		{"no database check", nil, http.StatusServiceUnavailable},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rec := getHealth(tt.ping)
			if rec.Code != tt.want {
				t.Errorf("status = %d, want %d", rec.Code, tt.want)
			}
			if strings.Contains(rec.Body.String(), "postgres-host") {
				t.Errorf("body shows the reason: %s", rec.Body)
			}
		})
	}
}

func TestHealth_DoesNotWaitForASilentDatabase(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		start := time.Now()
		rec := getHealth(func(ctx context.Context) error {
			<-ctx.Done()
			return ctx.Err()
		})
		if rec.Code != http.StatusServiceUnavailable {
			t.Errorf("status = %d, want %d", rec.Code, http.StatusServiceUnavailable)
		}
		if waited := time.Since(start); waited != healthCheckTimeout {
			t.Errorf("waited %s, want %s", waited, healthCheckTimeout)
		}
	})
}
