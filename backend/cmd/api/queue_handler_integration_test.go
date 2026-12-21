//go:build integration

package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	auditManagerID = "00000000-0000-0000-0000-000000000002"
	auditStudentID = "00000000-0000-0000-0000-0000000000a3"
	auditCircleID  = "00000000-0000-0000-0000-0000000000a4"
	auditSessionID = "00000000-0000-0000-0000-0000000000a5"
	auditRoundID   = "00000000-0000-0000-0000-0000000000a6"
	auditEntryID   = "00000000-0000-0000-0000-0000000000a7"

	auditWaitingStudentID = "00000000-0000-0000-0000-0000000000a8"
	auditWaitingEntryID   = "00000000-0000-0000-0000-0000000000a9"

	auditPolicyPath = "/api/v1/sessions/" + auditSessionID + "/queue/policy"
	auditGradePath  = "/api/v1/sessions/" + auditSessionID + "/queue/entries/" + auditEntryID + "/grade"
	auditOptOutPath = "/api/v1/sessions/" + auditSessionID + "/queue/opt-out"
)

type queueAuditEnv struct {
	pool   *pgxpool.Pool
	router http.Handler
	logs   *bytes.Buffer
	// actorID is the authenticated user; tests switch it between requests.
	actorID string
}

// actorSessionRepo resolves every request to the environment's current actor.
type actorSessionRepo struct {
	authenticatedRouteSessionRepo
	env *queueAuditEnv
}

func (r actorSessionRepo) GetByID(ctx context.Context, id string) (auth.Session, error) {
	session, err := r.authenticatedRouteSessionRepo.GetByID(ctx, id)
	session.UserID = r.env.actorID
	return session, err
}

func (r actorSessionRepo) GetLocalUserIDByFirebaseUID(context.Context, string) (string, error) {
	return r.env.actorID, nil
}

// newQueueAuditEnv serves the production router and queue handler over an
// isolated schema holding one active session with a completed, graded entry and a waiting one.
func newQueueAuditEnv(t *testing.T) *queueAuditEnv {
	t.Helper()
	databaseURL := os.Getenv("DATABASE_URL")
	if databaseURL == "" {
		t.Skip("DATABASE_URL is not set")
	}
	ctx := context.Background()
	schema := fmt.Sprintf("test_queue_audit_%d", time.Now().UnixNano())
	cfg, err := pgxpool.ParseConfig(databaseURL)
	if err != nil {
		t.Fatal(err)
	}
	cfg.ConnConfig.RuntimeParams["search_path"] = schema
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		_, _ = pool.Exec(context.Background(), "DROP SCHEMA IF EXISTS "+schema+" CASCADE")
		pool.Close()
	})
	exec := func(sql string) {
		t.Helper()
		if _, err := pool.Exec(ctx, sql); err != nil {
			t.Fatalf("prepare queue audit schema: %v", err)
		}
	}
	exec("CREATE SCHEMA " + schema)
	for _, name := range []string{
		"000010_auth_roles_profile",
		"000011_auth_roles_profile_alignment",
		"000012_auth_profiles_display_name",
		"000013_create_circles",
		"000014_circle_members_circle_fk",
		"000015_circle_management",
		"000016_live_sessions",
		"000017_recitation_queue_system",
		"000018_real_time_chat",
		"000019_account_deletion_tombstone",
		"000020_schedule_calendar_attendance",
		"000021_notification_system",
		"000022_circle_invitations",
		"000023_queue_prompt_occurrences",
		"000024_remove_managers_only_grade_visibility",
		"000025_progress_history",
		"000026_attendance_excuses",
		"000027_quran_divisions",
		"000028_recitation_range_across_surahs",
		"000029_quran_division_boundaries",
		"000030_account_closure_states",
	} {
		migration, err := os.ReadFile(filepath.Join("..", "..", "migrations", name+".up.sql"))
		if err != nil {
			t.Fatal(err)
		}
		exec(string(migration))
	}
	exec(fmt.Sprintf(`
		INSERT INTO users (id, firebase_uid, email) VALUES
			('%[1]s', 'audit-manager', 'audit-manager@example.test'),
			('%[2]s', 'audit-student', 'audit-student@example.test'),
			('%[7]s', 'audit-waiting', 'audit-waiting@example.test');
		INSERT INTO profiles (user_id, display_name) VALUES
			('%[1]s', 'Audit Manager'), ('%[2]s', 'STUDENT-NAME-CANARY'), ('%[7]s', 'WAITING-NAME-CANARY');
		INSERT INTO circles (id, name, teacher_id, invite_code) VALUES ('%[3]s', 'Audit Circle', '%[1]s', 'HLQ-AUDT');
		INSERT INTO circle_members (circle_id, user_id, role) VALUES
			('%[3]s', '%[1]s', 'teacher'), ('%[3]s', '%[2]s', 'student'), ('%[3]s', '%[7]s', 'student');
		INSERT INTO sessions (id, circle_id, created_by, status, actual_start, media_room_ref)
			VALUES ('%[4]s', '%[3]s', '%[1]s', 'active', NOW(), 'audit-room');
		INSERT INTO recitation_queue (id, session_id, round_number, round_type, surah_id, from_ayah, to_ayah, grading_required, lifecycle, created_by, activated_at)
			VALUES ('%[5]s', '%[4]s', 1, 'revision', 1, 1, 7, TRUE, 'active', '%[1]s', NOW());
		INSERT INTO recitation_queue_entries (id, queue_id, student_id, position, status, grade, teacher_notes, started_at, completed_at, resolved_by)
			VALUES ('%[6]s', '%[5]s', '%[2]s', 1, 'completed', 'acceptable', 'OLD-NOTE-CANARY', NOW(), NOW(), '%[1]s');
		INSERT INTO recitation_queue_entries (id, queue_id, student_id, position, status)
			VALUES ('%[8]s', '%[5]s', '%[7]s', 2, 'waiting');`,
		auditManagerID, auditStudentID, auditCircleID, auditSessionID, auditRoundID, auditEntryID, auditWaitingStudentID, auditWaitingEntryID))

	env := &queueAuditEnv{pool: pool, logs: new(bytes.Buffer), actorID: auditManagerID}
	repo := queue.NewQueueRepository(pool)
	handler := newQueueHandler(repo, queue.NewRoundService(repo),
		logging.NewAuditLogger(slog.New(slog.NewJSONHandler(env.logs, nil))))
	env.router = NewRouter(MiddlewareSet{
		Auth:         middleware.NewAuthMiddleware(authenticatedRouteVerifier{}, auth.NewSessionService(time.Hour), actorSessionRepo{env: env}),
		QueueHandler: handler,
	}).Handler()
	return env
}

