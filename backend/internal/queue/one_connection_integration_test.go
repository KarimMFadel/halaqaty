//go:build integration

package queue

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// oneConnectionWait is far above the time a command needs and far below the
// 15 seconds a phone waits.
const oneConnectionWait = 5 * time.Second

// smallPoolHandler serves queue commands through its own pool of size
// connections on the fixture's schema.
func smallPoolHandler(t *testing.T, repo *Repository, size int32) *Handler {
	t.Helper()
	cfg := repo.pool.Config()
	cfg.MaxConns, cfg.MinConns = size, 0
	pool, err := pgxpool.NewWithConfig(context.Background(), cfg)
	if err != nil {
		t.Fatalf("open small pool: %v", err)
	}
	t.Cleanup(pool.Close)
	small := NewQueueRepository(pool)
	return NewHandler(small, NewRoundService(small), NewTurnService(small), NewPolicyService(small), NewOptOutService(small))
}

// send runs one command with a new idempotency key, as the app does.
func (f *ooFixture) send(serve http.HandlerFunc, actorID, body string, path map[string]string) *httptest.ResponseRecorder {
	ctx, cancel := context.WithTimeout(context.Background(), oneConnectionWait)
	defer cancel()
	ctx = auth.WithPrincipal(ctx, auth.AuthPrincipal{UserID: actorID})
	req := httptest.NewRequestWithContext(ctx, http.MethodPost, "/", strings.NewReader(body))
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	req.Header.Set(idempotencyKeyHeader, uuid.NewString())
	req.SetPathValue("sessionId", f.session)
	for name, value := range path {
		req.SetPathValue(name, value)
	}
	rec := httptest.NewRecorder()
	serve(rec, req)
	return rec
}

// A command that needs a second connection can never finish on a pool of one,
// so this covers every command without depending on timing.
func TestEveryQueueCommandNeedsOneConnection(t *testing.T) {
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 4)
	h := smallPoolHandler(t, f.repo, 1)
	const round = `"round_type":"revision","surah_id":1,"from_ayah":1,"to_ayah":7,"grading_required":true`

	run := func(name string, serve http.HandlerFunc, actorID, body string, path map[string]string) {
		t.Helper()
		if rec := f.send(serve, actorID, body, path); rec.Code/100 != 2 {
			t.Errorf("%s with one connection = %d %s", name, rec.Code, rec.Body)
		}
	}
	current := func() (Round, []QueueEntry) {
		t.Helper()
		round, err := f.repo.CurrentRound(context.Background(), f.session)
		if err != nil {
			t.Fatalf("load current round: %v", err)
		}
		state := queueStateForManager(t, f.repo, round.ID, f.teacher)
		return state.Round, state.Entries
	}
	entry := func(position int) (QueueEntry, map[string]string) {
		t.Helper()
		_, entries := current()
		return entries[position], map[string]string{"entryId": entries[position].ID}
	}
	version := func() string {
		active, _ := current()
		return fmt.Sprintf(`"expected_version":%d`, active.Version)
	}
	status := func(position int, status, extra string) (string, map[string]string) {
		e, path := entry(position)
		return fmt.Sprintf(`{"status":%q,"expected_entry_version":%d%s}`, status, e.Version, extra), path
	}

	last, _ := entry(3)
	run("opt-out request", h.RequestOptOut, last.StudentID, `{}`, nil)
	var requestID string
	if err := f.repo.pool.QueryRow(context.Background(),
		`SELECT id::text FROM queue_opt_out_requests WHERE queue_entry_id = $1::uuid`, last.ID).Scan(&requestID); err != nil {
		t.Errorf("find opt-out request: %v", err)
	}
	run("opt-out decision", h.DecideOptOutRequest, f.teacher,
		fmt.Sprintf(`{"decision":"declined","expected_entry_version":%d}`, last.Version), map[string]string{"requestId": requestID})

	_, path := entry(2)
	run("move", h.MoveEntry, f.teacher, `{"new_position":2,`+version()+`}`, path)
	run("advance", h.Advance, f.teacher, `{`+version()+`}`, nil)
	body, path := status(0, "reciting", "")
	run("start turn", h.UpdateEntryStatus, f.teacher, body, path)
	body, path = status(0, "completed", `,"grade":"good"`)
	run("complete turn", h.UpdateEntryStatus, f.teacher, body, path)
	first, path := entry(0)
	run("correct grade", h.GradeEntry, f.teacher,
		fmt.Sprintf(`{"grade":"excellent","expected_entry_version":%d}`, first.Version), path)
	body, path = status(1, "skipped", "")
	run("skip turn", h.UpdateEntryStatus, f.teacher, body, path)

	run("create round", h.CreateRound, f.teacher, `{`+round+`}`, nil)
	prepared, err := f.repo.LowestPreparedRound(context.Background(), f.session)
	if err != nil {
		t.Fatalf("load prepared round: %v", err)
	}
	order, err := json.Marshal([]string{last.StudentID})
	if err != nil {
		t.Fatal(err)
	}
	run("reorder", h.Reorder, f.teacher, fmt.Sprintf(`{"ordered_ids":%s,"expected_version":%d}`, order, prepared.Version), nil)
	policy, err := f.repo.SessionPolicy(context.Background(), f.session)
	if err != nil {
		t.Fatalf("load policy: %v", err)
	}
	run("policy", h.UpdatePolicy, f.teacher,
		fmt.Sprintf(`{"opt_out":"auto_approve","expected_version":%d}`, policy.Policy.Version), nil)
	active, _ := current()
	run("finish round", h.FinishRound, f.teacher, `{`+version()+`}`, map[string]string{"roundId": active.ID})
	run("reset", h.ResetQueue, f.teacher, `{`+round+`,`+version()+`}`, nil)
}

