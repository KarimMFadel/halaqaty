-- Refuses while an account is closed by staff: without the column, signing in
-- would reopen it.

SET LOCAL lock_timeout = '5s';

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM users WHERE closed_by_staff_at IS NOT NULL AND erased_at IS NULL)
        OR EXISTS (SELECT 1 FROM closed_email_fingerprints WHERE expires_at > NOW()) THEN
        RAISE EXCEPTION 'accounts are closed by staff; reversing this migration would let them return';
    END IF;
END $$;

LOCK TABLE notifications IN ACCESS EXCLUSIVE MODE;

DELETE FROM notifications WHERE type IN ('report_received', 'account_warning');

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    DROP CONSTRAINT ck_notifications_source_ref_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended', 'excuse_requested', 'excuse_decided',
        'ownership_transfer_requested', 'ownership_transfer_decided',
        'circle_join_requested', 'circle_join_resolved',
        'circle_takeover_available', 'circle_reopened'
    )),
    ADD CONSTRAINT ck_notifications_source_ref_type CHECK (
        source_ref_type IN ('session', 'message', 'recitation_log', 'circle', 'invitation', 'queue',
            'excuse_request', 'ownership_transfer')
    );

DROP TABLE closed_email_fingerprints;
DROP TABLE account_actions;

DROP INDEX idx_chat_reports_reported;
DROP INDEX idx_chat_reports_reviewed;
ALTER TABLE chat_reports
    DROP COLUMN reporter_role,
    DROP COLUMN outcome,
    DROP COLUMN reviewed_by;

ALTER TABLE users
    DROP COLUMN is_staff,
    DROP COLUMN closed_by_staff_at;
