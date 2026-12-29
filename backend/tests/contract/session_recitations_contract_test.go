//go:build contract

package contract

import (
	"encoding/json"
	"net/http"
	"reflect"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
)

const sessionRecitationsPath = progressCircle + "/sessions/" + progressTestUUID + "/recitations"

func TestSessionRecitations_ResponseCarriesEveryContractField(t *testing.T) {
	reader, access := &progressReaderStub{}, &progressAccessStub{}
	rec := getProgress(progressDeps{reader: reader, access: access}, sessionRecitationsPath)
	var body struct {
		Data []map[string]any `json:"data"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); rec.Code != http.StatusOK || err != nil || len(body.Data) != 1 {
		t.Fatalf("status %d, decode error %v, body %s", rec.Code, err, rec.Body.String())
	}
	if got, want := wireKeys(t, body.Data[0]), []string{"recitation", "student_id", "student_name"}; !reflect.DeepEqual(got, want) {
		t.Errorf("fields = %v, want %v", got, want)
	}
	recitation := []string{"circle_id", "circle_name", "completed_at", "from_ayah", "grade", "id", "notes", "session_id", "surah_id", "surah_name_arabic", "surah_name_transliterated", "to_ayah", "type", "updated_after_access"}
	if got := wireKeys(t, body.Data[0]["recitation"]); !reflect.DeepEqual(got, recitation) {
		t.Errorf("recitation fields = %v, want %v", got, recitation)
	}
	// Access is asked for the caller, and only for current staff of an active circle.
	if want := (progressAccessStub{active: [2]string{testLocalUserID, progressCircleID}}); *access != want {
		t.Errorf("access asked = %+v, want %+v", *access, want)
	}
	if reader.sessionID != progressTestUUID {
		t.Errorf("session read = %q, want %q", reader.sessionID, progressTestUUID)
	}
}

func TestSessionRecitations_RefusesBeforeReading(t *testing.T) {
	cases := []struct {
		name, path string
		access     error
		want       int
	}{
		{"caller without access", sessionRecitationsPath, progress.ErrForbidden, http.StatusForbidden},
		{"circle ID that is not a UUID", "/circles/home/sessions/" + progressTestUUID + "/recitations", nil, http.StatusBadRequest},
		{"session ID that is not a UUID", progressCircle + "/sessions/last/recitations", nil, http.StatusBadRequest},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			reader := &progressReaderStub{}
			rec := getProgress(progressDeps{reader: reader, access: &progressAccessStub{err: tc.access}}, tc.path)
			if rec.Code != tc.want || reader.sessionID != "" {
				t.Fatalf("status %d, session read %q; want %d and none", rec.Code, reader.sessionID, tc.want)
			}
		})
	}
}
