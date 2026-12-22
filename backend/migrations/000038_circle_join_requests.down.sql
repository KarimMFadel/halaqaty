-- Removes join requests (ADR-039). Their rows, notices and settings are deleted;
-- every circle joins at once again.

SET LOCAL lock_timeout = '5s';

LOCK TABLE notifications, notification_preferences IN ACCESS EXCLUSIVE MODE;

DELETE FROM notification_preferences WHERE notification_type = 'circle_join_requested';
DELETE FROM notifications
WHERE type IN ('circle_join_requested', 'circle_join_resolved') OR source_ref_type = 'join_request';

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    DROP CONSTRAINT ck_notifications_source_ref_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended', 'excuse_requested', 'excuse_decided',
        'ownership_transfer_requested', 'ownership_transfer_decided'
    )),
    ADD CONSTRAINT ck_notifications_source_ref_type CHECK (
        source_ref_type IN ('session', 'message', 'recitation_log', 'circle', 'invitation', 'queue',
            'excuse_request', 'ownership_transfer')
    );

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

DROP TABLE circle_join_requests;

ALTER TABLE circles
    DROP CONSTRAINT ck_circles_join_policy,
    DROP COLUMN join_policy;
