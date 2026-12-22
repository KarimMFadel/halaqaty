//go:build contract

package contract

import (
	"context"
	"fmt"
	"net/http"
	"testing"
)

// F-020 T016: finishing a round, the version reset now compares, the round a
// reorder names, and the next prepared round that only managers see.

func (e *rqcEnv) prepareNext(t *testing.T, sessionID string) map[string]any {
	t.Helper()
	body := fmt.Sprintf(`{"round_type":"test","surah_id":2,"from_ayah":1,"to_ayah":3,"grading_required":false,"student_order":[%q,%q]}`,
		e.students[1], e.students[0])
	rec := e.req(t, e.teacherID, http.MethodPost, "/api/v1/sessions/"+sessionID+"/queue/rounds", body, "")
	if rec.Code != http.StatusCreated {
		t.Fatalf("prepare next round: got %d body=%s", rec.Code, rec.Body.String())
	}
	return rqcDecode(t, rec)
}

func (e *rqcEnv) queueAs(t *testing.T, actorID, sessionID string) map[string]any {
	t.Helper()
	rec := e.req(t, actorID, http.MethodGet, "/api/v1/sessions/"+sessionID+"/queue", "", "")
	if rec.Code != http.StatusOK {
		t.Fatalf("get queue: got %d body=%s", rec.Code, rec.Body.String())
	}
	return rqcDecode(t, rec)
}

