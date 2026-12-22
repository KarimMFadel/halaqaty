//go:build integration

package queue

import (
	"context"
	"testing"
	"time"
)

func activePrompt(t *testing.T, repo *Repository, round string) (string, string) {
	t.Helper()
	var id, recipient string
	if err := repo.pool.QueryRow(context.Background(), `SELECT i.projected_event_id::text,i.recipient_id::text FROM queue_prompt_occurrence_index i JOIN queue_event_outbox o ON o.event_id=i.parent_event_id WHERE o.round_id=$1::uuid AND i.prompt_type='queue.next_soon' AND i.invalidated_at IS NULL`, round).Scan(&id, &recipient); err != nil {
		t.Fatal(err)
	}
	return id, recipient
}

func assertInvalidated(t *testing.T, repo *Repository, id string) {
	t.Helper()
	fact, err := repo.ResolvePromptOccurrence(context.Background(), id)
	if err != nil || fact.InvalidatedAt == nil {
		t.Fatalf("occurrence remains active: %+v %v", fact, err)
	}
}

func TestOccurrenceManualApprovalChangesNext(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 3)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	old, student := activePrompt(t, f.repo, f.round.ID)
	request, err := NewOptOutService(f.repo).Request(ctx, f.session, student)
	if err != nil {
		t.Fatal(err)
	}
	unchanged, _ := activePrompt(t, f.repo, f.round.ID)
	if unchanged != old {
		t.Fatal("pending request changed next occurrence")
	}
	if _, err := NewOptOutService(f.repo).Decide(ctx, request.Request.ID, f.teacher, OptOutRequestStatusApproved, request.Entry.Version); err != nil {
		t.Fatal(err)
	}
	assertInvalidated(t, f.repo, old)
	replacement, recipient := activePrompt(t, f.repo, f.round.ID)
	if replacement == old || recipient == student {
		t.Fatal("approval did not produce a different next occurrence")
	}
}

func TestOccurrenceCompletionKeepsNextAndSkipReplacesIt(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	turns := NewTurnService(f.repo)
	round, err := turns.Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatal(err)
	}
	old, student := activePrompt(t, f.repo, f.round.ID)
	started, err := turns.Start(ctx, *round.SelectedEntryID, 1, f.teacher)
	if err != nil {
		t.Fatal(err)
	}
	grade := GradeExcellent
	if _, err = turns.Complete(ctx, started.ID, started.Version, f.teacher, &grade, nil, nil); err != nil {
		t.Fatal(err)
	}
	same, _ := activePrompt(t, f.repo, f.round.ID)
	if same != old {
		t.Fatal("completion changed unchanged next")
	}
	entry := f.entryFor(t, student)
	if _, err = turns.Skip(ctx, entry.ID, entry.Version, f.teacher); err != nil {
		t.Fatal(err)
	}
	assertInvalidated(t, f.repo, old)
	replacement, recipient := activePrompt(t, f.repo, f.round.ID)
	if replacement == old || recipient == student {
		t.Fatal("skip did not replace next")
	}
}

func TestOccurrenceLateJoinCreatesNextOnlyWhenNoneExists(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 1)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	joined := qSeedUser(t, f.repo, "occurrence-late")
	var circle string
	if err := f.repo.pool.QueryRow(ctx, `SELECT circle_id::text FROM sessions WHERE id=$1::uuid`, f.session).Scan(&circle); err != nil {
		t.Fatal(err)
	}
	qSeedMember(t, f.repo, circle, joined, "student", time.Now().UTC())
	rounds := NewRoundService(f.repo)
	if err := rounds.AppendLateJoiner(ctx, f.session, joined); err != nil {
		t.Fatal(err)
	}
	id, recipient := activePrompt(t, f.repo, f.round.ID)
	if recipient != joined {
		t.Fatalf("late join recipient %s", recipient)
	}
	if err := rounds.AppendLateJoiner(ctx, f.session, joined); err != nil {
		t.Fatal(err)
	}
	again, _ := activePrompt(t, f.repo, f.round.ID)
	if again != id {
		t.Fatal("duplicate late join changed prompt")
	}
}

