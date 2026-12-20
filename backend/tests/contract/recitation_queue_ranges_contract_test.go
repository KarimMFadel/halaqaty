//go:build contract

package contract

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// Contract tests for recitation ranges across Surahs (ADR-033).

var rangeEndKeys = []string{"to_surah_id", "to_surah_name_arabic", "to_surah_name_transliterated"}

func roundBody(quranRange string) string {
	return `{"round_type":"revision","grading_required":true,` + quranRange + `}`
}

func assertRangeFields(t *testing.T, state map[string]any, want map[string]any) {
	t.Helper()
	for key, value := range want {
		if state[key] != value {
			t.Errorf("%s = %v, want %v", key, state[key], value)
		}
	}
	for _, key := range rangeEndKeys {
		if _, wanted := want[key]; wanted {
			continue
		}
		if got, present := state[key]; present {
			t.Errorf("%s = %v, want it absent for a range in one Surah", key, got)
		}
	}
}

func TestRecitationRange_QueueStateNamesBothEnds(t *testing.T) {
	env := setupRqcEnv(t)
	rounds := "/api/v1/sessions/" + env.newSession(t, false) + "/queue/rounds"
	for _, tc := range []struct {
		name, quranRange string
		want             map[string]any
	}{
		{"one Surah", `"surah_id":78,"from_ayah":1,"to_ayah":40`, map[string]any{
			"surah_id": 78.0, "surah_name_arabic": "النبأ", "surah_name_transliterated": "An-Naba", "from_ayah": 1.0, "to_ayah": 40.0}},
		{"same Surah sent twice", `"surah_id":78,"from_ayah":1,"to_surah_id":78,"to_ayah":40`, map[string]any{
			"surah_id": 78.0, "from_ayah": 1.0, "to_ayah": 40.0}},
		{"Juz Amma", `"surah_id":78,"from_ayah":1,"to_surah_id":114,"to_ayah":6`, map[string]any{
			"surah_id": 78.0, "surah_name_arabic": "النبأ", "surah_name_transliterated": "An-Naba", "from_ayah": 1.0,
			"to_surah_id": 114.0, "to_surah_name_arabic": "الناس", "to_surah_name_transliterated": "An-Nas", "to_ayah": 6.0}},
		{"end Ayah below the start Ayah", `"surah_id":78,"from_ayah":30,"to_surah_id":79,"to_ayah":20`, map[string]any{
			"surah_id": 78.0, "from_ayah": 30.0, "to_surah_id": 79.0, "to_surah_name_arabic": "النازعات", "to_surah_name_transliterated": "An-Naziat", "to_ayah": 20.0}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rec := env.req(t, env.teacherID, http.MethodPost, rounds, roundBody(tc.quranRange), "")
			if rec.Code != http.StatusCreated {
				t.Fatalf("create round: got %d want 201 body=%s", rec.Code, rec.Body.String())
			}
			assertRangeFields(t, rqcDecode(t, rec), tc.want)
		})
	}
}

func TestRecitationRange_ResetAcceptsRangeAcrossSurahs(t *testing.T) {
	env := setupRqcEnv(t)
	sessionID, state := env.liveRound(t)
	body := fmt.Sprintf(`{"round_type":"revision","grading_required":true,"surah_id":78,"from_ayah":1,"to_surah_id":114,"to_ayah":6,"expected_version":%d}`,
		int(rqcNum(t, state, "version")))
	rec := env.req(t, env.teacherID, http.MethodPost, "/api/v1/sessions/"+sessionID+"/queue/reset", body, "")
	if rec.Code != http.StatusCreated {
		t.Fatalf("reset: got %d want 201 body=%s", rec.Code, rec.Body.String())
	}
	assertRangeFields(t, rqcDecode(t, rec), map[string]any{"surah_id": 78.0, "to_surah_id": 114.0, "to_ayah": 6.0,
		"to_surah_name_arabic": "الناس", "to_surah_name_transliterated": "An-Nas"})
}

// invalidRanges are refused both for a round and for a recited range.
var invalidRanges = []struct{ name, quranRange string }{
	{"start beyond its Surah", `"surah_id":78,"from_ayah":41,"to_surah_id":79,"to_ayah":5`},
	{"end beyond its Surah", `"surah_id":78,"from_ayah":1,"to_surah_id":114,"to_ayah":7`},
	{"end valid only in the start Surah", `"surah_id":2,"from_ayah":1,"to_surah_id":3,"to_ayah":286`},
	{"end Ayah zero", `"surah_id":78,"from_ayah":1,"to_surah_id":79,"to_ayah":0`},
	{"end Surah before the start", `"surah_id":79,"from_ayah":1,"to_surah_id":78,"to_ayah":5`},
	{"end Surah zero", `"surah_id":79,"from_ayah":1,"to_surah_id":0,"to_ayah":5`},
	{"end Surah above 114", `"surah_id":79,"from_ayah":1,"to_surah_id":115,"to_ayah":1`},
	{"end before the start in one Surah", `"surah_id":78,"from_ayah":5,"to_ayah":4`},
	{"missing start Surah", `"from_ayah":1,"to_ayah":4`},
}

