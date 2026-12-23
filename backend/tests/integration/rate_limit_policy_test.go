//go:build integration

// Package integration contains feature-001 integration tests.
// RateLimitPolicy tests exercise the in-memory rate limiters and the realtime
// hub limits and do not require a database connection; they are tagged integration to run in the
// same suite as other integration tests.
package integration

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/config"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

// ratePrincipal returns a principal-injecting handler that sets the given userID.
func ratePrincipal(userID string, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		principal := auth.AuthPrincipal{UserID: userID, FirebaseUID: "uid-" + userID}
		next.ServeHTTP(w, r.WithContext(auth.WithPrincipal(r.Context(), principal)))
	})
}

// rateOKHandler is a trivial 200 endpoint used to count successful vs. limited requests.
var rateOKHandler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
	w.WriteHeader(http.StatusOK)
})

// hitCount counts how many responses have the given status out of n requests.
func hitCount(t *testing.T, h http.Handler, n int, ip, userID string) (ok, limited int) {
	t.Helper()
	for range n {
		req := httptest.NewRequest(http.MethodGet, "/ping", nil)
		if ip != "" {
			req.RemoteAddr = ip + ":9000"
		}
		if userID != "" {
			req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: userID}))
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code == http.StatusTooManyRequests {
			limited++
		} else {
			ok++
		}
	}
	return ok, limited
}

// TestRateLimitPolicy_IPLimit asserts that requests beyond perIPPerMin from the
// same IP are rejected with 429 by LimitByIP.
func TestRateLimitPolicy_IPLimit(t *testing.T) {
	const limit = 5
	rl := middleware.NewRateLimitMiddleware(limit, 1000)
	handler := rl.LimitByIP(rateOKHandler)

	ok, limited := hitCount(t, handler, limit+3, "10.0.0.1", "")
	if ok != limit {
		t.Errorf("expected %d successful requests before IP cap, got %d", limit, ok)
	}
	if limited != 3 {
		t.Errorf("expected 3 rate-limited responses after IP cap, got %d", limited)
	}
}

// TestRateLimitPolicy_UserLimit asserts per-user request cap is enforced with 429 by Limit.
func TestRateLimitPolicy_UserLimit(t *testing.T) {
	const limit = 5
	rl := middleware.NewRateLimitMiddleware(1000, limit)
	handler := rl.Limit(rateOKHandler)

	ok, limited := hitCount(t, handler, limit+2, "", "user-abc")
	if ok != limit {
		t.Errorf("expected %d successful requests before user cap, got %d", limit, ok)
	}
	if limited != 2 {
		t.Errorf("expected 2 rate-limited responses after user cap, got %d", limited)
	}
}

// TestRateLimitPolicy_DifferentIPsNotBlocked asserts distinct IPs have independent
// budgets under LimitByIP.
func TestRateLimitPolicy_DifferentIPsNotBlocked(t *testing.T) {
	const limit = 3
	rl := middleware.NewRateLimitMiddleware(limit, 1000)
	handler := rl.LimitByIP(rateOKHandler)

	// Both IPs should get their own full budget.
	ok1, _ := hitCount(t, handler, limit, "10.0.0.1", "")
	ok2, _ := hitCount(t, handler, limit, "10.0.0.2", "")
	if ok1 != limit || ok2 != limit {
		t.Errorf("distinct IPs should each get %d requests; got ip1=%d ip2=%d", limit, ok1, ok2)
	}
}

// wsCircleReader gives every realtime ticket one circle; the hub limits do not
// depend on it.
type wsCircleReader struct{}

func (wsCircleReader) ListCircleIDs(context.Context, string) ([]string, error) {
	return []string{"11111111-1111-1111-1111-111111111111"}, nil
}

// newLimitedHub serves a realtime hub whose limits come from
// AUTH_WS_MAX_CONNECTIONS_PER_USER and AUTH_WS_MAX_MESSAGES_PER_MIN, as in
// cmd/api, and returns a ticket token for userID.
func newLimitedHub(t *testing.T, maxConnections, maxMessages, userID string) (*httptest.Server, string) {
	t.Helper()
	t.Setenv("AUTH_WS_MAX_CONNECTIONS_PER_USER", maxConnections)
	t.Setenv("AUTH_WS_MAX_MESSAGES_PER_MIN", maxMessages)
	cfg, err := config.LoadAuthConfig()
	if err != nil {
		t.Fatalf("load config: %v", err)
	}
	tickets := realtime.NewTicketService(wsCircleReader{})
	hub := realtime.NewHub(tickets, nil)
	hub.SetLimits(cfg.WSMaxConnectionsPerUsr, cfg.WSMaxMessagesPerMin)
	server := httptest.NewServer(hub)
	t.Cleanup(server.Close)
	ticket, err := tickets.Issue(context.Background(), userID)
	if err != nil {
		t.Fatalf("issue ticket: %v", err)
	}
	return server, ticket.Token
}

