package queue

import (
	"encoding/json"
	"testing"
)

func TestPromptFactsRejectMismatchedIndex(t *testing.T) {
	raw := json.RawMessage(`{"prompt_occurrences_version":1,"prompt_occurrences":[{"event_type":"queue.next_soon","recipient_id":"11111111-1111-4111-8111-111111111111","queue_entry_id":"22222222-2222-4222-8222-222222222222","position":2}]}`)
	parent := "33333333-3333-4333-8333-333333333333"
	id := projectedEventID(parent, "queue.next_soon", "11111111-1111-4111-8111-111111111111")
	if id != "f54e15d8-df96-51f3-8b76-54edb79b0378" {
		t.Fatalf("unexpected UUIDv5 identity: %s", id)
	}
	if _, err := validatePromptFacts(raw, 0, parent, id, "queue.next_soon", "11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"); err != nil {
		t.Fatal(err)
	}
	if _, err := validatePromptFacts(raw, 0, parent, id, "queue.next_soon", "11111111-1111-4111-8111-111111111111", "44444444-4444-4444-8444-444444444444"); err == nil {
		t.Fatal("accepted mismatched indexed entry")
	}
	for _, invalid := range []json.RawMessage{
		json.RawMessage(`{"prompt_occurrences":[{}]}`),
		json.RawMessage(`{"prompt_occurrences_version":1,"prompt_occurrences":null}`),
		json.RawMessage(`{"prompt_occurrences_version":2,"prompt_occurrences":[]}`),
		json.RawMessage(`{"prompt_occurrences_version":1,"prompt_occurrences":[{"event_type":"queue.next_soon","recipient_id":"11111111-1111-4111-8111-111111111111","queue_entry_id":"22222222-2222-4222-8222-222222222222","position":2,"name":"secret"}]}`),
	} {
		if _, err := validatePromptFacts(invalid, 0, parent, id, "queue.next_soon", "11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"); err == nil {
			t.Fatalf("accepted invalid facts: %s", invalid)
		}
	}
}
