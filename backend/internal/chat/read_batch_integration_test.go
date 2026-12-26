//go:build integration

package chat

import (
	"context"
	"errors"
	"net/http/httptest"
	"reflect"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

// readMarks lists the messages a person has read facts for.
func readMarks(t *testing.T, repo *Repository, reader uuid.UUID) map[uuid.UUID]bool {
	t.Helper()
	rows, err := repo.pool.Query(context.Background(), `SELECT message_id FROM message_reads WHERE user_id = $1`, reader)
	if err != nil {
		t.Fatalf("load read marks: %v", err)
	}
	defer rows.Close()
	marks := map[uuid.UUID]bool{}
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			t.Fatalf("scan read mark: %v", err)
		}
		marks[id] = true
	}
	return marks
}

// readEvents lists the message that each stored read event names.
func readEvents(t *testing.T, repo *Repository) map[uuid.UUID]int {
	t.Helper()
	rows, err := repo.pool.Query(context.Background(), `SELECT message_id FROM chat_event_outbox WHERE event_type = 'chat.message_read'`)
	if err != nil {
		t.Fatalf("load read events: %v", err)
	}
	defer rows.Close()
	events := map[uuid.UUID]int{}
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			t.Fatalf("scan read event: %v", err)
		}
		events[id]++
	}
	return events
}

func batchIDs(t *testing.T, repo *Repository, message, reader uuid.UUID) []uuid.UUID {
	t.Helper()
	reads, err := repo.FindReadBatch(context.Background(), message, reader)
	if err != nil {
		t.Fatalf("find read batch: %v", err)
	}
	ids := []uuid.UUID{}
	for _, read := range reads {
		if read.UserID == nil || *read.UserID != reader {
			t.Fatalf("batch reader = %v, want %s", read.UserID, reader)
		}
		ids = append(ids, read.MessageID)
	}
	return ids
}

func assertIDs(t *testing.T, what string, got any, want any) {
	t.Helper()
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%s = %v, want %v", what, got, want)
	}
}

// One request marks only what the reader's own history shows and what the
// request lists. Each sender gets one event, about their messages only.
func TestReadBatch_GroupAppliesEveryAccessRulePerMessage(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	service := NewPresenceService(f.repo, rbac.NewRepository(f.repo.pool))
	reader, other := f.blocker, seedUser(t, f.repo, "batch-other-student")
	seedMember(t, f.repo, f.circle, other, "student", f.joined)
	at := func(minute int) time.Time { return f.joined.Add(time.Duration(minute) * time.Minute) }

	beforeJoin := seedMessage(t, f.repo, f.teacher, &f.circle, nil, at(-1), "before the reader joined")
	teacherOld := seedMessage(t, f.repo, f.teacher, &f.circle, nil, at(1), "teacher, old")
	otherOnly := seedMessage(t, f.repo, other, &f.circle, nil, at(2), "another student")
	notLoaded := seedMessage(t, f.repo, f.teacher, &f.circle, nil, at(3), "between the others, never loaded")
	deleted := seedMessage(t, f.repo, f.teacher, &f.circle, nil, at(4), "deleted")
	fromBlocked := seedMessage(t, f.repo, f.blocked, &f.circle, nil, at(5), "from a blocked person")
	own := seedMessage(t, f.repo, reader, &f.circle, nil, at(6), "own")
	teacherNew := seedMessage(t, f.repo, f.teacher, &f.circle, nil, at(7), "teacher, new")
	direct := seedMessage(t, f.repo, f.teacher, nil, &reader, at(8), "direct")
	otherCircle := seedCircle(t, f.repo, "Batch Other Circle", f.teacher)
	seedMember(t, f.repo, otherCircle, reader, "student", f.joined)
	elsewhere := seedMessage(t, f.repo, f.teacher, &otherCircle, nil, at(9), "in another circle")
	if _, err := f.repo.pool.Exec(ctx, `UPDATE messages SET deleted_at = NOW() WHERE id = $1`, deleted); err != nil {
		t.Fatalf("delete message: %v", err)
	}
	if err := f.safety.Block(ctx, reader, f.blocked); err != nil {
		t.Fatalf("block: %v", err)
	}

	listed := []uuid.UUID{beforeJoin, teacherOld, otherOnly, deleted, fromBlocked, own, teacherNew, teacherNew, direct, elsewhere, uuid.New()}
	for attempt := 1; attempt <= 2; attempt++ {
		if err := service.MarkGroupMessagesRead(ctx, reader, f.circle, listed...); err != nil {
			t.Fatalf("mark attempt %d: %v", attempt, err)
		}
		assertIDs(t, "read marks", readMarks(t, f.repo, reader), map[uuid.UUID]bool{teacherOld: true, otherOnly: true, teacherNew: true})
		assertIDs(t, "read events", readEvents(t, f.repo), map[uuid.UUID]int{teacherNew: 1, otherOnly: 1})
	}
	assertIDs(t, "teacher's batch", batchIDs(t, f.repo, teacherNew, reader), []uuid.UUID{teacherNew, teacherOld})
	assertIDs(t, "other student's batch", batchIDs(t, f.repo, otherOnly, reader), []uuid.UUID{otherOnly})

	// A later request is a batch of its own.
	if err := service.MarkGroupMessagesRead(ctx, reader, f.circle, notLoaded, teacherOld); err != nil {
		t.Fatalf("mark an older page: %v", err)
	}
	assertIDs(t, "second batch", batchIDs(t, f.repo, notLoaded, reader), []uuid.UUID{notLoaded})
	assertIDs(t, "first batch after the second", batchIDs(t, f.repo, teacherNew, reader), []uuid.UUID{teacherNew, teacherOld})
}