func TestRecitationQueueFinish(t *testing.T) {
	env := setupRqcEnv(t)
	finishPath := func(sessionID, roundID string) string {
		return "/api/v1/sessions/" + sessionID + "/queue/rounds/" + roundID + "/finish"
	}
	finish := func(t *testing.T, actorID, sessionID, roundID string, version float64, key string) (int, map[string]any) {
		t.Helper()
		rec := env.req(t, actorID, http.MethodPost, finishPath(sessionID, roundID), fmt.Sprintf(`{"expected_version":%d}`, int(version)), key)
		if rec.Code == http.StatusOK {
			return rec.Code, rqcDecode(t, rec)
		}
		if envl := rqcDecodeError(t, rec); envl.Error.Code == "" {
			t.Fatalf("error %d must carry the standard envelope: %s", rec.Code, rec.Body.String())
		}
		return rec.Code, nil
	}

	t.Run("finishing the only round closes open turns and returns it", func(t *testing.T) {
		sessionID, state := env.liveRound(t)
		roundID := rqcStr(t, state, "round_id")
		code, finished := finish(t, env.teacherID, sessionID, roundID, rqcNum(t, state, "version"), "")
		if code != http.StatusOK {
			t.Fatalf("finish: got %d want 200", code)
		}
		rqcAssertQueueState(t, finished)
		if rqcStr(t, finished, "round_id") != roundID || rqcStr(t, finished, "lifecycle") != "finalized" {
			t.Fatalf("finish returned %s %s, want the finalized round %s", rqcStr(t, finished, "round_id"), rqcStr(t, finished, "lifecycle"), roundID)
		}
		for _, entry := range rqcAssertEntries(t, finished, "skipped", 3) {
			if entry["skipped_by_finish"] != true {
				t.Fatalf("entry closed by the finish lacks skipped_by_finish: %v", entry)
			}
		}
		if _, ok := finished["next_prepared_round"]; ok {
			t.Fatalf("a finalized round names no next round: %v", finished["next_prepared_round"])
		}
	})

	t.Run("finishing starts the prepared round, which only managers saw coming", func(t *testing.T) {
		sessionID, state := env.liveRound(t)
		prepared := env.prepareNext(t, sessionID)
		teacherView := env.queueAs(t, env.teacherID, sessionID)
		next, ok := teacherView["next_prepared_round"].(map[string]any)
		if !ok || rqcStr(t, next, "round_id") != rqcStr(t, prepared, "round_id") {
			t.Fatalf("teacher view next_prepared_round = %v, want round %s", teacherView["next_prepared_round"], rqcStr(t, prepared, "round_id"))
		}
		for _, field := range []string{"round_number", "round_type", "version", "surah_id", "surah_name_arabic", "surah_name_transliterated", "from_ayah", "to_ayah", "grading_required", "preorder"} {
			if _, ok := next[field]; !ok {
				t.Errorf("next_prepared_round missing %q", field)
			}
		}
		if preorder := rqcObjects(t, next, "preorder"); len(preorder) != 2 || rqcStr(t, preorder[0], "student_id") != env.students[1] {
			t.Fatalf("next_prepared_round preorder = %v, want students[1] first", preorder)
		}
		if _, ok := env.queueAs(t, env.students[0], sessionID)["next_prepared_round"]; ok {
			t.Fatal("a student must not see the next prepared round")
		}

		code, current := finish(t, env.superID, sessionID, rqcStr(t, state, "round_id"), rqcNum(t, teacherView, "version"), "")
		if code != http.StatusOK {
			t.Fatalf("finish: got %d want 200", code)
		}
		if rqcStr(t, current, "round_id") != rqcStr(t, prepared, "round_id") || rqcStr(t, current, "lifecycle") != "active" {
			t.Fatalf("finish returned %s %s, want the started round", rqcStr(t, current, "round_id"), rqcStr(t, current, "lifecycle"))
		}
	})

	t.Run("refusals change nothing", func(t *testing.T) {
		sessionID, state := env.liveRound(t)
		roundID, version := rqcStr(t, state, "round_id"), rqcNum(t, state, "version")
		otherSession, _ := env.liveRound(t)

		if code, _ := finish(t, env.students[0], sessionID, roundID, version, ""); code != http.StatusForbidden {
			t.Fatalf("student finish: got %d want 403", code)
		}
		if code, _ := finish(t, env.teacherID, otherSession, roundID, version, ""); code != http.StatusNotFound {
			t.Fatalf("finish through another session: got %d want 404", code)
		}
		if code, _ := finish(t, env.teacherID, sessionID, roundID, version+1, ""); code != http.StatusConflict {
			t.Fatalf("stale finish: got %d want 409", code)
		}
		if got := env.queueAs(t, env.teacherID, sessionID); rqcStr(t, got, "lifecycle") != "active" || rqcNum(t, got, "version") != version {
			t.Fatalf("a refused finish changed the round: %s v%v", rqcStr(t, got, "lifecycle"), rqcNum(t, got, "version"))
		}
		if code, _ := finish(t, env.teacherID, sessionID, roundID, version, ""); code != http.StatusOK {
			t.Fatalf("finish: got %d want 200", code)
		}
		if code, _ := finish(t, env.teacherID, sessionID, roundID, version+1, ""); code != http.StatusConflict {
			t.Fatalf("finishing a finalized round: got %d want 409", code)
		}
	})

	t.Run("finishing in an ended session is refused", func(t *testing.T) {
		sessionID, state := env.liveRound(t)
		if _, err := env.pool.Exec(context.Background(), `UPDATE sessions SET status = 'ended', actual_end = NOW(), end_reason = 'manual' WHERE id = $1::uuid`, sessionID); err != nil {
			t.Fatalf("end session: %v", err)
		}
		if code, _ := finish(t, env.teacherID, sessionID, rqcStr(t, state, "round_id"), rqcNum(t, state, "version"), ""); code != http.StatusConflict {
			t.Fatalf("finish after the session ended: got %d want 409", code)
		}
	})

	t.Run("a repeated key answers with the current round and cannot finish another", func(t *testing.T) {
		sessionID, state := env.liveRound(t)
		roundID, version := rqcStr(t, state, "round_id"), rqcNum(t, state, "version")
		prepared := env.prepareNext(t, sessionID)
		version = rqcNum(t, env.queueAs(t, env.teacherID, sessionID), "version")

		code, first := finish(t, env.teacherID, sessionID, roundID, version, "finish-key-1")
		if code != http.StatusOK {
			t.Fatalf("finish: got %d want 200", code)
		}
		code, again := finish(t, env.teacherID, sessionID, roundID, version, "finish-key-1")
		if code != http.StatusOK || rqcStr(t, again, "round_id") != rqcStr(t, first, "round_id") {
			t.Fatalf("replay: got %d round %v, want 200 and round %s", code, again["round_id"], rqcStr(t, first, "round_id"))
		}
		if got := rqcStr(t, again, "round_id"); got != rqcStr(t, prepared, "round_id") {
			t.Fatalf("replay round = %s, want the started round", got)
		}
		code, _ = finish(t, env.teacherID, sessionID, rqcStr(t, prepared, "round_id"), rqcNum(t, again, "version"), "finish-key-1")
		if code != http.StatusConflict {
			t.Fatalf("same key for another round: got %d want 409", code)
		}
		if got := env.queueAs(t, env.teacherID, sessionID); rqcStr(t, got, "lifecycle") != "active" {
			t.Fatalf("the key reused for another round finished it: %s", rqcStr(t, got, "lifecycle"))
		}
	})

	t.Run("reset with a stale version is refused", func(t *testing.T) {
		sessionID, state := env.liveRound(t)
		body := fmt.Sprintf(`{"round_type":"test","surah_id":2,"from_ayah":1,"to_ayah":3,"grading_required":false,"expected_version":%d}`, int(rqcNum(t, state, "version"))+1)
		rec := env.req(t, env.teacherID, http.MethodPost, "/api/v1/sessions/"+sessionID+"/queue/reset", body, "")
		if rec.Code != http.StatusConflict {
			t.Fatalf("stale reset: got %d want 409 body=%s", rec.Code, rec.Body.String())
		}
		if got := env.queueAs(t, env.teacherID, sessionID); rqcStr(t, got, "round_id") != rqcStr(t, state, "round_id") || rqcStr(t, got, "lifecycle") != "active" {
			t.Fatalf("a stale reset changed the round: %v", got["round_id"])
		}
	})

	t.Run("a reorder that names a round other than the next one is refused", func(t *testing.T) {
		sessionID, state := env.liveRound(t)
		prepared := env.prepareNext(t, sessionID)
		reorder := func(roundID string) int {
			body := fmt.Sprintf(`{"ordered_ids":[%q,%q],"round_id":%q,"expected_version":%d}`,
				env.students[0], env.students[1], roundID, int(rqcNum(t, prepared, "version")))
			return env.req(t, env.teacherID, http.MethodPut, "/api/v1/sessions/"+sessionID+"/queue/order", body, "").Code
		}
		if code := reorder(rqcStr(t, state, "round_id")); code != http.StatusConflict {
			t.Fatalf("reorder naming the active round: got %d want 409", code)
		}
		if code := reorder(rqcStr(t, prepared, "round_id")); code != http.StatusOK {
			t.Fatalf("reorder naming the next round: got %d want 200", code)
		}
	})
}