func TestOccurrencePreparedReorderHasEmptyFacts(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 2)
	prepared := qCreateRound(t, f.repo, f.session, f.teacher, "prepared", nil)
	state, err := f.repo.LoadQueueState(ctx, f.round.ID, Viewer{IsManager: true})
	if err != nil {
		t.Fatal(err)
	}
	students := []string{state.Entries[1].StudentID, state.Entries[0].StudentID}
	if _, err := NewRoundService(f.repo).Reorder(ctx, prepared.ID, f.teacher, prepared.Version, students); err != nil {
		t.Fatal(err)
	}
	var n int
	if err := f.repo.pool.QueryRow(ctx, `SELECT jsonb_array_length(event_metadata->'prompt_occurrences') FROM queue_event_outbox WHERE round_id=$1::uuid AND event_type='queue.reordered'`, prepared.ID).Scan(&n); err != nil || n != 0 {
		t.Fatalf("prepared reorder prompts %d: %v", n, err)
	}
}

func TestOccurrenceResetActivationFailurePreservesFirstTransaction(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	if _, err := f.repo.pool.Exec(ctx, `UPDATE sessions SET queue_population_policy='all_active_students' WHERE id=$1::uuid`, f.session); err != nil {
		t.Fatal(err)
	}
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	old, _ := activePrompt(t, f.repo, f.round.ID)
	_, err := f.repo.pool.Exec(ctx, `CREATE FUNCTION reject_test_activation() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'test activation failure'; END $$;
 CREATE TRIGGER reject_test_activation BEFORE UPDATE ON recitation_queue FOR EACH ROW WHEN (OLD.lifecycle = 'prepared' AND NEW.lifecycle = 'active') EXECUTE FUNCTION reject_test_activation()`)
	if err != nil {
		t.Fatal(err)
	}
	rounds := NewRoundService(f.repo)
	_, err = rounds.Reset(ctx, PrepareRoundInput{SessionID: f.session, Type: RoundTypeRevision, SurahID: 1, FromAyah: 1, ToAyah: 7, CreatedBy: f.teacher}, rsCurrentVersion(t, f.repo, f.session))
	if err == nil {
		t.Fatal("expected activation failure")
	}
	assertInvalidated(t, f.repo, old)
	var finalizedCount, activeCount int
	if err := f.repo.pool.QueryRow(ctx, `SELECT jsonb_array_length(event_metadata->'prompt_occurrences') FROM queue_event_outbox WHERE round_id=$1::uuid AND event_type='queue.round_finalized'`, f.round.ID).Scan(&finalizedCount); err != nil {
		t.Fatal(err)
	}
	if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index i JOIN queue_event_outbox o ON o.event_id=i.parent_event_id WHERE o.session_id=$1::uuid AND i.prompt_type='queue.next_soon' AND i.invalidated_at IS NULL`, f.session).Scan(&activeCount); err != nil {
		t.Fatal(err)
	}
	if finalizedCount != 0 || activeCount != 0 {
		t.Fatalf("after failed activation finalization prompts=%d active=%d", finalizedCount, activeCount)
	}
	if _, err := f.repo.pool.Exec(ctx, `DROP TRIGGER reject_test_activation ON recitation_queue`); err != nil {
		t.Fatal(err)
	}
	if err := rounds.ActivateIfNeeded(ctx, f.session); err != nil {
		t.Fatal(err)
	}
	var successor string
	if err := f.repo.pool.QueryRow(ctx, `SELECT id::text FROM recitation_queue WHERE session_id=$1::uuid AND lifecycle='active'`, f.session).Scan(&successor); err != nil {
		t.Fatal(err)
	}
	fresh, _ := activePrompt(t, f.repo, successor)
	if fresh == old {
		t.Fatal("successor reused old occurrence")
	}
}
