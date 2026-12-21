//go:build integration

package queue

import (
	"context"
	"encoding/json"
	"errors"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

func TestPromptOccurrenceReentryAndUnchangedNext(t *testing.T) {
	ctx := context.Background()
	repo := newQueueRepository(t)
	teacher := qSeedUser(t, repo, "occurrence-teacher")
	first := qSeedUser(t, repo, "occurrence-first")
	second := qSeedUser(t, repo, "occurrence-second")
	third := qSeedUser(t, repo, "occurrence-third")
	circle := qSeedCircle(t, repo, teacher)
	for _, user := range []string{first, second, third} {
		qSeedMember(t, repo, circle, user, "student", time.Now().UTC())
	}
	qSeedMember(t, repo, circle, teacher, "teacher", time.Now().UTC())
	session := qInsertSession(t, repo, circle, teacher, "managers_and_student")
	if _, err := repo.pool.Exec(ctx, `UPDATE sessions SET status='active' WHERE id=$1::uuid`, session); err != nil {
		t.Fatal(err)
	}
	round := qCreateRound(t, repo, session, teacher, "active", []string{first, second, third})
	turns := NewTurnService(repo)
	advanced, err := turns.Advance(ctx, round.ID, round.Version)
	if err != nil {
		t.Fatal(err)
	}
	var originalID, secondEntry string
	if err := repo.pool.QueryRow(ctx, `SELECT projected_event_id::text, queue_entry_id::text FROM queue_prompt_occurrence_index WHERE recipient_id=$1::uuid AND prompt_type='queue.next_soon'`, second).Scan(&originalID, &secondEntry); err != nil {
		t.Fatal(err)
	}
	fact, err := repo.ResolvePromptOccurrence(ctx, originalID)
	if err != nil || fact.RecipientID != second || fact.Position != 2 {
		t.Fatalf("original facts: %+v %v", fact, err)
	}
	if err := repo.WithTx(ctx, func(tx *Tx) error {
		return tx.InsertOutboxEvent(ctx, OutboxEvent{EventID: uuid.NewString(), SessionID: session, RoundID: round.ID, EventType: queueEventReordered, RoundVersion: 2, EventMetadata: json.RawMessage(`null`)})
	}); err == nil {
		t.Fatal("JSON null metadata was accepted")
	}
	eligible, err := repo.PromptOccurrenceEligible(ctx, originalID, second, session, "queue.next_soon")
	if err != nil || !eligible {
		t.Fatalf("original occurrence eligible = %v: %v", eligible, err)
	}
	if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1, teacher); err != nil {
		t.Fatal(err)
	}
	var count int
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE recipient_id=$1::uuid AND prompt_type='queue.next_soon'`, second).Scan(&count); err != nil || count != 1 {
		t.Fatalf("unchanged next occurrences = %d, %v", count, err)
	}
	rollback := errors.New("rollback test")
	rolledBackID := uuid.NewString()
	err = repo.WithTx(ctx, func(tx *Tx) error {
		if _, err := tx.LockRound(ctx, round.ID); err != nil {
			return err
		}
		if err := tx.RepositionEntry(ctx, round.ID, secondEntry, 3); err != nil {
			return err
		}
		if err := tx.InsertOutboxEvent(ctx, OutboxEvent{EventID: rolledBackID, SessionID: session, RoundID: round.ID, EventType: queueEventReordered, RoundVersion: 4, EventMetadata: json.RawMessage(`{"order_kind":"entry_move"}`)}); err != nil {
			return err
		}
		var newOccurrences, position int
		if err := tx.tx.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE parent_event_id=$1::uuid`, rolledBackID).Scan(&newOccurrences); err != nil {
			return err
		}
		if err := tx.tx.QueryRow(ctx, `SELECT position FROM recitation_queue_entries WHERE id=$1::uuid`, secondEntry).Scan(&position); err != nil {
			return err
		}
		if newOccurrences != 1 || position != 3 {
			t.Fatalf("transaction before rollback: new occurrences=%d position=%d", newOccurrences, position)
		}
		return rollback
	})
	if !errors.Is(err, rollback) {
		t.Fatalf("rollback transaction: %v", err)
	}
	var rolledBackCount int
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_event_outbox WHERE event_id=$1::uuid`, rolledBackID).Scan(&rolledBackCount); err != nil || rolledBackCount != 0 {
		t.Fatalf("rolled-back parent count = %d: %v", rolledBackCount, err)
	}
	var rolledBackOccurrences, position int
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE parent_event_id=$1::uuid`, rolledBackID).Scan(&rolledBackOccurrences); err != nil || rolledBackOccurrences != 0 {
		t.Fatalf("rolled-back occurrences = %d: %v", rolledBackOccurrences, err)
	}
	if err := repo.pool.QueryRow(ctx, `SELECT position FROM recitation_queue_entries WHERE id=$1::uuid`, secondEntry).Scan(&position); err != nil || position != 2 {
		t.Fatalf("rolled-back position = %d: %v", position, err)
	}
	beforeMove, err := repo.ResolvePromptOccurrence(ctx, originalID)
	if err != nil || beforeMove.InvalidatedAt != nil {
		t.Fatalf("rollback retained invalidation: %+v %v", beforeMove, err)
	}
	rounds := NewRoundService(repo)
	if _, err := rounds.Move(ctx, secondEntry, 3, 3); err != nil {
		t.Fatal(err)
	}
	old, err := repo.ResolvePromptOccurrence(ctx, originalID)
	if err != nil || old.InvalidatedAt == nil {
		t.Fatalf("old occurrence not invalidated: %+v %v", old, err)
	}
	invalidatedAt := *old.InvalidatedAt
	if _, err := rounds.Move(ctx, secondEntry, 4, 2); err != nil {
		t.Fatal(err)
	}
	var newID string
	if err := repo.pool.QueryRow(ctx, `SELECT projected_event_id::text FROM queue_prompt_occurrence_index WHERE recipient_id=$1::uuid AND prompt_type='queue.next_soon' AND invalidated_at IS NULL`, second).Scan(&newID); err != nil {
		t.Fatal(err)
	}
	if newID == originalID {
		t.Fatal("reentry reused invalidated occurrence")
	}
	eligible, err = repo.PromptOccurrenceEligible(ctx, newID, second, session, "queue.next_soon")
	if err != nil || !eligible {
		t.Fatalf("new occurrence not eligible after reentry: %v %v", eligible, err)
	}
	if _, err := rounds.Move(ctx, secondEntry, 5, 3); err != nil {
		t.Fatal(err)
	}
	old, err = repo.ResolvePromptOccurrence(ctx, originalID)
	if err != nil || old.InvalidatedAt == nil || !old.InvalidatedAt.Equal(invalidatedAt) {
		t.Fatalf("later transition changed original invalidation time: %+v %v", old, err)
	}
	stale, err := repo.PromptOccurrenceEligible(ctx, originalID, second, session, "queue.next_soon")
	if err != nil || stale {
		t.Fatalf("stale occurrence eligible: %v %v", stale, err)
	}
}