func (e *queueAuditEnv) send(t *testing.T, method, path, body, idempotencyKey string, wantStatus int) []byte {
	t.Helper()
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	req.Header.Set(httpconst.HeaderAuthorization, "Bearer test-token")
	req.Header.Set(httpconst.HeaderSessionID, "session-1")
	if idempotencyKey != "" {
		req.Header.Set("Idempotency-Key", idempotencyKey)
	}
	rec := httptest.NewRecorder()
	e.router.ServeHTTP(rec, req)
	if rec.Code != wantStatus {
		t.Fatalf("%s %s: got %d, want %d: %s", method, path, rec.Code, wantStatus, rec.Body.String())
	}
	return rec.Body.Bytes()
}

// records drains the audit log and returns each record without its timestamps.
func (e *queueAuditEnv) records(t *testing.T) []map[string]any {
	t.Helper()
	for _, canary := range []string{"acceptable", "excellent", "CANARY"} {
		if strings.Contains(e.logs.String(), canary) {
			t.Fatalf("audit log leaked %q: %s", canary, e.logs.String())
		}
	}
	var records []map[string]any
	decoder := json.NewDecoder(e.logs)
	for decoder.More() {
		var record map[string]any
		if err := decoder.Decode(&record); err != nil {
			t.Fatalf("decode audit record: %v", err)
		}
		delete(record, "time")
		delete(record, "at")
		records = append(records, record)
	}
	return records
}

func auditRecord(actorID, action string, metadata map[string]any) map[string]any {
	return map[string]any{
		"level": "INFO", "msg": "audit_event", "action": action, "actor_user_id": actorID,
		"target_user_id": "", "circle_id": "", "session_id": auditSessionID, "metadata": metadata,
	}
}

func (e *queueAuditEnv) assertRecords(t *testing.T, step string, want ...map[string]any) {
	t.Helper()
	if got := e.records(t); !reflect.DeepEqual(got, want) {
		t.Fatalf("%s: audit records = %v, want %v", step, got, want)
	}
}

func TestQueueHandler_ProductionWiringAuditsPolicyChanges(t *testing.T) {
	env := newQueueAuditEnv(t)
	reveal := `{"grade_visibility":"all_participants","expected_version":1}`

	env.send(t, http.MethodPatch, auditPolicyPath, reveal, "policy-key", http.StatusOK)
	env.assertRecords(t, "effective change", auditRecord(auditManagerID, logging.ActionQueuePolicyChange, map[string]any{
		"changes": map[string]any{"grade_visibility": []any{"managers_and_student", "all_participants"}},
	}))

	env.send(t, http.MethodPatch, auditPolicyPath, reveal, "policy-key", http.StatusOK)
	env.assertRecords(t, "idempotent replay")
	env.send(t, http.MethodPatch, auditPolicyPath, `{"grade_visibility":"all_participants","expected_version":2}`, "", http.StatusOK)
	env.assertRecords(t, "no-op patch")
	env.send(t, http.MethodPatch, auditPolicyPath, reveal, "", http.StatusConflict)
	env.assertRecords(t, "stale version")
	env.send(t, http.MethodPatch, auditPolicyPath, `{"grade_visibility":"everyone","expected_version":2}`, "", http.StatusUnprocessableEntity)
	env.assertRecords(t, "invalid value")

	env.send(t, http.MethodPatch, strings.Replace(auditPolicyPath, auditSessionID, strings.ToUpper(auditSessionID), 1),
		`{"grade_correction":"immutable","expected_version":2}`, "", http.StatusOK)
	env.assertRecords(t, "non-canonical session ID without key", auditRecord(auditManagerID, logging.ActionQueuePolicyChange, map[string]any{
		"changes": map[string]any{"grade_correction": []any{"audited_any_time", "immutable"}},
	}))

	env.send(t, http.MethodPost, auditGradePath, `{"grade":"excellent","expected_entry_version":1}`, "", http.StatusConflict)
	env.assertRecords(t, "correction rejected by policy")
}

