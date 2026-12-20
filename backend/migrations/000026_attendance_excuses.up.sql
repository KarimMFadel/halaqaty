-- 000026_attendance_excuses.up.sql
-- F-007 / ADR-029: private excuse requests, their decision history, the link
-- from attendance corrections, and the two excuse notification types. Every
-- foreign key uses the default NO ACTION (ADR-019).

-- Fail fast instead of queueing other queries behind a long transaction.
-- After a timeout: migrate force 25, then retry.
SET LOCAL lock_timeout = '5s';

-- One request per student and occurrence. A recurring occurrence is keyed by
-- its schedule and original date, also after it has a sessions row.
CREATE TABLE attendance_excuse_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    circle_id UUID NOT NULL,
    student_id UUID NOT NULL,
    session_id UUID NULL,
    schedule_id UUID NULL,
    original_local_date DATE NULL,
    -- Private, possibly health data. Null only after the account is closed.
    reason TEXT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'pending',
    version BIGINT NOT NULL DEFAULT 1,
    submitted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_attendance_excuse_requests_circle_id FOREIGN KEY (circle_id) REFERENCES circles(id),
    CONSTRAINT fk_attendance_excuse_requests_student_id FOREIGN KEY (student_id) REFERENCES users(id),
    CONSTRAINT fk_attendance_excuse_requests_session_id FOREIGN KEY (session_id) REFERENCES sessions(id),
    CONSTRAINT fk_attendance_excuse_requests_schedule_id FOREIGN KEY (schedule_id) REFERENCES schedules(id),
    CONSTRAINT ck_attendance_excuse_requests_target CHECK (
        (session_id IS NOT NULL AND schedule_id IS NULL AND original_local_date IS NULL)
        OR (session_id IS NULL AND schedule_id IS NOT NULL AND original_local_date IS NOT NULL)
    ),
    CONSTRAINT ck_attendance_excuse_requests_reason CHECK (
        reason IS NULL OR (btrim(reason) <> '' AND char_length(reason) <= 500)
    ),
    CONSTRAINT ck_attendance_excuse_requests_status CHECK (status IN ('pending', 'approved', 'rejected')),
    CONSTRAINT ck_attendance_excuse_requests_version CHECK (version > 0)
);

CREATE UNIQUE INDEX uq_attendance_excuse_requests_session
    ON attendance_excuse_requests (student_id, session_id)
    WHERE session_id IS NOT NULL;
CREATE UNIQUE INDEX uq_attendance_excuse_requests_occurrence
    ON attendance_excuse_requests (student_id, schedule_id, original_local_date)
    WHERE schedule_id IS NOT NULL;
CREATE INDEX idx_attendance_excuse_requests_circle_status
    ON attendance_excuse_requests (circle_id, status, submitted_at DESC);
-- Account closure finds a student's requests; the unique indexes are partial.
CREATE INDEX idx_attendance_excuse_requests_student
    ON attendance_excuse_requests (student_id);

-- Append-only: the newest row is the decision in effect unless the student has
-- explained again since.
CREATE TABLE attendance_excuse_decisions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    request_id UUID NOT NULL,
    decision VARCHAR(20) NOT NULL,
    decided_by UUID NOT NULL,
    decided_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_attendance_excuse_decisions_request_id FOREIGN KEY (request_id) REFERENCES attendance_excuse_requests(id),
    CONSTRAINT fk_attendance_excuse_decisions_decided_by FOREIGN KEY (decided_by) REFERENCES users(id),
    CONSTRAINT ck_attendance_excuse_decisions_decision CHECK (decision IN ('approved', 'rejected'))
);

CREATE INDEX idx_attendance_excuse_decisions_request
    ON attendance_excuse_decisions (request_id, decided_at DESC, id DESC);

-- A decision changes attendance at most once. Its correction carries a fixed
-- code, so the student's text cannot reach the attendance history.
ALTER TABLE attendance_corrections
    ADD COLUMN excuse_decision_id UUID NULL,
    ADD CONSTRAINT uq_attendance_corrections_excuse_decision_id UNIQUE (excuse_decision_id),
    ADD CONSTRAINT fk_attendance_corrections_excuse_decision_id
        FOREIGN KEY (excuse_decision_id) REFERENCES attendance_excuse_decisions(id),
    ADD CONSTRAINT ck_attendance_corrections_excuse_reason CHECK (
        excuse_decision_id IS NULL OR reason IN ('excuse_approved', 'excuse_withdrawn')
    );

-- Covers student and manager account closure, in the closing transaction.
CREATE FUNCTION erase_closed_account_excuse_reasons()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.deleted_at IS NULL AND NEW.deleted_at IS NOT NULL THEN
        UPDATE attendance_excuse_requests SET reason = NULL
        WHERE student_id = NEW.id AND reason IS NOT NULL;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_erase_closed_account_excuse_reasons
AFTER UPDATE OF deleted_at ON users
FOR EACH ROW
EXECUTE FUNCTION erase_closed_account_excuse_reasons();

ALTER TABLE notifications
    DROP CONSTRAINT ck_notifications_type,
    DROP CONSTRAINT ck_notifications_source_ref_type,
    ADD CONSTRAINT ck_notifications_type CHECK (type IN (
        'session_reminder', 'group_message', 'private_message', 'grade_posted',
        'circle_invitation', 'queue_next_soon', 'queue_your_turn',
        'student_joined_session', 'student_joined_circle', 'circle_archived',
        'session_started', 'session_ended', 'excuse_requested', 'excuse_decided'
    )),
    ADD CONSTRAINT ck_notifications_source_ref_type CHECK (
        source_ref_type IN ('session', 'message', 'recitation_log', 'circle', 'invitation', 'queue', 'excuse_request')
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
                'student_joined_session', 'student_joined_circle', 'circle_archived',
                'session_started', 'session_ended', 'excuse_requested', 'excuse_decided'
            ))
    );
