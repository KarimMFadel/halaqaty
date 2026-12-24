-- F-022 / ADR-045 (OQ-080, Karim 2026-12-24): app staff review reports in the
-- app, warn a person, or close the account so that signing in cannot reopen it.

SET LOCAL lock_timeout = '5s';

-- is_staff is granted on the server only. deleted_at keeps meaning "access is
-- closed"; closed_by_staff_at says that the person may not reopen it.
ALTER TABLE users
    ADD COLUMN is_staff BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN closed_by_staff_at TIMESTAMPTZ,
    ADD CONSTRAINT ck_users_closed_by_staff CHECK (closed_by_staff_at IS NULL OR deleted_at IS NOT NULL);

CREATE INDEX idx_users_staff ON users (id) WHERE is_staff;

-- reporter_role is the reporter's role when they reported: a teacher may remove
-- the person from the circle afterwards.
ALTER TABLE chat_reports
    ADD COLUMN reporter_role VARCHAR(20),
    ADD COLUMN outcome VARCHAR(20),
    ADD COLUMN reviewed_by UUID REFERENCES users(id),
    ADD CONSTRAINT ck_chat_reports_reporter_role CHECK (reporter_role IN ('teacher', 'supervisor', 'student')),
    ADD CONSTRAINT ck_chat_reports_outcome CHECK (outcome IN ('dismissed', 'warned', 'closed', 'removed')),
    ADD CONSTRAINT ck_chat_reports_decided CHECK (
        (outcome IS NULL) = (reviewed_by IS NULL) AND (outcome IS NULL OR status = 'reviewed'));

CREATE INDEX idx_chat_reports_reported ON chat_reports (reported_user_id);
CREATE INDEX idx_chat_reports_reviewed ON chat_reports (reviewed_at DESC, id DESC) WHERE status = 'reviewed';

CREATE TABLE account_actions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES users(id),
    kind VARCHAR(20) NOT NULL,
    report_id UUID REFERENCES chat_reports(id) ON DELETE SET NULL,
    reason VARCHAR(20) NOT NULL,
    explanation VARCHAR(500) NOT NULL,
    decided_by UUID NOT NULL REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ,
    acknowledged_at TIMESTAMPTZ,
    archived_circle_ids UUID[] NOT NULL DEFAULT '{}',
    reversed_at TIMESTAMPTZ,
    reversed_by UUID REFERENCES users(id),
    reversal_note VARCHAR(500),
    CONSTRAINT ck_account_actions_kind CHECK (kind IN ('warning', 'closure')),
    CONSTRAINT ck_account_actions_reason CHECK (reason IN (
        'spam', 'harassment', 'inappropriate', 'impersonation',
        'sexual_content', 'threats', 'child_safety', 'other')),
    CONSTRAINT ck_account_actions_expiry CHECK ((kind = 'warning') = (expires_at IS NOT NULL)),
    CONSTRAINT ck_account_actions_reversal CHECK (
        (reversed_at IS NULL) = (reversed_by IS NULL) AND (reversed_at IS NULL) = (reversal_note IS NULL)),
    CONSTRAINT ck_account_actions_not_self CHECK (user_id <> decided_by)
);

CREATE INDEX idx_account_actions_user ON account_actions (user_id, created_at DESC);
CREATE INDEX idx_account_actions_report ON account_actions (report_id) WHERE report_id IS NOT NULL;
CREATE UNIQUE INDEX uq_account_actions_open_closure ON account_actions (user_id)
    WHERE kind = 'closure' AND reversed_at IS NULL;

-- Keyed fingerprint of the email of an account closed by staff and then
-- erased. It has no link to a user and lasts one year.
CREATE TABLE closed_email_fingerprints (
    fingerprint BYTEA PRIMARY KEY,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NOT NULL,
    CONSTRAINT ck_closed_email_fingerprints_length CHECK (octet_length(fingerprint) = 32)
);

LOCK TABLE notifications IN ACCESS EXCLUSIVE MODE;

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
        'circle_takeover_available', 'circle_reopened',
        'report_received', 'account_warning'
    )),
    ADD CONSTRAINT ck_notifications_source_ref_type CHECK (
        source_ref_type IN ('session', 'message', 'recitation_log', 'circle', 'invitation', 'queue',
            'excuse_request', 'ownership_transfer', 'report', 'account_action')
    );
