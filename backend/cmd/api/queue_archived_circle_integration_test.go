//go:build integration

package main

import (
	"context"
	"encoding/json"
	"net/http"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

const archivedQueuePath = "/api/v1/sessions/" + auditSessionID + "/queue"

type queueMutation struct {
	name, method, path, body string
	// actorID defaults to the manager.
	actorID    string
	wantStatus int
	// needsOptOutRequest replaces {requestId} with a pending request's ID.
	needsOptOutRequest bool
}

// queueMutations lists every REST operation that changes the queue or a grade,
// each valid against the fixture so only the archive state can refuse it.
var queueMutations = []queueMutation{
	{name: "create round", method: http.MethodPost, path: "/rounds", wantStatus: http.StatusCreated,
		body: `{"round_type":"revision","surah_id":1,"from_ayah":1,"to_ayah":7}`},
	{name: "reset", method: http.MethodPost, path: "/reset", wantStatus: http.StatusCreated,
		body: `{"round_type":"revision","surah_id":1,"from_ayah":1,"to_ayah":7,"expected_version":1}`},
	{name: "advance", method: http.MethodPost, path: "/advance", body: `{"expected_version":1}`, wantStatus: http.StatusOK},
	{name: "reorder", method: http.MethodPut, path: "/order", wantStatus: http.StatusOK,
		body: `{"ordered_ids":["` + auditWaitingStudentID + `","` + auditStudentID + `"],"expected_version":1}`},
	{name: "move", method: http.MethodPost, path: "/entries/" + auditWaitingEntryID + "/move", wantStatus: http.StatusOK,
		body: `{"new_position":2,"expected_version":1}`},
	{name: "start entry", method: http.MethodPut, path: "/entries/" + auditWaitingEntryID + "/status", wantStatus: http.StatusOK,
		body: `{"status":"reciting","expected_entry_version":1}`},
	{name: "skip entry", method: http.MethodPut, path: "/entries/" + auditWaitingEntryID + "/status", wantStatus: http.StatusOK,
		body: `{"status":"skipped","expected_entry_version":1}`},
	{name: "complete entry", method: http.MethodPut, path: "/entries/" + auditRecitingEntryID + "/status", wantStatus: http.StatusOK,
		body: `{"status":"completed","grade":"good","expected_entry_version":1}`},
	{name: "correct grade", method: http.MethodPost, path: "/entries/" + auditEntryID + "/grade", wantStatus: http.StatusOK,
		body: `{"grade":"excellent","expected_entry_version":1}`},
	{name: "change policy", method: http.MethodPatch, path: "/policy", wantStatus: http.StatusOK,
		body: `{"opt_out":"auto_approve","expected_version":1}`},
	{name: "request opt-out", method: http.MethodPost, path: "/opt-out", actorID: auditWaitingStudentID, wantStatus: http.StatusCreated},
	{name: "approve opt-out", method: http.MethodPost, path: "/opt-out-requests/{requestId}/decision", needsOptOutRequest: true,
		body: `{"decision":"approved","expected_entry_version":1}`, wantStatus: http.StatusOK},
	{name: "decline opt-out", method: http.MethodPost, path: "/opt-out-requests/{requestId}/decision", needsOptOutRequest: true,
		body: `{"decision":"declined","expected_entry_version":1}`, wantStatus: http.StatusOK},
}

const auditRecitingEntryID = "00000000-0000-0000-0000-0000000000b1"

func (e *queueAuditEnv) exec(t *testing.T, sql string) {
	t.Helper()
	if _, err := e.pool.Exec(context.Background(), sql); err != nil {
		t.Fatalf("prepare archived queue fixture: %v", err)
	}
}

// prepare adds what one mutation needs and returns its final path.
func (m queueMutation) prepare(t *testing.T, env *queueAuditEnv) string {
	t.Helper()
	switch m.name {
	case "reorder":
		env.send(t, http.MethodPost, archivedQueuePath+"/rounds", queueMutations[0].body, "", http.StatusCreated)
	case "start entry":
		env.exec(t, `UPDATE recitation_queue SET selected_entry_id = '`+auditWaitingEntryID+`' WHERE id = '`+auditRoundID+`'`)
	case "complete entry":
		env.exec(t, `
			INSERT INTO users (id, firebase_uid, email) VALUES ('`+auditRecitingStudentID+`', 'audit-reciting', 'audit-reciting@example.test');
			INSERT INTO recitation_queue_entries (id, queue_id, student_id, position, status, started_at)
			VALUES ('`+auditRecitingEntryID+`', '`+auditRoundID+`', '`+auditRecitingStudentID+`', 3, 'reciting', NOW())`)
	}
	path := archivedQueuePath + m.path
	if m.needsOptOutRequest {
		path = strings.Replace(path, "{requestId}", env.requestOptOut(t, "", http.StatusCreated), 1)
	}
	env.logs.Reset()
	return path
}

const auditRecitingStudentID = "00000000-0000-0000-0000-0000000000b0"

// queueRows captures every row a queue or grade change can touch.
func (e *queueAuditEnv) queueRows(t *testing.T) string {
	t.Helper()
	var rows string
	if err := e.pool.QueryRow(context.Background(), `SELECT jsonb_build_object(
		'sessions', (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM sessions x),
		'rounds', (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM recitation_queue x),
		'entries', (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM recitation_queue_entries x),
		'preorder', (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.queue_id, x.student_id) FROM recitation_queue_preorder x),
		'opt_outs', (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM queue_opt_out_requests x),
		'receipts', (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.idempotency_key) FROM queue_command_receipts x),
		'outbox', (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.event_id) FROM queue_event_outbox x),
		'progress', (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM memorization_progress x))::text`).Scan(&rows); err != nil {
		t.Fatalf("read queue rows: %v", err)
	}
	return rows
}

func (e *queueAuditEnv) sendMutation(t *testing.T, m queueMutation, path, key string, wantStatus int) []byte {
	t.Helper()
	if m.actorID != "" {
		e.actorID = m.actorID
		defer func() { e.actorID = auditManagerID }()
	}
	return e.send(t, m.method, path, m.body, key, wantStatus)
}

func assertCircleArchived(t *testing.T, body []byte) {
	t.Helper()
	var envelope struct {
		Error struct{ Code, Message string } `json:"error"`
	}
	if err := json.Unmarshal(body, &envelope); err != nil {
		t.Fatalf("decode error envelope: %v", err)
	}
	if envelope.Error.Code != httpconst.ErrorCodeConflict || envelope.Error.Message != httpconst.ErrorMessageCircleArchived {
		t.Fatalf("error: got %+v, want %q %q", envelope.Error, httpconst.ErrorCodeConflict, httpconst.ErrorMessageCircleArchived)
	}
}

func TestQueueHandler_ArchivedCircleRefusesEveryChange(t *testing.T) {
	for _, m := range queueMutations {
		t.Run(m.name, func(t *testing.T) {
			open := newQueueAuditEnv(t)
			open.sendMutation(t, m, m.prepare(t, open), "", m.wantStatus)

			env := newQueueAuditEnv(t)
			path := m.prepare(t, env)
			env.exec(t, `UPDATE circles SET is_archived = TRUE`)
			before := env.queueRows(t)
			for _, key := range []string{"", "archived-key"} {
				assertCircleArchived(t, env.sendMutation(t, m, path, key, http.StatusConflict))
			}
			if after := env.queueRows(t); after != before {
				t.Fatalf("refused change wrote rows:\nbefore %s\nafter  %s", before, after)
			}
			env.assertRecords(t, "refused change")
		})
	}
}

func TestQueueHandler_ArchivedCircleRefusesReplaysAndKeepsRoleErrors(t *testing.T) {
	env := newQueueAuditEnv(t)
	body := `{"grade":"excellent","expected_entry_version":1}`
	env.send(t, http.MethodPost, auditGradePath, body, "grade-key", http.StatusOK)
	env.exec(t, `UPDATE circles SET is_archived = TRUE`)

	assertCircleArchived(t, env.send(t, http.MethodPost, auditGradePath, body, "grade-key", http.StatusConflict))
	env.actorID = auditStudentID
	env.send(t, http.MethodPost, auditGradePath, body, "", http.StatusForbidden)
}

func TestQueueHandler_ArchivedCircleKeepsReadsAndSessionEndFinalization(t *testing.T) {
	env := newQueueAuditEnv(t)
	readAs := func(actorID string) string {
		t.Helper()
		env.actorID = actorID
		defer func() { env.actorID = auditManagerID }()
		return string(env.send(t, http.MethodGet, archivedQueuePath, "", "", http.StatusOK))
	}
	managerView, studentView := readAs(auditManagerID), readAs(auditStudentID)
	env.exec(t, `UPDATE circles SET is_archived = TRUE`)
	if readAs(auditManagerID) != managerView || readAs(auditStudentID) != studentView {
		t.Fatal("archiving changed the queue read")
	}

	// Account closure can archive a circle whose session is still running.
	env.exec(t, `UPDATE sessions SET status = 'ended', actual_end = NOW(), end_reason = 'manual'`)
	if err := queue.NewConvergence(queue.NewQueueRepository(env.pool), nil, nil).FinalizeSession(context.Background(), auditSessionID); err != nil {
		t.Fatalf("finalize ended session: %v", err)
	}
	var lifecycle, entryStatus string
	if err := env.pool.QueryRow(context.Background(), `
		SELECT q.lifecycle, e.status FROM recitation_queue q JOIN recitation_queue_entries e ON e.queue_id = q.id
		WHERE e.id = $1::uuid`, auditWaitingEntryID).Scan(&lifecycle, &entryStatus); err != nil {
		t.Fatalf("read finalized round: %v", err)
	}
	if lifecycle != "finalized" || entryStatus != "skipped" {
		t.Fatalf("after session end: round %q, waiting entry %q; want finalized and skipped", lifecycle, entryStatus)
	}
}
