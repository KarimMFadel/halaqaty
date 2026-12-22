-- 000032_remove_student_joined_session.up.sql
-- F-008 FR-013 (Karim, 2026-12-22): there is no "student joined session"
-- notice. Delete its stored settings and any history rows, then drop the type
-- from both allowlists. Older migrations stay as they are.

SET LOCAL lock_timeout = '5s';

LOCK TABLE notifications, notification_preferences IN ACCESS EXCLUSIVE MODE;

DELETE FROM notification_preferences WHERE notification_type = 'student_joined_session';
DELETE FROM notifications WHERE type = 'student_joined_session';

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_circle', 'circle_archived',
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
                'student_joined_circle', 'circle_archived',
                'session_started', 'session_ended', 'excuse_requested', 'excuse_decided'
            ))
    );
