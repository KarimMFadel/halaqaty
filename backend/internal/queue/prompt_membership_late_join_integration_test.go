//go:build integration

package queue

import (
	"context"
	"testing"
	"time"
)

func TestNextOccurrenceMembershipLossAndRestoration(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	id, recipient := activePrompt(t, f.repo, f.round.ID)
	var circle string
	if err := f.repo.pool.QueryRow(ctx, `SELECT circle_id::text FROM sessions WHERE id=$1::uuid`, f.session).Scan(&circle); err != nil {
		t.Fatal(err)
	}
	check := func(wantEligible bool) {
		t.Helper()
		eligible, err := f.repo.PromptOccurrenceEligible(ctx, id, recipient, f.session, "queue.next_soon")
		if err != nil || eligible != wantEligible {
			t.Fatalf("eligible=%v want=%v: %v", eligible, wantEligible, err)
		}
		fact, err := f.repo.ResolvePromptOccurrence(ctx, id)
		if err != nil || fact.InvalidatedAt != nil {
			t.Fatalf("original invalidated: %+v %v", fact, err)
		}
		var count int
		if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon'`).Scan(&count); err != nil || count != 1 {
			t.Fatalf("occurrence count=%d: %v", count, err)
		}
	}
	check(true)
	if _, err := f.repo.pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1::uuid AND user_id=$2::uuid`, circle, recipient); err != nil {
		t.Fatal(err)
	}
	check(false)
	qSeedMember(t, f.repo, circle, recipient, "student", time.Now().UTC())
	check(true)
}

func TestLateJoinWithNextPreservesOccurrenceAndCapturesEmptyFacts(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 2)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	original, _ := activePrompt(t, f.repo, f.round.ID)
	joined := qSeedUser(t, f.repo, "late-with-existing-next")
	var circle string
	if err := f.repo.pool.QueryRow(ctx, `SELECT circle_id::text FROM sessions WHERE id=$1::uuid`, f.session).Scan(&circle); err != nil {
		t.Fatal(err)
	}
	qSeedMember(t, f.repo, circle, joined, "student", time.Now().UTC())
	if err := NewRoundService(f.repo).AppendLateJoiner(ctx, f.session, joined); err != nil {
		t.Fatal(err)
	}
	current, _ := activePrompt(t, f.repo, f.round.ID)
	if current != original {
		t.Fatalf("next occurrence changed: got %s want %s", current, original)
	}
	var count, facts int
	if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon'`).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if err := f.repo.pool.QueryRow(ctx, `SELECT jsonb_array_length(o.event_metadata->'prompt_occurrences') FROM queue_event_outbox o JOIN recitation_queue_entries e ON e.id=o.resource_id WHERE e.queue_id=$1::uuid AND e.student_id=$2::uuid AND o.event_type='queue.entry_updated'`, f.round.ID, joined).Scan(&facts); err != nil {
		t.Fatal(err)
	}
	if count != 1 || facts != 0 {
		t.Fatalf("after late join: occurrences=%d captured facts=%d", count, facts)
	}
}