func TestConcurrentMoveRetryPreservesOneNextOccurrence(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	advanced, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatal(err)
	}
	var oldID, entryID string
	if err := f.repo.pool.QueryRow(ctx, `SELECT projected_event_id::text, queue_entry_id::text FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon' AND invalidated_at IS NULL`).Scan(&oldID, &entryID); err != nil {
		t.Fatal(err)
	}
	moves := NewRoundService(f.repo)
	// Hold the first move inside its entry update after it has locked the session.
	blocker, err := f.repo.pool.Acquire(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer blocker.Release()
	if _, err := blocker.Exec(ctx, `SELECT pg_advisory_lock(hashtextextended(current_schema(), 0))`); err != nil {
		t.Fatal(err)
	}
	moveCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
	var workers sync.WaitGroup
	defer func() {
		cancel()
		cleanupCtx, cleanupCancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cleanupCancel()
		if _, err := blocker.Exec(cleanupCtx, `SELECT pg_advisory_unlock(hashtextextended(current_schema(), 0))`); err != nil {
			t.Errorf("release advisory lock: %v", err)
		}
		done := make(chan struct{})
		go func() { workers.Wait(); close(done) }()
		select {
		case <-done:
		case <-cleanupCtx.Done():
			t.Error("move workers did not finish during cleanup")
		}
	}()
	if _, err := f.repo.pool.Exec(ctx, `CREATE FUNCTION pause_queue_move() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(current_schema(), 0)); RETURN NEW; END $$;
		CREATE TRIGGER pause_queue_move BEFORE UPDATE ON recitation_queue_entries FOR EACH ROW EXECUTE FUNCTION pause_queue_move()`); err != nil {
		t.Fatal(err)
	}
	var blockerPID int
	if err := blocker.QueryRow(ctx, `SELECT pg_backend_pid()`).Scan(&blockerPID); err != nil {
		t.Fatal(err)
	}
	results := make(chan error, 2)
	move := func() {
		defer workers.Done()
		_, err := moves.Move(moveCtx, entryID, advanced.Version, 3)
		results <- err
	}
	waitForBlocked := func(blockingPID int) int {
		t.Helper()
		for {
			var pid int
			err := f.repo.pool.QueryRow(moveCtx, `SELECT pid FROM pg_stat_activity WHERE $1 = ANY(pg_blocking_pids(pid)) LIMIT 1`, blockingPID).Scan(&pid)
			if err == nil {
				return pid
			}
			if !errors.Is(err, pgx.ErrNoRows) {
				t.Fatalf("find blocked move: %v", err)
			}
			select {
			case <-moveCtx.Done():
				t.Fatal("move did not block before timeout")
			case <-time.After(10 * time.Millisecond):
			}
		}
	}
	workers.Add(1)
	go move()
	firstPID := waitForBlocked(blockerPID)
	workers.Add(1)
	go move()
	waitForBlocked(firstPID)
	if _, err := blocker.Exec(ctx, `SELECT pg_advisory_unlock(hashtextextended(current_schema(), 0))`); err != nil {
		t.Fatal(err)
	}
	first, second := <-results, <-results
	if first != nil {
		first, second = second, first
	}
	var stale *QueueError
	if first != nil || !errors.As(second, &stale) || stale.Code != QueueErrorCodeStaleVersion {
		t.Fatalf("concurrent moves: %v, %v; want one success and one stale version", first, second)
	}
	var replacementID string
	if err := f.repo.pool.QueryRow(ctx, `SELECT projected_event_id::text FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon' AND invalidated_at IS NULL`).Scan(&replacementID); err != nil {
		t.Fatal(err)
	}
	if _, err := moves.Move(ctx, entryID, advanced.Version+1, 3); err != nil {
		t.Fatalf("retry move: %v", err)
	}
	old, err := f.repo.ResolvePromptOccurrence(ctx, oldID)
	if err != nil || old.InvalidatedAt == nil {
		t.Fatalf("original occurrence not invalidated: %+v %v", old, err)
	}
	var activeID string
	var total int
	if err := f.repo.pool.QueryRow(ctx, `SELECT count(*), max(projected_event_id::text) FILTER (WHERE invalidated_at IS NULL) FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon'`).Scan(&total, &activeID); err != nil {
		t.Fatal(err)
	}
	if total != 2 || activeID != replacementID || activeID == oldID {
		t.Fatalf("after retry: total=%d active=%s replacement=%s original=%s", total, activeID, replacementID, oldID)
	}
}

