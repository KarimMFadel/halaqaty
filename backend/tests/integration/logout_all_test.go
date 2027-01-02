//go:build integration

package integration

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

const confirmed = `{"confirm":true}`

// waysIn are the three paths that open a session, with a body for each.
var waysIn = map[string]string{"sessions": `{}`, "register": `{"display_name":"Maryam"}`, "reactivation": confirmed}

// state is everything about the person that a refused sign-in must not change.
func (a *resetAPI) state(t *testing.T) string {
	t.Helper()
	var state string
	if err := a.Pool.QueryRow(context.Background(), `
		SELECT jsonb_build_array(
			(SELECT jsonb_agg(u ORDER BY id) FROM users u),
			(SELECT jsonb_agg(s ORDER BY session_id) FROM user_sessions s),
			(SELECT jsonb_agg(d ORDER BY token) FROM device_tokens d))::text`).Scan(&state); err != nil {
		t.Fatal(err)
	}
	return state
}

func (a *resetAPI) openSessions(t *testing.T, userID string) int {
	t.Helper()
	var count int
	if err := a.Pool.QueryRow(context.Background(), `SELECT count(*) FROM user_sessions WHERE user_id = $1::uuid AND revoked_at IS NULL`, userID).Scan(&count); err != nil {
		t.Fatal(err)
	}
	return count
}

