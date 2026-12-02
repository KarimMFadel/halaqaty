DO $$
BEGIN
    LOCK TABLE queue_event_outbox IN ACCESS EXCLUSIVE MODE;
    LOCK TABLE queue_prompt_occurrence_index IN ACCESS EXCLUSIVE MODE;
    IF EXISTS (SELECT 1 FROM queue_prompt_occurrence_index)
       OR EXISTS (SELECT 1 FROM queue_event_outbox WHERE source_event_at IS NOT NULL OR event_metadata ? 'prompt_occurrences_version') THEN
        RAISE EXCEPTION 'cannot roll back queue prompt occurrence migration while versioned data exists';
    END IF;
END
$$;
DROP TABLE queue_prompt_occurrence_index;
ALTER TABLE queue_event_outbox DROP CONSTRAINT ck_event_outbox_prompt_occurrences;
ALTER TABLE queue_event_outbox DROP COLUMN source_event_at;