func assertInvalidRange(t *testing.T, rec *httptest.ResponseRecorder, field string) {
	t.Helper()
	if rec.Code != http.StatusUnprocessableEntity {
		t.Fatalf("got %d want 422 body=%s", rec.Code, rec.Body.String())
	}
	body := rqcDecodeError(t, rec).Error
	if _, ok := body.Fields[field]; body.Code != httpconst.ErrorCodeQueueInvalidRange || !ok {
		t.Fatalf("error %+v, want %s on %s", body, httpconst.ErrorCodeQueueInvalidRange, field)
	}
}

func TestRecitationRange_InvalidRoundSavesNothing(t *testing.T) {
	env := setupRqcEnv(t)
	sessionID := env.newSession(t, false)
	for _, tc := range invalidRanges {
		t.Run(tc.name, func(t *testing.T) {
			assertInvalidRange(t, env.req(t, env.teacherID, http.MethodPost, "/api/v1/sessions/"+sessionID+"/queue/rounds", roundBody(tc.quranRange), ""), httpconst.FieldSurahID)
		})
	}
	if got := env.count(t, `SELECT COUNT(*) FROM recitation_queue WHERE session_id = $1::uuid`, sessionID); got != 0 {
		t.Fatalf("%d rounds saved, want none", got)
	}
}

func (e *rqcEnv) count(t *testing.T, query, id string) int {
	t.Helper()
	var n int
	if err := e.pool.QueryRow(context.Background(), query, id).Scan(&n); err != nil {
		t.Fatal(err)
	}
	return n
}

func TestRecitationRange_RepeatedRequestComparesTheEnd(t *testing.T) {
	env := setupRqcEnv(t)
	rounds := "/api/v1/sessions/" + env.newSession(t, false) + "/queue/rounds"
	const (
		otherEnd   = `"surah_id":78,"from_ayah":1,"to_surah_id":109,"to_ayah":6`
		long       = `"surah_id":78,"from_ayah":1,"to_surah_id":114,"to_ayah":6`
		short      = `"surah_id":78,"from_ayah":1,"to_ayah":6`
		shortTwice = `"surah_id":78,"from_ayah":1,"to_surah_id":78,"to_ayah":6`
	)
	for i, tc := range []struct {
		name, first, second string
		want                int
	}{
		{"same long range", long, long, http.StatusOK},
		{"another end Surah", long, otherEnd, http.StatusConflict},
		{"end Surah dropped", long, short, http.StatusConflict},
		{"end Surah added", short, long, http.StatusConflict},
		{"same one-Surah range", short, short, http.StatusOK},
		{"one-Surah range written twice", short, shortTwice, http.StatusOK},
	} {
		t.Run(tc.name, func(t *testing.T) {
			key := fmt.Sprintf("range-replay-%d", i)
			if rec := env.req(t, env.teacherID, http.MethodPost, rounds, roundBody(tc.first), key); rec.Code != http.StatusCreated {
				t.Fatalf("first request: got %d want 201 body=%s", rec.Code, rec.Body.String())
			}
			if rec := env.req(t, env.teacherID, http.MethodPost, rounds, roundBody(tc.second), key); rec.Code != tc.want {
				t.Fatalf("repeated request: got %d want %d body=%s", rec.Code, tc.want, rec.Body.String())
			}
		})
	}
}

// startJuzAmmaTurn returns a reciting entry of a Juz Amma round.
func startJuzAmmaTurn(t *testing.T, env *rqcEnv) (sessionID string, entry map[string]any, version int) {
	t.Helper()
	sessionID, entry, version = selectAndStartFirstEntry(t, env)
	if _, err := env.pool.Exec(context.Background(),
		`UPDATE recitation_queue SET surah_id = 78, from_ayah = 1, to_surah_id = 114, to_ayah = 6 WHERE session_id = $1::uuid`, sessionID); err != nil {
		t.Fatal(err)
	}
	return sessionID, entry, version
}

// recordedRange reads the only progress row of an entry as "surah:ayah-surah:ayah name".
func (e *rqcEnv) recordedRange(t *testing.T, entryID string) string {
	t.Helper()
	var got string
	if err := e.pool.QueryRow(context.Background(), `
		SELECT string_agg(format('%s:%s-%s:%s %s', surah_id, from_ayah, COALESCE(to_surah_id::text, 'null'), to_ayah, surah_name), ' | ')
		FROM memorization_progress WHERE queue_entry_id = $1::uuid`, entryID).Scan(&got); err != nil {
		t.Fatal(err)
	}
	return got
}

