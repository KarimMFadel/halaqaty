-- 000026_attendance_excuses.down.sql
-- Refuses to discard excuses, or excuse notifications and preferences, which
-- the previous constraints could not hold.

-- After a timeout or a refusal: migrate force 26.
SET LOCAL lock_timeout = '5s';

-- Parents before children, the order in which excuse transactions lock them.
LOCK TABLE users IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE attendance_excuse_requests, attendance_excuse_decisions, attendance_corrections,
    notifications, notification_preferences IN ACCESS EXCLUSIVE MODE;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM attendance_excuse_requests)
        OR EXISTS (SELECT 1 FROM notifications
            WHERE type IN ('excuse_requested', 'excuse_decided') OR source_ref_type = 'excuse_request')
        OR EXISTS (SELECT 1 FROM notification_preferences
            WHERE notification_type IN ('excuse_requested', 'excuse_decided')) THEN
        RAISE EXCEPTION 'cannot roll back attendance excuses migration while excuse data exists';
    END IF;
END
$$;

ALTER TABLE notification_preferences
    DROP CONSTRAINT ck_notification_preferences_shape,
    ADD CONSTRAINT ck_notification_preferences_shape CHECK (
        (notification_type IS NULL AND enabled IS NOT NULL
            AND quiet_hours_start IS NOT NULL AND quiet_hours_end IS NOT NULL
            AND quiet_hours_start <> quiet_hours_end)
        OR
        (notification_type IS NOT NULL AND enabled IS NOT NULL
            AND quiet_hours_start IS NULL AND quiet_hours_end IS NULL
            AND notification_type IN (
                'session_reminder', 'group_message', 'grade_posted',
                'student_joined_session', 'student_joined_circle', 'circle_archived',
                'session_started', 'session_ended'
            ))
    );

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_source_ref_type,
    DROP CONSTRAINT ck_notifications_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_session', 'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended'
    )),
    ADD CONSTRAINT ck_notifications_source_ref_type CHECK (
        source_ref_type IN ('session', 'message', 'recitation_log', 'circle', 'invitation', 'queue')
    );

DROP TRIGGER trg_erase_closed_account_excuse_reasons ON users;
DROP FUNCTION erase_closed_account_excuse_reasons();

ALTER TABLE attendance_corrections
    DROP CONSTRAINT ck_attendance_corrections_excuse_reason,
    DROP CONSTRAINT fk_attendance_corrections_excuse_decision_id,
    DROP CONSTRAINT uq_attendance_corrections_excuse_decision_id,
    DROP COLUMN excuse_decision_id;

DROP TABLE attendance_excuse_decisions;
DROP TABLE attendance_excuse_requests;
