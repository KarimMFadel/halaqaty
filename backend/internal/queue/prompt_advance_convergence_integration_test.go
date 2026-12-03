//go:build integration

package queue

import (
	"context"
	"testing"
)

func TestAdvanceReplacingSelectionInvalidatesAndReplacesNext(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	turns := NewTurnService(f.repo)
	first, err := turns.Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatal(err)
	}
	old, recipient := activePrompt(t, f.repo, f.round.ID)
	if _, err := turns.Advance(ctx, f.round.ID, first.Version); err != nil {
		t.Fatal(err)
	}
	assertInvalidated(t, f.repo, old)
	replacement, nextRecipient := activePrompt(t, f.repo, f.round.ID)
	if replacement == old || nextRecipient == recipient {
		t.Fatalf("advance replacement=%s recipient=%s; old=%s recipient=%s", replacement, nextRecipient, old, recipient)
	}
	var count int
	if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon'`).Scan(&count); err != nil || count != 2 {
		t.Fatalf("next occurrence count=%d: %v", count, err)
	}
}

func TestSessionEndConvergenceInvalidatesNextWithoutReplacement(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	old, _ := activePrompt(t, f.repo, f.round.ID)
	if _, err := f.repo.pool.Exec(ctx, `UPDATE sessions SET status='ended' WHERE id=$1::uuid`, f.session); err != nil {
		t.Fatal(err)
	}
	if err := NewConvergence(f.repo, nil, nil).FinalizeSession(ctx, f.session); err != nil {
		t.Fatal(err)
	}
	assertInvalidated(t, f.repo, old)
	var count, active, facts int
	if err := f.repo.pool.QueryRow(ctx, `SELECT count(*), count(*) FILTER (WHERE invalidated_at IS NULL) FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon'`).Scan(&count, &active); err != nil {
		t.Fatal(err)
	}
	if err := f.repo.pool.QueryRow(ctx, `SELECT jsonb_array_length(event_metadata->'prompt_occurrences') FROM queue_event_outbox WHERE round_id=$1::uuid AND event_type='queue.round_finalized'`, f.round.ID).Scan(&facts); err != nil {
		t.Fatal(err)
	}
	if count != 1 || active != 0 || facts != 0 {
		t.Fatalf("after session end: total=%d active=%d captured=%d", count, active, facts)
	}
}
