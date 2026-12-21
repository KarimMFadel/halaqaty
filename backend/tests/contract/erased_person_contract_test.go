//go:build contract

package contract

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/google/uuid"
)

// FR-056: a person erased without a kept name is null wherever history can
// still show them, and only there.
func TestErasedPerson_SchemasAllowNullWhereHistoryShowsPeople(t *testing.T) {
	schemas := parseChatOpenAPISchemaBlocks(readChatOpenAPI(t, "../../../docs/contracts/openapi.yaml"))
	for schema, fields := range map[string]map[string]bool{
		"Session":            {"created_by": true},
		"SessionParticipant": {"user_id": true, "display_name": true},
		"QueueEntry":         {"student_id": true, "student_name": true},
		"QueuePreorderItem":  {"student_id": false, "student_name": false},
		"Attendance":         {"user_id": true, "display_name": true, "actor_id": true},
		"ExcuseRequest":      {"student_id": true, "student_name": true, "decided_by_name": true},
		"Assessment":         {"teacher_name": true},
		"Message":            {"dm_recipient_id": true, "pinned_by": true, "sender_id": false},
		"ReadReceipt":        {"reader_id": true},
	} {
		for field, nullable := range fields {
			property := contractProperty(schemas[schema], field)
			if property == "" {
				t.Errorf("%s.%s is missing from the contract", schema, field)
				continue
			}
			if got := strings.Contains(property, "nullable: true"); got != nullable {
				t.Errorf("%s.%s nullable = %t, want %t", schema, field, got, nullable)
			}
		}
	}
}

func TestErasedPerson_IsNullInMessages(t *testing.T) {
	viewer, recipient, now := uuid.New(), uuid.New(), time.Now().UTC()
	message := chat.Message{
		ID: uuid.New(), SenderID: viewer, DMRecipientID: &recipient, DMRecipientErased: true,
		Type: chat.MessageTypeText, Content: "Salam", SentAt: now, PinnedAt: &now, ReadReceipts: []chat.MessageRead{{ReadAt: now}},
	}
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/", nil)
	req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: viewer.String()}))
	req.SetPathValue("circleId", uuid.NewString())
	chat.NewGroupHandler(&chatGroupServiceStub{history: []chat.Message{message}}).ListCircleMessages(rec, req)

	var page struct{ Data []map[string]any }
	if err := json.Unmarshal(rec.Body.Bytes(), &page); err != nil || rec.Code != http.StatusOK || len(page.Data) != 1 {
		t.Fatalf("history = %d %s (%v)", rec.Code, rec.Body.String(), err)
	}
	assertNullFields(t, page.Data[0], "dm_recipient_id", "pinned_by")
	assertNullFields(t, page.Data[0]["read_receipts"].([]any)[0].(map[string]any), "reader_id")
}

func TestErasedPerson_IsNullInTheQueue(t *testing.T) {
	env := setupRqcEnv(t)
	sessionID, state := env.liveRound(t)
	student := env.students[0]
	entry := rqcObjects(t, state, "entries")[0]
	for _, statement := range []string{
		`UPDATE recitation_queue_entries SET status = 'completed', completed_at = NOW(), resolved_by = $2::uuid WHERE student_id = $1::uuid`,
		`UPDATE users SET deleted_at = NOW(), erase_after = NOW(), erased_at = NOW(), email = NULL WHERE id = $1::uuid AND $2 <> ''`,
		`DELETE FROM profiles WHERE user_id = $1::uuid AND $2 <> ''`,
	} {
		if _, err := env.pool.Exec(context.Background(), statement, student, env.teacherID); err != nil {
			t.Fatalf("%v\n%s", err, statement)
		}
	}

	rec := env.req(t, env.teacherID, http.MethodGet, "/api/v1/sessions/"+sessionID+"/queue", "", "")
	assertNullFields(t, findEntryInState(t, rqcDecode(t, rec), entry), "student_id", "student_name")
}

// contractProperty returns the lines that define one property of a schema.
func contractProperty(schema, field string) string {
	lines := strings.Split(schema, "\n")
	indent := func(line string) int { return len(line) - len(strings.TrimLeft(line, " ")) }
	for i, line := range lines {
		if !strings.HasPrefix(strings.TrimSpace(line), field+":") {
			continue
		}
		end := i + 1
		for end < len(lines) && indent(lines[end]) > indent(line) {
			end++
		}
		return strings.Join(lines[i:end], "\n")
	}
	return ""
}

func assertNullFields(t *testing.T, object map[string]any, fields ...string) {
	t.Helper()
	for _, field := range fields {
		if value, present := object[field]; !present || value != nil {
			t.Errorf("%s = %v (present %t), want an explicit null", field, value, present)
		}
	}
}