// Several teachers press "next" in the same instant, with as many connections
// as teachers: before the fix each held one and waited for another.
func TestQueueCommandsAtTheSameInstantAllFinish(t *testing.T) {
	const teachers, students = 4, 5
	first := newOptOutFixture(t, OptOutPolicyApprovalRequired, students)
	h := smallPoolHandler(t, first.repo, teachers)
	circles := []*ooFixture{first}
	for i := 1; i < teachers; i++ {
		circles = append(circles, first.anotherCircle(t, i, students))
	}

	for attempt := 0; attempt < students; attempt++ {
		start := make(chan struct{})
		results := make([]*httptest.ResponseRecorder, teachers)
		var wg sync.WaitGroup
		for i, circle := range circles {
			round := roundState(t, first.repo, circle.round.ID)
			body := fmt.Sprintf(`{"expected_version":%d}`, round.Version)
			wg.Add(1)
			go func() {
				defer wg.Done()
				<-start
				results[i] = circle.send(h.Advance, circle.teacher, body, nil)
			}()
		}
		close(start)
		wg.Wait()
		for i, rec := range results {
			if rec.Code != http.StatusOK {
				t.Fatalf("attempt %d, teacher %d: advance = %d %s", attempt, i, rec.Code, rec.Body)
			}
		}
	}
}

// anotherCircle adds one more live circle to the schema of f.
func (f *ooFixture) anotherCircle(t *testing.T, number, studentCount int) *ooFixture {
	t.Helper()
	ctx := context.Background()
	joined := time.Now().UTC().Add(-time.Hour)
	teacher := qSeedUser(t, f.repo, fmt.Sprintf("one-connection-teacher-%d", number))
	var circle string
	if err := f.repo.pool.QueryRow(ctx, `
		INSERT INTO circles (name, teacher_id, invite_code)
		VALUES ('Another Circle', $1::uuid, $2)
		RETURNING id::text
	`, teacher, fmt.Sprintf("HLQ-ONEC%d", number)).Scan(&circle); err != nil {
		t.Fatalf("seed circle %d: %v", number, err)
	}
	qSeedMember(t, f.repo, circle, teacher, "teacher", joined)
	students := make([]string, studentCount)
	for i := range students {
		students[i] = qSeedUser(t, f.repo, fmt.Sprintf("one-connection-student-%d-%d", number, i))
		qSeedMember(t, f.repo, circle, students[i], "student", joined)
	}
	session := qInsertSession(t, f.repo, circle, teacher, string(GradeVisibilityManagersAndStudent))
	if _, err := f.repo.pool.Exec(ctx, `UPDATE sessions SET status = 'active', actual_start = NOW() WHERE id = $1::uuid`, session); err != nil {
		t.Fatalf("activate session %d: %v", number, err)
	}
	return &ooFixture{repo: f.repo, teacher: teacher, session: session,
		round: qCreateRound(t, f.repo, session, teacher, "active", students)}
}
