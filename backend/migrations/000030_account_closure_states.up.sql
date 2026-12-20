-- 000030_account_closure_states.up.sql
-- F-001 / ADR-035: deactivation, the 30-day wait before erasure, erasure
-- itself, and circle ownership transfers. Foreign keys use the default
-- NO ACTION (ADR-019).
--
-- Stop the previous backend before applying this. Its cleanup worker deletes
-- the Firebase identity of every closed account, including deactivated ones.

-- After a timeout: migrate force 29, then retry.
SET LOCAL lock_timeout = '5s';

-- deleted_at keeps meaning "access is closed". An account is open, deactivated
-- (deleted_at), waiting for erasure (+ erase_after), or erased (+ erased_at).
ALTER TABLE users
    ADD COLUMN erase_after TIMESTAMPTZ NULL,
    ADD COLUMN erased_at TIMESTAMPTZ NULL,
    ADD COLUMN keep_name BOOLEAN NOT NULL DEFAULT FALSE,
    DROP COLUMN deleted_firebase_uid_hash;

-- Accounts closed under the old rule are past their date, so they cannot be
-- restored and the worker erases what that rule left behind.
UPDATE users SET erase_after = deleted_at WHERE deleted_at IS NOT NULL;

ALTER TABLE users
    ADD CONSTRAINT ck_users_closure_state CHECK (
        (deleted_at IS NOT NULL OR erase_after IS NULL)
        AND (erase_after IS NOT NULL OR erased_at IS NULL)
    ),
    ADD CONSTRAINT ck_users_keep_name CHECK (NOT keep_name OR erase_after IS NOT NULL);

CREATE INDEX idx_users_erasure_due ON users (erase_after, id)
    WHERE erase_after IS NOT NULL AND erased_at IS NULL;

-- Excuse reasons now survive closure and are erased with the other data.
DROP TRIGGER trg_erase_closed_account_excuse_reasons ON users;
DROP FUNCTION erase_closed_account_excuse_reasons();

CREATE FUNCTION erase_account_excuse_reasons()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.erased_at IS NULL AND NEW.erased_at IS NOT NULL THEN
        UPDATE attendance_excuse_requests SET reason = NULL
        WHERE student_id = NEW.id AND reason IS NOT NULL;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_erase_account_excuse_reasons
AFTER UPDATE OF erased_at ON users
FOR EACH ROW
EXECUTE FUNCTION erase_account_excuse_reasons();

-- A deleted text message may lose its text.
ALTER TABLE messages
    DROP CONSTRAINT ck_messages_payload,
    ADD CONSTRAINT ck_messages_payload CHECK (
        (message_type = 'text'
            AND upload_id IS NULL
            AND CASE WHEN content IS NULL THEN deleted_at IS NOT NULL
                ELSE content = btrim(content) AND char_length(content) BETWEEN 1 AND 4000 END)
        OR (message_type IN ('voice', 'image', 'file') AND content IS NULL AND upload_id IS NOT NULL)
    );

-- Set once every stored version of the file is gone.
ALTER TABLE chat_uploads
    ADD COLUMN purged_at TIMESTAMPTZ NULL,
    ADD CONSTRAINT ck_chat_uploads_purged CHECK (purged_at IS NULL OR state = 'revoked');

-- A null reason means erased. The application still requires one for every new
-- correction.
ALTER TABLE attendance_corrections
    ALTER COLUMN reason DROP NOT NULL;

-- A change that touched only the note stays in the history without its text.
ALTER TABLE recitation_grade_changes
    ADD COLUMN notes_erased BOOLEAN NOT NULL DEFAULT FALSE,
    DROP CONSTRAINT ck_recitation_grade_changes_differs,
    ADD CONSTRAINT ck_recitation_grade_changes_differs CHECK (
        notes_erased
        OR previous_grade IS DISTINCT FROM new_grade OR previous_notes IS DISTINCT FROM new_notes
    ),
    ADD CONSTRAINT ck_recitation_grade_changes_notes_erased CHECK (
        NOT notes_erased OR (previous_notes IS NULL AND new_notes IS NULL)
    );

-- A pending request past expires_at, or whose people or circle changed, is no
-- longer valid. Readers check that; no job updates the row.
CREATE TABLE circle_ownership_transfers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    circle_id UUID NOT NULL,
    from_user_id UUID NOT NULL,
    to_user_id UUID NOT NULL,
    state VARCHAR(20) NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NOT NULL,
    resolved_at TIMESTAMPTZ NULL,
    CONSTRAINT fk_circle_ownership_transfers_circle_id FOREIGN KEY (circle_id) REFERENCES circles(id),
    CONSTRAINT fk_circle_ownership_transfers_from_user_id FOREIGN KEY (from_user_id) REFERENCES users(id),
    CONSTRAINT fk_circle_ownership_transfers_to_user_id FOREIGN KEY (to_user_id) REFERENCES users(id),
    CONSTRAINT ck_circle_ownership_transfers_people CHECK (from_user_id <> to_user_id),
    CONSTRAINT ck_circle_ownership_transfers_state CHECK (
        state IN ('pending', 'accepted', 'refused', 'cancelled', 'expired')
    ),
    CONSTRAINT ck_circle_ownership_transfers_resolved CHECK ((state = 'pending') = (resolved_at IS NULL)),
    CONSTRAINT ck_circle_ownership_transfers_expiry CHECK (expires_at > created_at)
);

CREATE UNIQUE INDEX uq_circle_ownership_transfers_pending
    ON circle_ownership_transfers (circle_id) WHERE state = 'pending';
CREATE INDEX idx_circle_ownership_transfers_recipient
    ON circle_ownership_transfers (to_user_id, created_at DESC) WHERE state = 'pending';

-- Transfer notices cannot be turned off, so the preference constraint does not
-- list them.
ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    DROP CONSTRAINT ck_notifications_source_ref_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_session', 'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended', 'excuse_requested', 'excuse_decided',
        'ownership_transfer_requested', 'ownership_transfer_decided'
    )),
    ADD CONSTRAINT ck_notifications_source_ref_type CHECK (
        source_ref_type IN ('session', 'message', 'recitation_log', 'circle', 'invitation', 'queue',
            'excuse_request', 'ownership_transfer')
    );
