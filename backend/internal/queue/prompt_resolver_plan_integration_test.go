//go:build integration

package queue

import (
	"context"
	"encoding/json"
	"strings"
	"testing"
)

func TestPromptResolverUsesIndexedLookupWithRepresentativeOutbox(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	var projected, entry, recipient string
	if err := f.repo.pool.QueryRow(ctx, `SELECT projected_event_id::text,queue_entry_id::text,recipient_id::text FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon'`).Scan(&projected, &entry, &recipient); err != nil {
		t.Fatal(err)
	}
	// This controlled cardinality checks plan shape, not production performance.
	if _, err := f.repo.pool.Exec(ctx, `WITH parents AS (
        INSERT INTO queue_event_outbox(event_id,session_id,round_id,event_type,round_version,event_metadata)
        SELECT gen_random_uuid(),$1::uuid,$2::uuid,'queue.updated',1,'{}'::jsonb FROM generate_series(1,10000)
        RETURNING event_id
    ) INSERT INTO queue_prompt_occurrence_index(projected_event_id,parent_event_id,occurrence_ordinal,prompt_type,recipient_id,queue_entry_id)
      SELECT gen_random_uuid(),event_id,0,'queue.your_turn',$3::uuid,$4::uuid FROM parents`, f.session, f.round.ID, recipient, entry); err != nil {
		t.Fatal(err)
	}
	if _, err := f.repo.pool.Exec(ctx, `ANALYZE queue_event_outbox; ANALYZE queue_prompt_occurrence_index`); err != nil {
		t.Fatal(err)
	}
	var raw []byte
	if err := f.repo.pool.QueryRow(ctx, `EXPLAIN (FORMAT JSON) `+resolvePromptOccurrenceQuery, projected).Scan(&raw); err != nil {
		t.Fatal(err)
	}
	var plan []struct {
		Plan map[string]any `json:"Plan"`
	}
	if err := json.Unmarshal(raw, &plan); err != nil || len(plan) != 1 {
		t.Fatalf("decode query plan: %v", err)
	}
	scans := map[string]map[string]any{}
	var visit func(map[string]any)
	visit = func(node map[string]any) {
		if relation, ok := node["Relation Name"].(string); ok {
			scans[relation] = node
		}
		if children, ok := node["Plans"].([]any); ok {
			for _, child := range children {
				if childNode, ok := child.(map[string]any); ok {
					visit(childNode)
				}
			}
		}
	}
	visit(plan[0].Plan)
	for relation, key := range map[string]string{"queue_prompt_occurrence_index": "projected_event_id", "queue_event_outbox": "event_id"} {
		node := scans[relation]
		kind, _ := node["Node Type"].(string)
		condition, _ := node["Index Cond"].(string)
		indexed := (kind == "Index Scan" || kind == "Index Only Scan") && strings.Contains(condition, key)
		if kind == "Bitmap Heap Scan" {
			var bitmapKeyed func(map[string]any) bool
			bitmapKeyed = func(parent map[string]any) bool {
				children, _ := parent["Plans"].([]any)
				for _, child := range children {
					childNode, ok := child.(map[string]any)
					if !ok {
						continue
					}
					childKind, _ := childNode["Node Type"].(string)
					childCondition, _ := childNode["Index Cond"].(string)
					if (childKind == "Bitmap Index Scan" && strings.Contains(childCondition, key)) || bitmapKeyed(childNode) {
						return true
					}
				}
				return false
			}
			indexed = bitmapKeyed(node)
		}
		if !indexed {
			t.Fatalf("resolver plan for %s: scan=%q condition=%q; want indexed key lookup", relation, kind, condition)
		}
	}
	if _, err := f.repo.ResolvePromptOccurrence(ctx, projected); err != nil {
		t.Fatalf("resolve original occurrence: %v", err)
	}
}
