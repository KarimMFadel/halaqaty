//go:build integration

package queue

import (
	"context"
	"encoding/json"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestPromptResolverRejectsDatabaseMismatches(t *testing.T) {
	ctx := context.Background()
	for _, kind := range []string{"ordinal", "type", "recipient", "entry", "derived_id", "parent", "session", "round", "metadata"} {
		t.Run(kind, func(t *testing.T) {
			f := newOptOutFixture(t, OptOutPolicyAutoApprove, 3)
			turns := NewTurnService(f.repo)
			advanced, err := turns.Advance(ctx, f.round.ID, f.round.Version)
			if err != nil {
				t.Fatal(err)
			}
			if _, err = turns.Start(ctx, *advanced.SelectedEntryID, 1, f.teacher); err != nil {
				t.Fatal(err)
			}
			var id, parent, recipient, entry string
			if err = f.repo.pool.QueryRow(ctx, `SELECT projected_event_id::text,parent_event_id::text,recipient_id::text,queue_entry_id::text FROM queue_prompt_occurrence_index WHERE prompt_type='queue.next_soon'`).Scan(&id, &parent, &recipient, &entry); err != nil {
				t.Fatal(err)
			}
			var selectedUser string
			if err = f.repo.pool.QueryRow(ctx, `SELECT student_id::text FROM recitation_queue_entries WHERE id=$1::uuid`, *advanced.SelectedEntryID).Scan(&selectedUser); err != nil {
				t.Fatal(err)
			}
			var sourceTime time.Time
			if err = f.repo.pool.QueryRow(ctx, `SELECT source_event_at FROM queue_event_outbox WHERE event_id=$1::uuid`, parent).Scan(&sourceTime); err != nil {
				t.Fatal(err)
			}
			fact, err := f.repo.ResolvePromptOccurrence(ctx, id)
			if err != nil {
				t.Fatalf("resolve intact indexed occurrence: %v", err)
			}
			if fact.EventType != "queue.next_soon" || fact.RecipientID != recipient || fact.QueueEntryID != entry || fact.SessionID != f.session || fact.RoundID != f.round.ID || !fact.SourceEventAt.Equal(sourceTime) || projectedEventID(parent, fact.EventType, fact.RecipientID) != id {
				t.Fatalf("intact occurrence facts do not preserve indexed identity and source: %+v", fact)
			}
			var query string
			var value any
			switch kind {
			case "ordinal":
				query = `UPDATE queue_prompt_occurrence_index SET occurrence_ordinal=7 WHERE projected_event_id=$1`
				value = id
			case "type":
				query = `UPDATE queue_prompt_occurrence_index SET prompt_type='queue.your_turn' WHERE projected_event_id=$1`
				value = id
			case "recipient":
				query = `UPDATE queue_prompt_occurrence_index SET recipient_id=$2::uuid WHERE projected_event_id=$1`
				value = selectedUser
			case "entry":
				query = `UPDATE queue_prompt_occurrence_index SET queue_entry_id=$2::uuid WHERE projected_event_id=$1`
				value = *advanced.SelectedEntryID
			case "derived_id":
				value = uuid.NewString()
				query = `UPDATE queue_prompt_occurrence_index SET projected_event_id=$2::uuid WHERE projected_event_id=$1`
			case "parent":
				value = uuid.NewString()
				err = f.repo.WithTx(ctx, func(tx *Tx) error {
					round, lockErr := tx.LockRound(ctx, f.round.ID)
					if lockErr != nil {
						return lockErr
					}
					return tx.InsertOutboxEvent(ctx, OutboxEvent{EventID: value.(string), SessionID: f.session, RoundID: f.round.ID, EventType: queueEventReordered, RoundVersion: round.Version, EventMetadata: json.RawMessage(`{"order_kind":"test_noop"}`)})
				})
				if err != nil {
					t.Fatal(err)
				}
				query = `UPDATE queue_prompt_occurrence_index SET parent_event_id=$2::uuid WHERE projected_event_id=$1`
			case "session":
				var circle string
				if err = f.repo.pool.QueryRow(ctx, `SELECT circle_id::text FROM sessions WHERE id=$1::uuid`, f.session).Scan(&circle); err != nil {
					t.Fatal(err)
				}
				value = qInsertSession(t, f.repo, circle, f.teacher, "managers_and_student")
				query = `UPDATE queue_event_outbox SET session_id=$2::uuid WHERE event_id=$1`
			case "round":
				value = qCreateRound(t, f.repo, f.session, f.teacher, "prepared", nil).ID
				query = `UPDATE queue_event_outbox SET round_id=$2::uuid WHERE event_id=$1`
			case "metadata":
				query = `UPDATE queue_event_outbox SET event_metadata=jsonb_set(event_metadata,'{prompt_occurrences,0,position}','0'::jsonb) WHERE event_id=$1`
				value = id
			}
			target := id
			if kind == "session" || kind == "round" || kind == "metadata" {
				target = parent
			}
			var affected int64
			if kind == "ordinal" || kind == "type" || kind == "metadata" {
				tag, execErr := f.repo.pool.Exec(ctx, query, target)
				err = execErr
				affected = tag.RowsAffected()
			} else {
				tag, execErr := f.repo.pool.Exec(ctx, query, target, value)
				err = execErr
				affected = tag.RowsAffected()
			}
			if err != nil {
				t.Fatal(err)
			}
			if affected != 1 {
				t.Fatalf("corrupt %s update affected %d rows, want one", kind, affected)
			}
			if kind == "derived_id" {
				id = value.(string)
			}
			if _, err = f.repo.ResolvePromptOccurrence(ctx, id); !errors.Is(err, ErrUnverifiablePrompt) {
				t.Fatalf("mismatched %s resolved: %v", kind, err)
			}
		})
	}
}