// dialWS opens one realtime connection and returns the HTTP status of the
// upgrade, 101 when it succeeded.
func dialWS(t *testing.T, server *httptest.Server, token string) (*websocket.Conn, int) {
	t.Helper()
	conn, response, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(server.URL, "http")+"?token="+token, nil)
	if response == nil {
		t.Fatalf("dial: %v", err)
	}
	if conn != nil {
		t.Cleanup(func() { _ = conn.Close() })
	}
	return conn, response.StatusCode
}

// answerWS reads in the background, as a live client does, so the hub's pings
// get their pong and the connection keeps its slot.
func answerWS(conn *websocket.Conn) {
	go func() {
		for {
			if _, _, err := conn.ReadMessage(); err != nil {
				return
			}
		}
	}()
}

// pingWS sends one ping and returns the type of the reply.
func pingWS(t *testing.T, conn *websocket.Conn) (string, map[string]any) {
	t.Helper()
	if err := conn.WriteJSON(map[string]any{"type": "ping"}); err != nil {
		t.Fatalf("write ping: %v", err)
	}
	var reply map[string]any
	if err := conn.ReadJSON(&reply); err != nil {
		t.Fatalf("read reply: %v", err)
	}
	kind, _ := reply["type"].(string)
	payload, _ := reply["payload"].(map[string]any)
	return kind, payload
}

// TestRateLimitPolicy_WSConnectionLimit asserts that the hub refuses the 4th
// connection with 429 when AUTH_WS_MAX_CONNECTIONS_PER_USER is 3.
func TestRateLimitPolicy_WSConnectionLimit(t *testing.T) {
	server, token := newLimitedHub(t, "3", "30", "ws-user-1")

	for i := range 3 {
		conn, status := dialWS(t, server, token)
		if status != http.StatusSwitchingProtocols {
			t.Fatalf("connection %d status = %d, want 101", i+1, status)
		}
		answerWS(conn)
	}
	if _, status := dialWS(t, server, token); status != http.StatusTooManyRequests {
		t.Errorf("4th connection status = %d, want 429", status)
	}
}

// TestRateLimitPolicy_WSConnectionLimitFromEnv asserts a different
// AUTH_WS_MAX_CONNECTIONS_PER_USER value reaches the hub.
func TestRateLimitPolicy_WSConnectionLimitFromEnv(t *testing.T) {
	server, token := newLimitedHub(t, "1", "30", "ws-user-2")

	conn, status := dialWS(t, server, token)
	if status != http.StatusSwitchingProtocols {
		t.Fatalf("first connection status = %d, want 101", status)
	}
	answerWS(conn)
	if _, status := dialWS(t, server, token); status != http.StatusTooManyRequests {
		t.Errorf("second connection status = %d, want 429 when the limit is 1", status)
	}
}

// TestRateLimitPolicy_WSCloseConnection asserts that closing a connection
// frees its slot.
func TestRateLimitPolicy_WSCloseConnection(t *testing.T) {
	server, token := newLimitedHub(t, "1", "30", "ws-user-3")

	conn, status := dialWS(t, server, token)
	if status != http.StatusSwitchingProtocols {
		t.Fatalf("first connection status = %d, want 101", status)
	}
	_ = conn.Close()

	// The hub frees the slot when its read loop sees the close.
	deadline := time.Now().Add(2 * time.Second)
	for {
		if _, status = dialWS(t, server, token); status == http.StatusSwitchingProtocols {
			return
		}
		if time.Now().After(deadline) {
			t.Fatalf("connection after close status = %d, want 101", status)
		}
		time.Sleep(20 * time.Millisecond)
	}
}