func TestReadBatch_GroupStoresNothingWhenNothingMayBeMarked(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	service := NewPresenceService(f.repo, rbac.NewRepository(f.repo.pool))
	first := seedMessage(t, f.repo, f.teacher, &f.circle, nil, f.joined.Add(time.Minute), "one")
	second := seedMessage(t, f.repo, f.blocked, &f.circle, nil, f.joined.Add(2*time.Minute), "two")

	if err := f.safety.Block(ctx, f.blocker, f.blocked); err != nil {
		t.Fatalf("block: %v", err)
	}
	if err := service.MarkGroupMessagesRead(ctx, f.blocker, f.circle, second); !errors.Is(err, ErrMessageNotVisible) {
		t.Fatalf("only a blocked person's message = %v, want ErrMessageNotVisible", err)
	}
	if err := service.MarkGroupMessagesRead(ctx, f.outsider, f.circle, first, second); !errors.Is(err, ErrCircleNotVisible) {
		t.Fatalf("outsider = %v, want ErrCircleNotVisible", err)
	}
	if _, err := f.repo.pool.Exec(ctx, `UPDATE circles SET is_archived = TRUE WHERE id = $1`, f.circle); err != nil {
		t.Fatalf("archive: %v", err)
	}
	if err := service.MarkGroupMessagesRead(ctx, f.blocker, f.circle, first, second); !errors.Is(err, ErrCircleArchived) {
		t.Fatalf("archived circle = %v, want ErrCircleArchived", err)
	}
	if n := countRows(t, f.repo, `SELECT COUNT(*) FROM message_reads`); n != 0 {
		t.Fatalf("read facts = %d, want 0", n)
	}
}

