-- ADR-039 (OQ-070, Karim 2026-12-22): a circle is either open, where anyone
-- with the link or from discovery joins at once, or needs approval, where the
-- person asks and a current teacher or supervisor accepts or declines.
-- Existing circles stay open.

SET LOCAL lock_timeout = '5s';

ALTER TABLE circles
    ADD COLUMN join_policy VARCHAR(20) NOT NULL DEFAULT 'open',
    ADD CONSTRAINT ck_circles_join_policy CHECK (join_policy IN ('open', 'approval'));

-- No message field: a free-text note would be new personal data to moderate
-- and erase. resolved_by_user_id is null when the requester or the system
-- ended the request.
CREATE TABLE circle_join_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    circle_id UUID NOT NULL REFERENCES circles(id) ON DELETE RESTRICT,
    requester_user_id UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    source VARCHAR(20) NOT NULL,
    state VARCHAR(20) NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMPTZ,
    resolved_by_user_id UUID REFERENCES users(id) ON DELETE RESTRICT,
    CONSTRAINT ck_circle_join_requests_source CHECK (source IN ('discovery', 'link')),
    CONSTRAINT ck_circle_join_requests_state CHECK (state IN ('pending', 'accepted', 'declined', 'cancelled')),
    CONSTRAINT ck_circle_join_requests_resolution CHECK (
        (state = 'pending' AND resolved_at IS NULL AND resolved_by_user_id IS NULL)
        OR (state <> 'pending' AND resolved_at IS NOT NULL)
    )
);

CREATE UNIQUE INDEX uq_circle_join_requests_pending
    ON circle_join_requests (circle_id, requester_user_id)
    WHERE state = 'pending';

CREATE INDEX idx_circle_join_requests_pending_circle
    ON circle_join_requests (circle_id, created_at, id)
    WHERE state = 'pending';

CREATE INDEX idx_circle_join_requests_pending_requester
    ON circle_join_requests (requester_user_id, created_at, id)
    WHERE state = 'pending';

-- Serves the 24-hour wait after a decline.
CREATE INDEX idx_circle_join_requests_declined
    ON circle_join_requests (circle_id, requester_user_id, resolved_at)
    WHERE state = 'declined';

-- The request notice may be turned off; the answer may not.
LOCK TABLE notifications, notification_preferences IN ACCESS EXCLUSIVE MODE;

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    DROP CONSTRAINT ck_notifications_source_ref_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended', 'excuse_requested', 'excuse_decided',
        'ownership_transfer_requested', 'ownership_transfer_decided',
        'circle_join_requested', 'circle_join_resolved'
    )),
    ADD CONSTRAINT ck_notifications_source_ref_type CHECK (
        source_ref_type IN ('session', 'message', 'recitation_log', 'circle', 'invitation', 'queue',
            'excuse_request', 'ownership_transfer', 'join_request')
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
                'session_started', 'session_ended', 'excuse_requested', 'excuse_decided',
                'circle_join_requested'
            ))
    );
