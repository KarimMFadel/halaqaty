ALTER TABLE queue_event_outbox ADD COLUMN source_event_at TIMESTAMPTZ NULL;
ALTER TABLE queue_event_outbox ADD CONSTRAINT ck_event_outbox_prompt_occurrences CHECK (
    (CASE WHEN event_metadata ? 'prompt_occurrences_version' THEN
        (event_metadata -> 'prompt_occurrences_version' = '1'::jsonb
         AND source_event_at IS NOT NULL
         AND jsonb_typeof(event_metadata -> 'prompt_occurrences') = 'array')
    ELSE source_event_at IS NULL END) IS TRUE
);

CREATE TABLE queue_prompt_occurrence_index (
    projected_event_id UUID PRIMARY KEY,
    parent_event_id UUID NOT NULL REFERENCES queue_event_outbox(event_id),
    occurrence_ordinal INTEGER NOT NULL CHECK (occurrence_ordinal >= 0),
    prompt_type VARCHAR(48) NOT NULL CHECK (prompt_type IN ('queue.your_turn', 'queue.next_soon')),
    recipient_id UUID NOT NULL REFERENCES users(id),
    queue_entry_id UUID NOT NULL REFERENCES recitation_queue_entries(id),
    invalidated_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_prompt_occurrence_parent_ordinal UNIQUE (parent_event_id, occurrence_ordinal),
    CONSTRAINT ck_prompt_occurrence_your_turn_valid CHECK (prompt_type <> 'queue.your_turn' OR invalidated_at IS NULL)
);
CREATE UNIQUE INDEX uq_prompt_occurrence_active_next ON queue_prompt_occurrence_index (queue_entry_id)
    WHERE prompt_type = 'queue.next_soon' AND invalidated_at IS NULL;