func TestReadBatch_DirectAppliesEveryAccessRulePerMessage(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	service := NewPresenceService(f.repo, rbac.NewRepository(f.repo.pool))
	reader := f.blocker
	// The pair shares two circles, so the pair check matches twice.
	second := seedCircle(t, f.repo, "Batch Second Circle", f.teacher)
	seedMember(t, f.repo, second, f.teacher, "teacher", f.joined)
	seedMember(t, f.repo, second, reader, "student", f.joined)
	at := func(minute int) time.Time { return f.joined.Add(time.Duration(minute) * time.Minute) }

	older := seedMessage(t, f.repo, f.teacher, nil, &reader, at(1), "older")
	newer := seedMessage(t, f.repo, f.teacher, nil, &reader, at(2), "newer")
	notListed := seedMessage(t, f.repo, f.teacher, nil, &reader, at(3), "never loaded")
	deleted := seedMessage(t, f.repo, f.teacher, nil, &reader, at(4), "deleted")
	own := seedMessage(t, f.repo, reader, nil, &f.teacher, at(5), "own")
	toAnother := seedMessage(t, f.repo, f.teacher, nil, &f.blocked, at(6), "to another student")
	group := seedMessage(t, f.repo, f.teacher, &f.circle, nil, at(7), "in the circle")
	fromStudent := seedMessage(t, f.repo, f.blocked, nil, &reader, at(8), "student to student")
	if _, err := f.repo.pool.Exec(ctx, `UPDATE messages SET deleted_at = NOW() WHERE id = $1`, deleted); err != nil {
		t.Fatalf("delete message: %v", err)
	}

	listed := []uuid.UUID{older, newer, deleted, own, toAnother, group, fromStudent}
	for attempt := 1; attempt <= 2; attempt++ {
		if err := service.MarkDirectMessagesRead(ctx, reader, f.teacher, listed...); err != nil {
			t.Fatalf("mark attempt %d: %v", attempt, err)
		}
		assertIDs(t, "read marks", readMarks(t, f.repo, reader), map[uuid.UUID]bool{older: true, newer: true})
		assertIDs(t, "read events", readEvents(t, f.repo), map[uuid.UUID]int{newer: 1})
	}
	assertIDs(t, "batch", batchIDs(t, f.repo, newer, reader), []uuid.UUID{newer, older})

	if err := service.MarkDirectMessagesRead(ctx, reader, f.blocked, fromStudent); !errors.Is(err, ErrDMNotEligible) {
		t.Fatalf("two students = %v, want ErrDMNotEligible", err)
	}
	// A block by either of the two stops the marks.
	for _, pair := range [][2]uuid.UUID{{reader, f.teacher}, {f.teacher, reader}} {
		if err := f.safety.Block(ctx, pair[0], pair[1]); err != nil {
			t.Fatalf("block: %v", err)
		}
		if err := service.MarkDirectMessagesRead(ctx, reader, f.teacher, notListed); !errors.Is(err, ErrDMNotEligible) {
			t.Fatalf("blocked pair = %v, want ErrDMNotEligible", err)
		}
		if err := f.safety.Unblock(ctx, pair[0], pair[1]); err != nil {
			t.Fatalf("unblock: %v", err)
		}
	}
	if _, err := f.repo.pool.Exec(ctx, `UPDATE circles SET is_archived = TRUE`); err != nil {
		t.Fatalf("archive: %v", err)
	}
	if err := service.MarkDirectMessagesRead(ctx, reader, f.teacher, notListed); !errors.Is(err, ErrDMNotEligible) {
		t.Fatalf("archived circles = %v, want ErrDMNotEligible", err)
	}
}

// The sender hears live about the whole request, but not about a message
// deleted since, nor about one from before they rejoined. The event survives
// the deletion of the message it was stored with.
func TestReadBatch_LiveEventListsWhatTheSenderMayStillSee(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	membership := rbac.NewRepository(f.repo.pool)
	service := NewPresenceService(f.repo, membership)
	messages := make([]uuid.UUID, 4)
	for i := range messages {
		messages[i] = seedMessage(t, f.repo, f.teacher, &f.circle, nil, f.joined.Add(time.Duration(i+1)*time.Minute), "lesson")
	}
	if err := service.MarkGroupMessagesRead(ctx, f.blocker, f.circle, messages...); err != nil {
		t.Fatalf("mark: %v", err)
	}
	if _, err := f.repo.pool.Exec(ctx, `UPDATE messages SET deleted_at = NOW() WHERE id = $1`, messages[3]); err != nil {
		t.Fatalf("delete newest: %v", err)
	}
	if _, err := f.repo.pool.Exec(ctx, `UPDATE circle_members SET joined_at = $1 WHERE circle_id = $2 AND user_id = $3`, f.joined.Add(90*time.Second), f.circle, f.teacher); err != nil {
		t.Fatalf("sender rejoins: %v", err)
	}

	tickets := realtime.NewTicketService(membership)
	hub := realtime.NewHub(tickets, nil)
	server := httptest.NewServer(hub)
	defer server.Close()
	ticket, err := tickets.IssueForSession(ctx, f.teacher.String(), uuid.NewString())
	if err != nil {
		t.Fatalf("issue ticket: %v", err)
	}
	conn := dialProjectorClient(t, server, ticket.Token)
	defer func() { _ = conn.Close() }()
	projector := NewRealtimeProjector(membership, hub, validProjectorSession)
	projector.SetReadBatchLoader(f.repo.FindReadBatch)
	if err := NewOutboxDispatcher(NewPGOutboxStore(f.repo), projector, nil, nil, nil, nil).DispatchDue(ctx, 10); err != nil {
		t.Fatalf("dispatch: %v", err)
	}
	payload, _ := readProjectorJSON(t, conn)["payload"].(map[string]any)
	assertIDs(t, "message_id", payload["message_id"], any(messages[2].String()))
	assertIDs(t, "message_ids", payload["message_ids"], any([]any{messages[2].String(), messages[1].String()}))
	assertNoProjectorEvent(t, conn)
	if n := countRows(t, f.repo, `SELECT COUNT(*) FROM chat_event_outbox WHERE delivered_at IS NULL`); n != 0 {
		t.Fatalf("undelivered events = %d, want 0", n)
	}
}