func TestConcurrentStartCreatesOneTurnOccurrence(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	advanced, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatal(err)
	}
	turns := NewTurnService(f.repo)
	ready := make(chan struct{}, 2)
	start := make(chan struct{})
	results := make(chan error, 2)
	var workers sync.WaitGroup
	for i := 0; i < 2; i++ {
		workers.Add(1)
		go func() {
			defer workers.Done()
			ready <- struct{}{}
			<-start
			_, err := turns.Start(ctx, *advanced.SelectedEntryID, 1, f.teacher)
			results <- err
		}()
	}
	<-ready
	<-ready
	close(start)
	workers.Wait()
	close(results)
	succeeded := 0
	var loserErr error
	for err := range results {
		if err == nil {
			succeeded++
		} else if loserErr == nil {
			loserErr = err
		} else {
			t.Fatalf("unexpected extra concurrent start error: %v", err)
		}
	}
	if succeeded != 1 {
		t.Fatalf("concurrent starts succeeded %d times, want one", succeeded)
	}
	var queueErr *QueueError
	if !errors.As(loserErr, &queueErr) || queueErr.Code != QueueErrorCodeStaleVersion {
		t.Fatalf("losing concurrent start error = %v, want stale-version QueueError", loserErr)
	}
	var turnPrompts, activeNext int
	if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE prompt_type='queue.your_turn' AND queue_entry_id=$1::uuid`, *advanced.SelectedEntryID).Scan(&turnPrompts); err != nil {
		t.Fatal(err)
	}
	if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon' AND invalidated_at IS NULL`).Scan(&activeNext); err != nil {
		t.Fatal(err)
	}
	if turnPrompts != 1 || activeNext != 1 {
		t.Fatalf("concurrent start produced turn prompts=%d active next=%d, want one each", turnPrompts, activeNext)
	}
}

