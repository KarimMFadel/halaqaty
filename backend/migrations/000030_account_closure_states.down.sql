-- 000030_account_closure_states.down.sql
-- Refuses to run once an account was closed or a transfer exists. The earlier
-- schema cannot tell a deactivated account from an erased one, and the earlier
-- backend would delete its Firebase identity. Erased text exists only for
-- closed accounts, so the same check covers it.

-- After a timeout or a refusal: migrate force 30.
SET LOCAL lock_timeout = '5s';

LOCK TABLE users, circle_ownership_transfers, messages, chat_uploads, attendance_corrections,
    recitation_grade_changes, notifications IN ACCESS EXCLUSIVE MODE;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM users WHERE deleted_at IS NOT NULL)
        OR EXISTS (SELECT 1 FROM circle_ownership_transfers)
        OR EXISTS (SELECT 1 FROM notifications
            WHERE type IN ('ownership_transfer_requested', 'ownership_transfer_decided')
                OR source_ref_type = 'ownership_transfer') THEN
        RAISE EXCEPTION 'cannot roll back account closure migration while closed accounts or transfers exist';
    END IF;
END
$$;

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    DROP CONSTRAINT ck_notifications_source_ref_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_session', 'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended', 'excuse_requested', 'excuse_decided'
    )),
    ADD CONSTRAINT ck_notifications_source_ref_type CHECK (
        source_ref_type IN ('session', 'message', 'recitation_log', 'circle', 'invitation', 'queue', 'excuse_request')
    );

DROP TABLE circle_ownership_transfers;

ALTER TABLE recitation_grade_changes
    DROP CONSTRAINT ck_recitation_grade_changes_notes_erased,
    DROP CONSTRAINT ck_recitation_grade_changes_differs,
    DROP COLUMN notes_erased,
    ADD CONSTRAINT ck_recitation_grade_changes_differs CHECK (
        previous_grade IS DISTINCT FROM new_grade OR previous_notes IS DISTINCT FROM new_notes
    );

ALTER TABLE attendance_corrections
    ALTER COLUMN reason SET NOT NULL;

ALTER TABLE chat_uploads
    DROP CONSTRAINT ck_chat_uploads_purged,
    DROP COLUMN purged_at;

ALTER TABLE messages
    DROP CONSTRAINT ck_messages_payload,
    ADD CONSTRAINT ck_messages_payload CHECK (
        (message_type = 'text'
            AND content IS NOT NULL
            AND content = btrim(content)
            AND char_length(content) BETWEEN 1 AND 4000
            AND upload_id IS NULL)
        OR (message_type IN ('voice', 'image', 'file') AND content IS NULL AND upload_id IS NOT NULL)
    );

DROP TRIGGER trg_erase_account_excuse_reasons ON users;
DROP FUNCTION erase_account_excuse_reasons();

CREATE FUNCTION erase_closed_account_excuse_reasons()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.deleted_at IS NULL AND NEW.deleted_at IS NOT NULL THEN
        UPDATE attendance_excuse_requests SET reason = NULL
        WHERE student_id = NEW.id AND reason IS NOT NULL;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_erase_closed_account_excuse_reasons
AFTER UPDATE OF deleted_at ON users
FOR EACH ROW
EXECUTE FUNCTION erase_closed_account_excuse_reasons();

DROP INDEX idx_users_erasure_due;

ALTER TABLE users
    DROP CONSTRAINT ck_users_keep_name,
    DROP CONSTRAINT ck_users_closure_state,
    DROP COLUMN keep_name,
    DROP COLUMN erased_at,
    DROP COLUMN erase_after,
    ADD COLUMN deleted_firebase_uid_hash BYTEA UNIQUE;