func (a *resetAPI) closeWaitingForErasure() {
	a.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '1 day', erase_after = NOW() + INTERVAL '1 day' WHERE id = $1::uuid`, a.person)
}

func expectAnswer(t *testing.T, got *httptest.ResponseRecorder, status int, code string) {
	t.Helper()
	if got.Code != status || !strings.Contains(got.Body.String(), code) {
		t.Fatalf("answer = %d %s, want %d %s", got.Code, got.Body, status, code)
	}
}

// F-025: the time of the sign-in counts, not the time its token was refreshed,
// and so does the way the person signed in by.
func TestSignIn_RefusedWithNothingWritten(t *testing.T) {
	reset := time.Now().Add(-10 * time.Minute)
	for _, tc := range []struct {
		name, idToken string
		firebase      resetFirebase
		status        int
		code          string
	}{
		{"refreshed token of an ended sign-in", idTokenRefreshed, resetFirebase{reset: reset, validAfter: reset}, 401, httpconst.ErrorCodeUnauthorized},
		{"way no longer connected", idTokenAfterReset, resetFirebase{reset: reset, provider: "google.com"}, 401, httpconst.ErrorCodeUnauthorized},
		{"Google email changed", idTokenAfterReset, resetFirebase{reset: reset, provider: "google.com", googleEmail: "other@example.com"}, 403, httpconst.ErrorCodeGoogleEmailChanged},
	} {
		for path, body := range waysIn {
			t.Run(tc.name+" "+path, func(t *testing.T) {
				firebase := tc.firebase
				a := newResetAPI(t, &firebase)
				if path == "reactivation" {
					a.closeWaitingForErasure()
				}
				before := a.state(t)
				expectAnswer(t, a.post(path, body, tc.idToken, ""), tc.status, tc.code)
				if after := a.state(t); after != before {
					t.Errorf("the refused sign-in changed the data\nbefore: %s\nafter: %s", before, after)
				}
			})
		}
	}
}

func TestSignIn_GoogleEmailInOtherLetterCase(t *testing.T) {
	a := newResetAPI(t, &resetFirebase{reset: time.Now(), provider: "google.com", googleEmail: strings.ToUpper(resetEmail)})
	expectAnswer(t, a.post("sessions", `{}`, idTokenAfterReset, ""), http.StatusOK, "session_id")
}

// The account opens before the second check, so after a failure the person
// signs in as usual.
func TestRestore_SecondCheckFailsThenSignIn(t *testing.T) {
	firebase := &resetFirebase{reset: time.Now()}
	a := newResetAPI(t, firebase)
	a.Exec(`DELETE FROM user_sessions`)
	a.closeWaitingForErasure()
	firebase.onRead = func(read int) {
		firebase.readErr = nil
		if read == 2 {
			firebase.readErr = errors.New("firebase is down")
		}
	}
	expectAnswer(t, a.post("reactivation", confirmed, idTokenAfterReset, ""), http.StatusServiceUnavailable, httpconst.ErrorCodeServiceUnavailable)
	if got := a.openSessions(t, a.person); got != 0 {
		t.Errorf("open sessions after the failure = %d, want 0", got)
	}
	expectAnswer(t, a.post("sessions", `{}`, idTokenAfterReset, ""), http.StatusOK, "session_id")
}

// A sign-in passes its check, then the person signs out of all devices, and
// only then is its session stored.
func TestSignIn_StoredAfterLogoutAll(t *testing.T) {
	firebase := &resetFirebase{reset: time.Now()}
	a := newResetAPI(t, firebase)
	firebase.onRead = func(read int) {
		if read == 2 {
			firebase.validAfter = time.Now().Add(time.Second)
		}
	}
	expectAnswer(t, a.post("sessions", `{}`, idTokenAfterReset, ""), http.StatusUnauthorized, httpconst.ErrorCodeUnauthorized)
	if got := a.openSessions(t, a.person); got != 1 {
		t.Errorf("open sessions = %d, want only the older device", got)
	}
}

func TestLogoutAll_EndsEveryDeviceOfThePerson(t *testing.T) {
	a := newResetAPI(t, &resetFirebase{reset: time.Now().Add(-time.Minute)})
	other := a.User("Other")
	testsupport.DeviceSession(t, a.Pool, other)
	phone := testsupport.DeviceSession(t, a.Pool, a.person)
	a.Exec(`INSERT INTO device_tokens (user_id, token, platform) VALUES ($1::uuid, 'phone', 'android'), ($1::uuid, 'older', 'android'), ($2::uuid, 'other', 'android')`, a.person, other)

	expectAnswer(t, a.post("logout-all", confirmed, idTokenRefreshed, phone), http.StatusNoContent, "")

	if sessions, tokens := a.openSessions(t, a.person), a.pushTokens(t); sessions != 0 || tokens != 0 {
		t.Errorf("left open: %d sessions, %d push tokens; want none", sessions, tokens)
	}
	for _, device := range []string{phone, a.olderSession} {
		expectAnswer(t, a.post("logout", "", idTokenRefreshed, device), http.StatusUnauthorized, httpconst.ErrorCodeSessionRevoked)
	}
	// The old sign-in cannot open a new session either.
	expectAnswer(t, a.post("sessions", `{}`, idTokenRefreshed, ""), http.StatusUnauthorized, httpconst.ErrorCodeUnauthorized)
	var otherTokens int
	if err := a.Pool.QueryRow(context.Background(), `SELECT count(*) FROM device_tokens WHERE user_id = $1::uuid`, other).Scan(&otherTokens); err != nil {
		t.Fatal(err)
	}
	if a.openSessions(t, other) != 1 || otherTokens != 1 {
		t.Error("another person was signed out")
	}
	expectAnswer(t, a.post("sessions", `{}`, idTokenAfterReset, ""), http.StatusOK, "session_id")
}

// After a failure the same device sends the same request again.
func TestLogoutAll_RepeatAfterAFailure(t *testing.T) {
	failing := `CREATE FUNCTION fail_token_delete() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fail'; END $$;
		CREATE TRIGGER fail_token_delete BEFORE DELETE ON device_tokens FOR EACH ROW EXECUTE FUNCTION fail_token_delete()`
	for _, tc := range []struct {
		name        string
		breakIt     func(*resetAPI, *resetFirebase)
		repair      func(*resetAPI, *resetFirebase)
		signInsLeft bool
	}{
		{"Firebase", func(_ *resetAPI, f *resetFirebase) { f.endErr = errors.New("firebase is down") }, func(_ *resetAPI, f *resetFirebase) { f.endErr = nil }, true},
		{"database", func(a *resetAPI, _ *resetFirebase) { a.Exec(failing) }, func(a *resetAPI, _ *resetFirebase) { a.Exec(`DROP TRIGGER fail_token_delete ON device_tokens`) }, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			firebase := &resetFirebase{reset: time.Now().Add(-time.Minute)}
			a := newResetAPI(t, firebase)
			a.Exec(`INSERT INTO device_tokens (user_id, token, platform) VALUES ($1::uuid, 'older', 'android')`, a.person)

			tc.breakIt(a, firebase)
			expectAnswer(t, a.post("logout-all", confirmed, idTokenRefreshed, a.olderSession), http.StatusServiceUnavailable, httpconst.ErrorCodeServiceUnavailable)
			if a.openSessions(t, a.person) != 1 || a.pushTokens(t) != 1 {
				t.Error("the failed request ended only a part of our side")
			}
			if left := firebase.validAfter.IsZero(); left != tc.signInsLeft {
				t.Errorf("sign-ins left = %t, want %t", left, tc.signInsLeft)
			}

			tc.repair(a, firebase)
			expectAnswer(t, a.post("logout-all", confirmed, idTokenRefreshed, a.olderSession), http.StatusNoContent, "")
			if a.openSessions(t, a.person) != 0 || a.pushTokens(t) != 0 {
				t.Error("the repeat left a device")
			}
		})
	}
}

// Firebase counts whole seconds: a sign-in of the same second must end too.
func TestLogoutAll_EndsASignInOfTheSameSecond(t *testing.T) {
	a := newResetAPI(t, &resetFirebase{reset: time.Now()})
	thief := time.Now()
	a.firebase.signedIn = thief
	expectAnswer(t, a.post("sessions", `{}`, idTokenAfterReset, ""), http.StatusOK, "session_id")
	expectAnswer(t, a.post("logout-all", confirmed, idTokenAfterReset, a.olderSession), http.StatusNoContent, "")
	expectAnswer(t, a.post("sessions", `{}`, idTokenAfterReset, ""), http.StatusUnauthorized, httpconst.ErrorCodeUnauthorized)
}