func TestPromptOccurrenceResetFinalizesBeforeSuccessorActivation(t *testing.T) {
	ctx := context.Background()
	repo := newQueueRepository(t)
	teacher := qSeedUser(t, repo, "occurrence-reset-teacher")
	first := qSeedUser(t, repo, "occurrence-reset-first")
	second := qSeedUser(t, repo, "occurrence-reset-second")
	circle := qSeedCircle(t, repo, teacher)
	for _, member := range []struct{ id, role string }{{teacher, "teacher"}, {first, "student"}, {second, "student"}} {
		qSeedMember(t, repo, circle, member.id, member.role, time.Now().UTC().Add(-time.Hour))
	}
	session := qInsertSession(t, repo, circle, teacher, "managers_and_student")
	if _, err := repo.pool.Exec(ctx, `UPDATE sessions SET status='active', queue_population_policy='all_active_students' WHERE id=$1::uuid`, session); err != nil {
		t.Fatal(err)
	}
	round := qCreateRound(t, repo, session, teacher, "active", []string{first, second})
	if _, err := NewTurnService(repo).Advance(ctx, round.ID, round.Version); err != nil {
		t.Fatal(err)
	}
	var oldID string
	if err := repo.pool.QueryRow(ctx, `SELECT projected_event_id::text FROM queue_prompt_occurrence_index WHERE recipient_id=$1::uuid AND invalidated_at IS NULL`, second).Scan(&oldID); err != nil {
		t.Fatal(err)
	}
	successor, err := NewRoundService(repo).Reset(ctx, PrepareRoundInput{SessionID: session, Type: RoundTypeRevision, SurahID: 1, FromAyah: 1, ToAyah: 7, CreatedBy: teacher}, rsCurrentVersion(t, repo, session))
	if err != nil {
		t.Fatal(err)
	}
	old, err := repo.ResolvePromptOccurrence(ctx, oldID)
	if err != nil || old.InvalidatedAt == nil {
		t.Fatalf("old occurrence not invalidated: %+v %v", old, err)
	}
	var finalCount, activationCount int
	if err := repo.pool.QueryRow(ctx, `SELECT jsonb_array_length(event_metadata->'prompt_occurrences') FROM queue_event_outbox WHERE round_id=$1::uuid AND event_type='queue.round_finalized'`, round.ID).Scan(&finalCount); err != nil {
		t.Fatal(err)
	}
	if err := repo.pool.QueryRow(ctx, `SELECT jsonb_array_length(event_metadata->'prompt_occurrences') FROM queue_event_outbox WHERE round_id=$1::uuid AND event_type='queue.round_started'`, successor.ID).Scan(&activationCount); err != nil {
		t.Fatal(err)
	}
	if finalCount != 0 || activationCount != 1 {
		t.Fatalf("reset finalization/activation prompt counts = %d/%d", finalCount, activationCount)
	}
}

func TestAutoOptOutInvalidatesNextPromptAndCreatesReplacement(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	var oldID, student string
	if err := f.repo.pool.QueryRow(ctx, `SELECT projected_event_id::text, recipient_id::text FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon' AND invalidated_at IS NULL`).Scan(&oldID, &student); err != nil {
		t.Fatal(err)
	}
	if _, err := NewOptOutService(f.repo).Request(ctx, f.session, student); err != nil {
		t.Fatal(err)
	}
	old, err := f.repo.ResolvePromptOccurrence(ctx, oldID)
	if err != nil || old.InvalidatedAt == nil {
		t.Fatalf("old prompt not invalidated: %+v %v", old, err)
	}
	var replacement int
	if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon' AND invalidated_at IS NULL AND recipient_id<>$1::uuid`, student).Scan(&replacement); err != nil || replacement != 1 {
		t.Fatalf("replacement count %d: %v", replacement, err)
	}
}
