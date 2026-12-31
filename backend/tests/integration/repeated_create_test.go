//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// repeatEnv sends create requests with a retry key through the real handlers
// and a real database (ADR-048).
type repeatEnv struct {
	*circleRoleEnv
	sessionHandler http.Handler
}

func setupRepeatEnv(t *testing.T) *repeatEnv {
	t.Helper()
	env := setupCircleRoleEnv(t)
	service, err := sessions.NewServiceWithRoomKey(sessions.NewSessionRepository(env.pool), &integGateway{}, env.repo, []byte("integration-room-key"))
	if err != nil {
		t.Fatalf("create session service: %v", err)
	}
	return &repeatEnv{circleRoleEnv: env, sessionHandler: sessions.NewHandler(service)}
}

func (e *repeatEnv) postCircle(t *testing.T, user, key, body string) *httptest.ResponseRecorder {
	t.Helper()
	headers := map[string]string{
		httpconst.HeaderAuthorization: e.tokens[user],
		httpconst.HeaderSessionID:     e.sessions[user],
		httpconst.HeaderContentType:   httpconst.ContentTypeApplicationJSON,
	}
	if key != "" {
		headers[httpconst.HeaderIdempotencyKey] = key
	}
	return doJSONRequest(t, e.mux, http.MethodPost, "/circles", body, headers)
}

func (e *repeatEnv) postSession(user, key, circleID string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/api/v1/circles/"+circleID+"/sessions", strings.NewReader(`{}`))
	if key != "" {
		req.Header.Set(httpconst.HeaderIdempotencyKey, key)
	}
	req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: e.userIDs[user]}))
	rec := httptest.NewRecorder()
	e.sessionHandler.ServeHTTP(rec, req)
	return rec
}

func (e *repeatEnv) count(t *testing.T, query string, args ...any) int {
	t.Helper()
	var total int
	if err := e.pool.QueryRow(context.Background(), query, args...).Scan(&total); err != nil {
		t.Fatalf("count: %v", err)
	}
	return total
}

func (e *repeatEnv) exec(t *testing.T, query string, args ...any) {
	t.Helper()
	if _, err := e.pool.Exec(context.Background(), query, args...); err != nil {
		t.Fatalf("exec: %v", err)
	}
}

func createdID(t *testing.T, rec *httptest.ResponseRecorder) string {
	t.Helper()
	var body struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || rec.Code != http.StatusCreated || body.ID == "" {
		t.Fatalf("create answer = %d %s (%v), want 201 with an id", rec.Code, rec.Body.String(), err)
	}
	return body.ID
}

// wantRefusedKey also checks that a refusal says nothing about the item that
// the key made.
func wantRefusedKey(t *testing.T, rec *httptest.ResponseRecorder, madeID string) {
	t.Helper()
	if rec.Code != http.StatusConflict || !strings.Contains(rec.Body.String(), httpconst.ErrorCodeConflict) {
		t.Fatalf("answer = %d %s, want 409 conflict", rec.Code, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), madeID) || strings.Contains(rec.Body.String(), "HLQ-") {
		t.Fatalf("refusal reveals the item: %s", rec.Body.String())
	}
}

// sendTogether runs send from many goroutines at one moment.
func sendTogether(send func() *httptest.ResponseRecorder) []*httptest.ResponseRecorder {
	answers := make([]*httptest.ResponseRecorder, 6)
	start := make(chan struct{})
	var done sync.WaitGroup
	for i := range answers {
		done.Add(1)
		go func() {
			defer done.Done()
			<-start
			answers[i] = send()
		}()
	}
	close(start)
	done.Wait()
	return answers
}

func wantOneItem(t *testing.T, answers []*httptest.ResponseRecorder) {
	t.Helper()
	first := createdID(t, answers[0])
	for _, answer := range answers[1:] {
		if id := createdID(t, answer); id != first {
			t.Fatalf("answers name two items, %s and %s", first, id)
		}
	}
}

const ownedCircles = `SELECT COUNT(*) FROM circles WHERE teacher_id = $1::uuid`

