-- ADR-041 (OQ-072, SP-012, Karim 2026-12-22): a person can report a message
-- or a person for staff review, and block a person. Blocking hides the blocked
-- person's group messages from the blocker and stops direct messages between
-- them in both directions.

SET LOCAL lock_timeout = '5s';

-- One row while the block holds; unblocking deletes it.
CREATE TABLE user_blocks (
    blocker_user_id UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    blocked_user_id UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (blocker_user_id, blocked_user_id),
    CONSTRAINT ck_user_blocks_not_self CHECK (blocker_user_id <> blocked_user_id)
);

-- Serves the direct-message check, which looks in both directions.
CREATE INDEX idx_user_blocks_blocked ON user_blocks (blocked_user_id, blocker_user_id);

-- message_id is null for a report about the person. The note is optional and
-- short; message content stays in messages and is never copied here.
CREATE TABLE chat_reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reporter_user_id UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    reported_user_id UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    message_id UUID REFERENCES messages(id) ON DELETE RESTRICT,
    reason VARCHAR(20) NOT NULL,
    note VARCHAR(300),
    status VARCHAR(20) NOT NULL DEFAULT 'open',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    reviewed_at TIMESTAMPTZ,
    CONSTRAINT ck_chat_reports_reason CHECK (reason IN ('spam', 'harassment', 'inappropriate', 'other')),
    CONSTRAINT ck_chat_reports_status CHECK (status IN ('open', 'reviewed')),
    CONSTRAINT ck_chat_reports_review CHECK ((status = 'open') = (reviewed_at IS NULL)),
    CONSTRAINT ck_chat_reports_not_self CHECK (reporter_user_id <> reported_user_id)
);

-- A person reports one message once; a repeated report is the same report.
CREATE UNIQUE INDEX uq_chat_reports_message
    ON chat_reports (reporter_user_id, message_id)
    WHERE message_id IS NOT NULL;

-- One open report about a person from each reporter.
CREATE UNIQUE INDEX uq_chat_reports_open_person
    ON chat_reports (reporter_user_id, reported_user_id)
    WHERE message_id IS NULL AND status = 'open';

-- Serves the staff review queue, oldest first.
CREATE INDEX idx_chat_reports_open ON chat_reports (created_at, id) WHERE status = 'open';

