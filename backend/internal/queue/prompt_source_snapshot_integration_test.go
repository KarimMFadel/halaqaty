//go:build integration

package queue

import (
	"context"
	"encoding/json"
	"testing"
	"time"
)

func TestCapturedPromptFactsAreRedactedAndRemainSourceSnapshots(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	turns := NewTurnService(f.repo)
	advanced, err := turns.Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1, f.teacher); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		kind string
		keys map[string]bool
	}{
		{"queue.next_soon", map[string]bool{"event_type": true, "recipient_id": true, "queue_entry_id": true, "position": true}},
		{"queue.your_turn", map[string]bool{"event_type": true, "recipient_id": true, "queue_entry_id": true, "round_type": true, "surah_id": true, "from_ayah": true, "to_ayah": true}},
	} {
		t.Run(tc.kind, func(t *testing.T) {
			var id, parent, session, round string
			var version int64
			var source time.Time
			var raw []byte
			if err := f.repo.pool.QueryRow(ctx, `SELECT i.projected_event_id::text,o.event_id::text,o.session_id::text,o.round_id::text,o.round_version,o.source_event_at,o.event_metadata FROM queue_prompt_occurrence_index i JOIN queue_event_outbox o ON o.event_id=i.parent_event_id WHERE i.prompt_type=$1`, tc.kind).Scan(&id, &parent, &session, &round, &version, &source, &raw); err != nil {
				t.Fatal(err)
			}
			var metadata struct {
				Occurrences []map[string]json.RawMessage `json:"prompt_occurrences"`
			}
			if err := json.Unmarshal(raw, &metadata); err != nil || len(metadata.Occurrences) != 1 {
				t.Fatalf("captured metadata: %s, %v", raw, err)
			}
			for key := range metadata.Occurrences[0] {
				if !tc.keys[key] {
					t.Errorf("unexpected captured field %q", key)
				}
			}
			for key := range tc.keys {
				if _, ok := metadata.Occurrences[0][key]; !ok {
					t.Errorf("missing captured field %q", key)
				}
			}
			fact, err := f.repo.ResolvePromptOccurrence(ctx, id)
			if err != nil {
				t.Fatal(err)
			}
			if fact.EventType != tc.kind || fact.SessionID != session || fact.RoundID != round || fact.SessionID != f.session || fact.RoundID != f.round.ID || fact.RoundVersion != version || !fact.SourceEventAt.Equal(source) {
				t.Fatalf("source facts: %+v", fact)
			}
			if tc.kind == "queue.next_soon" && fact.Position != 2 {
				t.Fatalf("next position=%d", fact.Position)
			}
			if tc.kind == "queue.your_turn" {
				if fact.QueueEntryID != *advanced.SelectedEntryID || fact.RoundType != RoundTypeRevision || fact.SurahID != 1 || fact.FromAyah != 1 || fact.ToAyah != 7 {
					t.Fatalf("turn facts: %+v", fact)
				}
				if _, err := f.repo.pool.Exec(ctx, `UPDATE recitation_queue SET from_ayah=2 WHERE id=$1::uuid`, f.round.ID); err != nil {
					t.Fatal(err)
				}
				after, err := f.repo.ResolvePromptOccurrence(ctx, id)
				if err != nil || after.FromAyah != 1 || after.ToAyah != 7 {
					t.Fatalf("source facts changed after round edit: %+v %v", after, err)
				}
			}
		})
	}
}