func TestQueueHandler_ProductionWiringAuditsCorrections(t *testing.T) {
	env := newQueueAuditEnv(t)
	correction := `{"grade":"excellent","notes":"NEW-NOTE-CANARY","expected_entry_version":1}`

	env.send(t, http.MethodPost, auditGradePath, correction, "grade-key", http.StatusOK)
	env.assertRecords(t, "effective correction", auditRecord(auditManagerID, logging.ActionQueueGradeCorrection, map[string]any{
		"entry_id": auditEntryID, "fields_changed": []any{"grade", "note"}, "grade_changed": true,
		"note_changed": true, "note_cleared": false, "prior_grade_present": true,
	}))

	env.send(t, http.MethodPost, auditGradePath, correction, "grade-key", http.StatusOK)
	env.assertRecords(t, "idempotent replay")
	env.send(t, http.MethodPost, auditGradePath, strings.Replace(correction, "version\":1", "version\":2", 1), "", http.StatusOK)
	env.assertRecords(t, "identical values")
	env.send(t, http.MethodPost, auditGradePath, correction, "", http.StatusConflict)
	env.assertRecords(t, "stale version")

	env.send(t, http.MethodPost, auditGradePath, `{"notes":null,"expected_entry_version":3}`, "", http.StatusOK)
	env.assertRecords(t, "note cleared without key", auditRecord(auditManagerID, logging.ActionQueueGradeCorrection, map[string]any{
		"entry_id": auditEntryID, "fields_changed": []any{"note"}, "grade_changed": false,
		"note_changed": false, "note_cleared": true, "prior_grade_present": true,
	}))
}

// requestOptOut sends the waiting student's opt-out and returns its request ID.
func (e *queueAuditEnv) requestOptOut(t *testing.T, key string, wantStatus int) string {
	t.Helper()
	e.actorID = auditWaitingStudentID
	defer func() { e.actorID = auditManagerID }()
	var body struct {
		Request struct {
			ID string `json:"id"`
		} `json:"request"`
	}
	if err := json.Unmarshal(e.send(t, http.MethodPost, auditOptOutPath, "", key, wantStatus), &body); err != nil {
		t.Fatalf("decode opt-out response: %v", err)
	}
	return body.Request.ID
}

func TestQueueHandler_ProductionWiringAuditsOptOutDecisions(t *testing.T) {
	for _, decision := range []string{"approved", "declined"} {
		t.Run(decision, func(t *testing.T) {
			env := newQueueAuditEnv(t)

			requestID := env.requestOptOut(t, "opt-out-key", http.StatusCreated)
			env.assertRecords(t, "new request", auditRecord(auditWaitingStudentID, logging.ActionQueueOptOutRequest,
				map[string]any{"entry_id": auditWaitingEntryID}))
			env.requestOptOut(t, "opt-out-key", http.StatusOK)
			env.assertRecords(t, "idempotent replay")
			env.requestOptOut(t, "", http.StatusOK)
			env.assertRecords(t, "repeat of a pending request")

			path := auditOptOutPath + "-requests/" + requestID + "/decision"
			env.send(t, http.MethodPost, path, `{"decision":"`+decision+`","expected_entry_version":9}`, "", http.StatusConflict)
			env.assertRecords(t, "stale decision")
			body := `{"decision":"` + decision + `","expected_entry_version":1}`
			env.send(t, http.MethodPost, path, body, "", http.StatusOK)
			env.assertRecords(t, "decision", auditRecord(auditManagerID, logging.ActionQueueOptOutDecision,
				map[string]any{"request_id": requestID, "decision": decision}))
			env.send(t, http.MethodPost, path, body, "", http.StatusConflict)
			env.assertRecords(t, "already decided")
		})
	}
}

func TestQueueHandler_ProductionWiringAuditsAutoApprovedOptOut(t *testing.T) {
	env := newQueueAuditEnv(t)
	env.send(t, http.MethodPatch, auditPolicyPath, `{"opt_out":"auto_approve","expected_version":1}`, "", http.StatusOK)
	env.records(t)

	requestID := env.requestOptOut(t, "auto-key", http.StatusCreated)
	env.assertRecords(t, "auto-approval", auditRecord(auditWaitingStudentID, logging.ActionQueueOptOutDecision,
		map[string]any{"request_id": requestID, "decision": "approved"}))
	env.requestOptOut(t, "auto-key", http.StatusOK)
	env.assertRecords(t, "idempotent replay")
}
