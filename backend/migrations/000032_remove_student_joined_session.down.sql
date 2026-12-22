-- 000032_remove_student_joined_session.down.sql
-- Allows the type again. Deleted settings are not restored: a missing setting
-- means the default, which was on.

SET LOCAL lock_timeout = '5s';

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_session', 'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended', 'excuse_requested', 'excuse_decided',
        'ownership_transfer_requested', 'ownership_transfer_decided'
    ));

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
                'session_started', 'session_ended', 'excuse_requested', 'excuse_decided'
            ))
    );
