package sessions

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
)

// The answer says only that audio is unavailable, so the log must say why.
func TestStartSession_MediaFailureLogsTheProviderCause(t *testing.T) {
	handler, _ := newTestHandler(t)
	handler.service.gateway.(*fakeGateway).ensureErr = fmt.Errorf("create room 7: %w", context.DeadlineExceeded)
	var logs bytes.Buffer
	req := httptest.NewRequest(http.MethodPost, "/api/v1/sessions/"+hTestSessionUUID+"/start", nil)
	req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: us1Teacher}))
	rec := httptest.NewRecorder()
	phttp.LoggerMiddleware(slog.New(slog.NewJSONHandler(&logs, nil)), handler).ServeHTTP(rec, req)
	if rec.Code != http.StatusServiceUnavailable || !strings.Contains(logs.String(), "context deadline exceeded") {
		t.Errorf("status = %d, log = %s; want 503 with the provider's cause", rec.Code, &logs)
	}
}

type panickingQueueObserver struct{ QueueObserver }

func (panickingQueueObserver) OnSessionEnded(context.Context, string) error {
	panic(errors.New("bad row person@example.com"))
}

func TestBoundedQueueObserver_LogsAPanicWithItsPlaceOnly(t *testing.T) {
	var logs bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })
	if err := NewBoundedQueueObserver(panickingQueueObserver{}, 0).OnSessionEnded(context.Background(), hTestSessionUUID); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(logs.String(), "failure_log_test.go") || !strings.Contains(logs.String(), hTestSessionUUID) {
		t.Errorf("log names neither the place nor the session: %s", &logs)
	}
	if strings.Contains(logs.String(), "person@example.com") {
		t.Errorf("log holds the panic value: %s", &logs)
	}
}