// TestRateLimitPolicy_WSMessageLimit asserts that the hub answers RATE_LIMITED
// after AUTH_WS_MAX_MESSAGES_PER_MIN messages in a minute.
func TestRateLimitPolicy_WSMessageLimit(t *testing.T) {
	const limit = 5
	server, token := newLimitedHub(t, "3", strconv.Itoa(limit), "msg-user-1")
	conn, status := dialWS(t, server, token)
	if status != http.StatusSwitchingProtocols {
		t.Fatalf("connection status = %d, want 101", status)
	}

	for i := range limit {
		if kind, _ := pingWS(t, conn); kind != "pong" {
			t.Fatalf("message %d reply = %q, want pong", i+1, kind)
		}
	}
	kind, payload := pingWS(t, conn)
	if kind != "error" || payload["code"] != "RATE_LIMITED" {
		t.Errorf("message %d reply = %q %v, want RATE_LIMITED error", limit+1, kind, payload)
	}
}

// TestRateLimitPolicy_WSDefaults asserts the hub keeps 3 connections and 30
// messages a minute when the variables are not set.
func TestRateLimitPolicy_WSDefaults(t *testing.T) {
	server, token := newLimitedHub(t, "", "", "default-user")
	conn, _ := dialWS(t, server, token)
	for i := range 30 {
		if kind, _ := pingWS(t, conn); kind != "pong" {
			t.Fatalf("message %d reply = %q, want pong", i+1, kind)
		}
	}
	if kind, payload := pingWS(t, conn); kind != "error" || payload["code"] != "RATE_LIMITED" {
		t.Errorf("31st message reply = %q %v, want RATE_LIMITED error", kind, payload)
	}
	answerWS(conn)
	for range 2 {
		sibling, _ := dialWS(t, server, token)
		answerWS(sibling)
	}
	if _, status := dialWS(t, server, token); status != http.StatusTooManyRequests {
		t.Errorf("4th connection status = %d, want 429", status)
	}
}

// TestRateLimitPolicy_LimitByIPOnlyChecksIP asserts that LimitByIP does not
// enforce per-user limits even when a principal is present in context.
func TestRateLimitPolicy_LimitByIPOnlyChecksIP(t *testing.T) {
	const ipLimit = 2
	const userLimit = 1 // would block after 1 if enforced
	rl := middleware.NewRateLimitMiddleware(ipLimit, userLimit)
	handler := rl.LimitByIP(rateOKHandler)

	// With a principal injected, LimitByIP should still allow > userLimit requests
	// because it only checks IP, not the user budget.
	for i := range userLimit + 2 {
		req := httptest.NewRequest(http.MethodGet, "/ping", nil)
		req.RemoteAddr = "10.0.1.1:0"
		req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: "byip-user"}))
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		// All within ipLimit should succeed; user budget is irrelevant for LimitByIP.
		if i < ipLimit && rec.Code != http.StatusOK {
			t.Errorf("LimitByIP should not enforce user limit; got %d on req %d", rec.Code, i+1)
		}
	}
}

// TestRateLimitPolicy_LimitEnforcesUserAfterPrincipalSet asserts that Limit
// (used after auth sets the principal) does enforce per-user budgets.
func TestRateLimitPolicy_LimitEnforcesUserAfterPrincipalSet(t *testing.T) {
	const userLimit = 3
	rl := middleware.NewRateLimitMiddleware(1000, userLimit)
	handler := rl.Limit(rateOKHandler)

	// Simulate requests after auth has set the principal (correct wiring order).
	ok, limited := hitCount(t, handler, userLimit+2, "", "after-auth-user")
	if ok != userLimit {
		t.Errorf("expected %d ok before user cap, got %d", userLimit, ok)
	}
	if limited != 2 {
		t.Errorf("expected 2 limited after user cap, got %d", limited)
	}
}

// TestRateLimitPolicy_ResponseShape asserts 429 response contains JSON error envelope.
// Uses Limit (user-only post-auth limiter) with a principal injected.
func TestRateLimitPolicy_ResponseShape(t *testing.T) {
	const limit = 1
	rl := middleware.NewRateLimitMiddleware(1000, limit)
	handler := rl.Limit(rateOKHandler)

	// First request consumed; second is rate-limited.
	for i := range 2 {
		req := httptest.NewRequest(http.MethodGet, "/ping", nil)
		req.RemoteAddr = "1.2.3.4:0"
		req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: "shape-user"}))
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if i == 1 {
			if rec.Code != http.StatusTooManyRequests {
				t.Fatalf("expected 429, got %d", rec.Code)
			}
			ct := rec.Header().Get(httpconst.HeaderContentType)
			if ct != httpconst.ContentTypeApplicationJSON {
				t.Errorf("expected JSON content-type on 429, got %q", ct)
			}
		}
	}
}
