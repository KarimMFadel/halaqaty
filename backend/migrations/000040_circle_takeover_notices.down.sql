-- Removes the two takeover notices (F-001 T149). Their rows are deleted.

SET LOCAL lock_timeout = '5s';

LOCK TABLE notifications IN ACCESS EXCLUSIVE MODE;

DELETE FROM notifications WHERE type IN ('circle_takeover_available', 'circle_reopened');

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended', 'excuse_requested', 'excuse_decided',
        'ownership_transfer_requested', 'ownership_transfer_decided',
        'circle_join_requested', 'circle_join_resolved'
    ));