// A mark further back than the 500 messages the event lookup covers is stored,
// but the live event leaves it out.
func TestReadBatch_LookupCoversOnlyTheLast500Messages(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	service := NewPresenceService(f.repo, rbac.NewRepository(f.repo.pool))
	outside := seedMessage(t, f.repo, f.teacher, &f.circle, nil, f.joined.Add(time.Second), "501st")
	edge := seedMessage(t, f.repo, f.teacher, &f.circle, nil, f.joined.Add(2*time.Second), "500th")
	if _, err := f.repo.pool.Exec(ctx, `
		INSERT INTO messages (sender_id, circle_id, idempotency_key, message_type, content, sent_at)
		SELECT $1, $2, 'between-' || n, 'text', 'between', $3::timestamptz + n * INTERVAL '1 second'
		FROM generate_series(1, 498) AS n`, f.teacher, f.circle, f.joined.Add(2*time.Second)); err != nil {
		t.Fatalf("seed messages between: %v", err)
	}
	newest := seedMessage(t, f.repo, f.teacher, &f.circle, nil, f.joined.Add(30*time.Minute), "newest")

	if err := service.MarkGroupMessagesRead(ctx, f.blocker, f.circle, outside, edge, newest); err != nil {
		t.Fatalf("mark: %v", err)
	}
	assertIDs(t, "read marks", readMarks(t, f.repo, f.blocker), map[uuid.UUID]bool{outside: true, edge: true, newest: true})
	assertIDs(t, "batch", batchIDs(t, f.repo, newest, f.blocker), []uuid.UUID{newest, edge})
}

// An account erasure locks a person's messages in another order than a read
// request. The reader still gets the marks.
func TestReadBatch_SurvivesADeadlockWithADeletion(t *testing.T) {
	f := newSafetyFixture(t)
	ctx := context.Background()
	service := NewPresenceService(f.repo, rbac.NewRepository(f.repo.pool))
	older := seedMessage(t, f.repo, f.teacher, &f.circle, nil, f.joined.Add(time.Minute), "older")
	newer := seedMessage(t, f.repo, f.teacher, &f.circle, nil, f.joined.Add(2*time.Minute), "newer")
	deletion, err := f.repo.pool.Begin(ctx)
	if err != nil {
		t.Fatalf("begin deletion: %v", err)
	}
	defer func() { _ = deletion.Rollback(ctx) }()
	const lock = `SELECT 1 FROM messages WHERE id = $1 FOR UPDATE`
	if _, err := deletion.Exec(ctx, lock, older); err != nil {
		t.Fatalf("lock older: %v", err)
	}

	marked := make(chan error, 1)
	go func() { marked <- service.MarkGroupMessagesRead(ctx, f.blocker, f.circle, older, newer) }()
	// The reader holds the newer message and waits for the older one.
	const waiting = `SELECT COUNT(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'`
	for deadline := time.Now().Add(5 * time.Second); countRows(t, f.repo, waiting) == 0; time.Sleep(5 * time.Millisecond) {
		if time.Now().After(deadline) {
			t.Fatal("the reader never waited for the locked message")
		}
	}
	// The reader waited first, so PostgreSQL cancels the reader.
	if _, err := deletion.Exec(ctx, lock, newer); err != nil {
		t.Fatalf("lock newer: %v", err)
	}
	if err := deletion.Commit(ctx); err != nil {
		t.Fatalf("commit deletion: %v", err)
	}
	if err := <-marked; err != nil {
		t.Fatalf("mark after a deadlock: %v", err)
	}
	assertIDs(t, "read marks", readMarks(t, f.repo, f.blocker), map[uuid.UUID]bool{older: true, newer: true})
	assertIDs(t, "read events", readEvents(t, f.repo), map[uuid.UUID]int{newer: 1})
}