func TestRepeatedCreate_CircleAtTheSameMomentMakesOne(t *testing.T) {
	env := setupRepeatEnv(t)
	body := fmt.Sprintf(`{"name":"Fajr","description":"d","backup_supervisor_user_id":%q}`, env.userIDs["backup_sup"])

	wantOneItem(t, sendTogether(func() *httptest.ResponseRecorder { return env.postCircle(t, "creator", "circle-key", body) }))

	if got := env.count(t, ownedCircles, env.userIDs["creator"]); got != 1 {
		t.Fatalf("circles = %d, want 1", got)
	}
	if got := env.count(t, `SELECT COUNT(*) FROM circle_members`); got != 2 {
		t.Fatalf("members = %d, want the creator and the supervisor", got)
	}
}

func TestRepeatedCreate_CircleAnswerIsTheSame(t *testing.T) {
	env := setupRepeatEnv(t)
	body := `{"name":"Fajr","rules":"r","is_private":true,"language":"both","join_policy":"approval"}`

	first := env.postCircle(t, "creator", "circle-key", body)
	createdID(t, first)
	again := env.postCircle(t, "creator", "circle-key", body)
	createdID(t, again)

	var want, got map[string]any
	if err := json.Unmarshal(first.Body.Bytes(), &want); err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(again.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	if fmt.Sprint(got) != fmt.Sprint(want) {
		t.Fatalf("repeated answer = %v, want %v", got, want)
	}
}

func TestRepeatedCreate_CircleWithoutKeyOrWithTwoKeysMakesTwo(t *testing.T) {
	env := setupRepeatEnv(t)
	for name, keys := range map[string][2]string{"no key": {"", ""}, "two keys": {"key-1", "key-2"}} {
		first := createdID(t, env.postCircle(t, "creator", keys[0], `{"name":"Fajr"}`))
		second := createdID(t, env.postCircle(t, "creator", keys[1], `{"name":"Fajr"}`))
		if first == second {
			t.Errorf("%s: both requests answered with circle %s", name, first)
		}
	}
}

func TestRepeatedCreate_CircleKeyBelongsToOnePersonAndOneContent(t *testing.T) {
	env := setupRepeatEnv(t)
	made := createdID(t, env.postCircle(t, "creator", "shared-key", `{"name":"Fajr"}`))

	if other := createdID(t, env.postCircle(t, "creator2", "shared-key", `{"name":"Fajr"}`)); other == made {
		t.Fatal("another person's key returned the first person's circle")
	}
	wantRefusedKey(t, env.postCircle(t, "creator", "shared-key", `{"name":"Asr"}`), made)
	if got := env.count(t, ownedCircles, env.userIDs["creator"]); got != 1 {
		t.Fatalf("circles = %d, want 1", got)
	}
}

func TestRepeatedCreate_CircleThatFilledTheLimitIsStillAnswered(t *testing.T) {
	env := setupRepeatEnv(t)
	for i := range 9 {
		createdID(t, env.postCircle(t, "creator", "", fmt.Sprintf(`{"name":"Circle %d"}`, i)))
	}
	tenth := createdID(t, env.postCircle(t, "creator", "tenth", `{"name":"Tenth"}`))
	if again := createdID(t, env.postCircle(t, "creator", "tenth", `{"name":"Tenth"}`)); again != tenth {
		t.Fatalf("repeated answer = %s, want %s", again, tenth)
	}

	// A refused request keeps nothing, so its key works once there is room.
	if rec := env.postCircle(t, "creator", "eleventh", `{"name":"Eleventh"}`); rec.Code != http.StatusConflict {
		t.Fatalf("circle over the limit = %d, want 409", rec.Code)
	}
	env.exec(t, `UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, tenth)
	createdID(t, env.postCircle(t, "creator", "eleventh", `{"name":"Eleventh"}`))
}

func TestRepeatedCreate_CircleNoLongerUsableIsNotReturned(t *testing.T) {
	env := setupRepeatEnv(t)
	for name, change := range map[string]string{
		"left":     `DELETE FROM circle_members WHERE circle_id = $1::uuid`,
		"archived": `UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`,
	} {
		made := createdID(t, env.postCircle(t, "creator", "key-"+name, `{"name":"Fajr"}`))
		env.exec(t, change, made)
		wantRefusedKey(t, env.postCircle(t, "creator", "key-"+name, `{"name":"Fajr"}`), made)
	}
}

func TestRepeatedCreate_RejectsAMalformedKey(t *testing.T) {
	env := setupRepeatEnv(t)
	circle := createdID(t, env.postCircle(t, "creator", "", `{"name":"Fajr"}`))
	for _, key := range []string{strings.Repeat("k", 129), " padded ", "\xff"} {
		for name, rec := range map[string]*httptest.ResponseRecorder{
			"circle":  env.postCircle(t, "creator", key, `{"name":"Fajr"}`),
			"session": env.postSession("creator", key, circle),
		} {
			if rec.Code != http.StatusBadRequest || !strings.Contains(rec.Body.String(), httpconst.FieldIdempotencyKey) {
				t.Errorf("%s with key %q = %d %s, want 400 naming the key", name, key, rec.Code, rec.Body.String())
			}
		}
	}
}

func TestRepeatedCreate_SessionAtTheSameMomentMakesOne(t *testing.T) {
	env := setupRepeatEnv(t)
	circle := createdID(t, env.postCircle(t, "creator", "", `{"name":"Fajr"}`))

	wantOneItem(t, sendTogether(func() *httptest.ResponseRecorder { return env.postSession("creator", "session-key", circle) }))

	if got := env.count(t, `SELECT COUNT(*) FROM sessions`); got != 1 {
		t.Fatalf("sessions = %d, want 1", got)
	}
}

func TestRepeatedCreate_SessionWithoutKeyOrWithTwoKeysMakesTwo(t *testing.T) {
	env := setupRepeatEnv(t)
	circle := createdID(t, env.postCircle(t, "creator", "", `{"name":"Fajr"}`))
	for name, keys := range map[string][2]string{"no key": {"", ""}, "two keys": {"key-1", "key-2"}} {
		first := createdID(t, env.postSession("creator", keys[0], circle))
		second := createdID(t, env.postSession("creator", keys[1], circle))
		if first == second {
			t.Errorf("%s: both requests answered with session %s", name, first)
		}
	}
}

func TestRepeatedCreate_SessionKeyBelongsToOnePersonAndOneCircle(t *testing.T) {
	env := setupRepeatEnv(t)
	circle := createdID(t, env.postCircle(t, "creator", "circle-key", fmt.Sprintf(`{"name":"Fajr","backup_supervisor_user_id":%q}`, env.userIDs["backup_sup"])))
	other := createdID(t, env.postCircle(t, "creator", "", `{"name":"Asr"}`))
	made := createdID(t, env.postSession("creator", "shared-key", circle))

	if second := createdID(t, env.postSession("backup_sup", "shared-key", circle)); second == made {
		t.Fatal("another person's key returned the first person's session")
	}
	wantRefusedKey(t, env.postSession("creator", "shared-key", other), made)
	wantRefusedKey(t, env.postSession("creator", "circle-key", circle), circle)
	if rec := env.postSession("outsider", "shared-key", circle); rec.Code != http.StatusForbidden {
		t.Fatalf("outsider = %d, want 403", rec.Code)
	}
}

func TestRepeatedCreate_SessionNoLongerUsableIsNotReturned(t *testing.T) {
	env := setupRepeatEnv(t)
	circle := createdID(t, env.postCircle(t, "creator", "", `{"name":"Fajr"}`))
	made := createdID(t, env.postSession("creator", "session-key", circle))

	env.exec(t, `UPDATE sessions SET status = 'ended', actual_start = NOW(), actual_end = NOW(), end_reason = 'manual', media_room_ref = 'room' WHERE id = $1::uuid`, made)
	wantRefusedKey(t, env.postSession("creator", "session-key", circle), made)

	env.exec(t, `UPDATE circle_members SET role = 'student' WHERE circle_id = $1::uuid`, circle)
	if rec := env.postSession("creator", "session-key", circle); rec.Code != http.StatusForbidden {
		t.Fatalf("creator who is now a student = %d, want 403", rec.Code)
	}
}
