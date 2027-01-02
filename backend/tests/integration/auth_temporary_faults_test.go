//go:build integration

package integration

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// A 401 makes the app sign the person out, so a database fault answers 503 and
// the session is as good as before once the database is back.
func TestSessionCheck_DatabaseFaultDoesNotEndTheSession(t *testing.T) {
	firebase := &resetFirebase{reset: time.Now()}
	a := newResetAPI(t, firebase)
	for _, tc := range []struct {
		name    string
		faultOf func(*testing.T, *pgxpool.Pool)
	}{
		{name: "database unreachable", faultOf: func(_ *testing.T, pool *pgxpool.Pool) { pool.Close() }},
		// Reads still work, as on a standby, so only the activity update fails.
		{name: "database is read-only", faultOf: func(t *testing.T, pool *pgxpool.Pool) {
			t.Cleanup(pool.Close)
			if _, err := pool.Exec(context.Background(), `SET default_transaction_read_only = on`); err != nil {
				t.Fatal(err)
			}
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			config := a.Pool.Config()
			config.MaxConns = 1
			pool, err := pgxpool.NewWithConfig(context.Background(), config)
			if err != nil {
				t.Fatal(err)
			}
			tc.faultOf(t, pool)
			repo := auth.NewSessionRepository(pool)
			faulty := *a
			faulty.router = api.NewRouter(api.MiddlewareSet{
				Auth:        middleware.NewAuthMiddleware(auth.NewFirebaseVerifier(firebase), auth.NewSessionService(time.Hour), repo),
				AuthHandler: auth.NewHandler(auth.NewService(repo, &testsupport.SignIns{}, nil, time.Hour)),
			}).Handler()
			expectAuthError(t, faulty.post("logout", "", idTokenAfterReset, a.olderSession), http.StatusServiceUnavailable, httpconst.ErrorCodeServiceUnavailable)
		})
	}

	if got := a.post("logout", "", idTokenAfterReset, a.olderSession); got.Code != http.StatusNoContent {
		t.Fatalf("the same session after the faults = %d %s, want 204", got.Code, got.Body)
	}
}

// PostgreSQL reports these IDs as errors, but they are refusals, not faults.
func TestSessionCheck_MalformedSessionIDIsRefused(t *testing.T) {
	a := newResetAPI(t, &resetFirebase{reset: time.Now()})
	for name, sessionID := range map[string]string{"not a UUID": "not-a-uuid", "not UTF-8": "\xff\xfe"} {
		t.Run(name, func(t *testing.T) {
			expectAuthError(t, a.post("logout", "", idTokenAfterReset, sessionID), http.StatusUnauthorized, httpconst.ErrorCodeUnauthorized)
		})
	}
}

// An account that app staff closed (F-022) is a refusal, not a fault.
func TestSessionCheck_AccountClosedByStaffIsRefused(t *testing.T) {
	a := newResetAPI(t, &resetFirebase{reset: time.Now()})
	repo := auth.NewSessionRepository(a.Pool)
	notice := func(context.Context, pgx.Tx, uuid.UUID, uuid.UUID, time.Time) error { return nil }
	repo.EnableStaffClosure(notice)
	repo.EnableCircleTakeoverNotices(notice)
	err := pgx.BeginFunc(context.Background(), a.Pool, func(tx pgx.Tx) error {
		_, err := repo.CloseByStaffInTx(context.Background(), tx, a.person)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	expectAuthError(t, a.post("logout", "", idTokenAfterReset, a.olderSession), http.StatusUnauthorized, httpconst.ErrorCodeUnauthorized)
}

func expectAuthError(t *testing.T, got *httptest.ResponseRecorder, status int, code string) {
	t.Helper()
	if got.Code != status || !strings.Contains(got.Body.String(), `"`+code+`"`) {
		t.Fatalf("got %d %s, want %d %s", got.Code, got.Body, status, code)
	}
}