func TestRecitationRange_RecitedRangeSurvivesGradeCorrection(t *testing.T) {
	for _, tc := range []struct{ name, recited, want string }{
		{"round's range when omitted", "", "78:1-114:6 An-Naba"},
		{"stopped early in another Surah", `,"recited_range":{"surah_id":78,"from_ayah":1,"to_surah_id":79,"to_ayah":20}`, "78:1-79:20 An-Naba"},
		{"stopped in the first Surah", `,"recited_range":{"surah_id":78,"from_ayah":1,"to_ayah":30}`, "78:1-null:30 An-Naba"},
		{"same Surah sent twice", `,"recited_range":{"surah_id":80,"from_ayah":2,"to_surah_id":80,"to_ayah":9}`, "80:2-null:9 Abasa"},
		{"longer than the round", `,"recited_range":{"surah_id":77,"from_ayah":10,"to_surah_id":114,"to_ayah":6}`, "77:10-114:6 Al-Mursalat"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			env := setupRqcEnv(t)
			sessionID, entry, version := startJuzAmmaTurn(t, env)
			entryID := rqcStr(t, entry, "id")
			state := completeEntry(t, env, sessionID, entry, version,
				fmt.Sprintf(`{"status":"completed","grade":"good","expected_entry_version":%d%s}`, version, tc.recited))
			if got := env.recordedRange(t, entryID); got != tc.want {
				t.Fatalf("recorded range = %s, want %s", got, tc.want)
			}
			assertRangeFields(t, state, map[string]any{"surah_id": 78.0, "from_ayah": 1.0, "to_surah_id": 114.0, "to_ayah": 6.0,
				"to_surah_name_arabic": "الناس", "to_surah_name_transliterated": "An-Nas"})

			rec := env.req(t, env.teacherID, http.MethodPost, "/api/v1/sessions/"+sessionID+"/queue/entries/"+entryID+"/grade",
				fmt.Sprintf(`{"grade":"repeat","notes":"again","expected_entry_version":%d}`, int(rqcEntryVersion(t, state, entryID))), "")
			if rec.Code != http.StatusOK {
				t.Fatalf("correct: got %d want 200 body=%s", rec.Code, rec.Body.String())
			}
			if got := env.recordedRange(t, entryID); got != tc.want {
				t.Fatalf("range after grade correction = %s, want %s", got, tc.want)
			}
			if got := env.count(t, `SELECT COUNT(*) FROM memorization_progress WHERE queue_entry_id = $1::uuid AND grade = 'repeat' AND notes = 'again'`, entryID); got != 1 {
				t.Fatal("grade correction did not reach the progress row")
			}
		})
	}
}

func TestRecitationRange_InvalidRecitedRangeSavesNothing(t *testing.T) {
	env := setupRqcEnv(t)
	sessionID, entry, version := startJuzAmmaTurn(t, env)
	entryID := rqcStr(t, entry, "id")
	path := "/api/v1/sessions/" + sessionID + "/queue/entries/" + entryID
	for _, tc := range invalidRanges {
		t.Run(tc.name, func(t *testing.T) {
			body := fmt.Sprintf(`{"status":"completed","grade":"good","expected_entry_version":%d,"recited_range":{%s}}`, version, tc.quranRange)
			assertInvalidRange(t, env.req(t, env.teacherID, http.MethodPut, path+"/status", body, ""), httpconst.FieldRecitedRange)
		})
	}
	const recited = `"recited_range":{"surah_id":78,"from_ayah":1,"to_ayah":5}`
	t.Run("only when completing", func(t *testing.T) {
		for _, status := range []string{"reciting", "skipped"} {
			body := fmt.Sprintf(`{"status":%q,"expected_entry_version":%d,%s}`, status, version, recited)
			assertInvalidRange(t, env.req(t, env.teacherID, http.MethodPut, path+"/status", body, ""), httpconst.FieldRecitedRange)
		}
	})
	if rows := env.count(t, `SELECT COUNT(*) FROM memorization_progress WHERE queue_entry_id = $1::uuid`, entryID); rows != 0 {
		t.Fatalf("%d progress rows saved, want none", rows)
	}
	state := completeEntry(t, env, sessionID, entry, version, fmt.Sprintf(`{"status":"completed","grade":"good","expected_entry_version":%d}`, version))
	t.Run("not when correcting a grade", func(t *testing.T) {
		body := fmt.Sprintf(`{"grade":"repeat","expected_entry_version":%d,%s}`, int(rqcEntryVersion(t, state, entryID)), recited)
		assertInvalidRange(t, env.req(t, env.teacherID, http.MethodPost, path+"/grade", body, ""), httpconst.FieldRecitedRange)
	})
}
