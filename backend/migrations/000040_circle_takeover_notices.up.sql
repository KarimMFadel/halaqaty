-- F-001 T149 (OQ-071, Karim 2026-12-23): a circle archived while its owner's
-- account is erased can be taken over by one of its current teachers or
-- supervisors. Two notices, both always on and pointing at the circle:
-- circle_takeover_available tells staff that restore step 4 archived it, and
-- circle_reopened tells every member that someone took it over. No new table or
-- column: the archive flag and the owner already exist.

SET LOCAL lock_timeout = '5s';

LOCK TABLE notifications IN ACCESS EXCLUSIVE MODE;

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended', 'excuse_requested', 'excuse_decided',
        'ownership_transfer_requested', 'ownership_transfer_decided',
        'circle_join_requested', 'circle_join_resolved',
        'circle_takeover_available', 'circle_reopened'
    ));
