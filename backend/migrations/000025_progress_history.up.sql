-- 000025_progress_history.up.sql
-- F-007 / ADR-029: staff periods, grade-change history, memorization
-- assessments, and the read indexes for student progress. Every foreign key
-- uses the default NO ACTION (ADR-019).

-- Fail fast instead of queueing every membership query behind a long
-- transaction. After a timeout: migrate force 24, then retry.
SET LOCAL lock_timeout = '5s';

-- Blocks membership writes until commit, so no change falls between the
-- backfill and the trigger.
LOCK TABLE circle_members IN SHARE ROW EXCLUSIVE MODE;

-- When a person served as circle staff. The latest ended_at bounds what a
-- former teacher or supervisor may still read.
CREATE TABLE circle_staff_periods (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    circle_id UUID NOT NULL,
    user_id UUID NOT NULL,
    role VARCHAR(20) NULL,
    started_at TIMESTAMPTZ NOT NULL,
    ended_at TIMESTAMPTZ NULL,
    source VARCHAR(20) NOT NULL,
    CONSTRAINT fk_circle_staff_periods_circle_id FOREIGN KEY (circle_id) REFERENCES circles(id),
    CONSTRAINT fk_circle_staff_periods_user_id FOREIGN KEY (user_id) REFERENCES users(id),
    CONSTRAINT ck_circle_staff_periods_role CHECK (role IS NULL OR role IN ('teacher', 'supervisor')),
    CONSTRAINT ck_circle_staff_periods_order CHECK (ended_at IS NULL OR ended_at >= started_at),
    CONSTRAINT ck_circle_staff_periods_source CHECK (
        (source = 'membership' AND role IS NOT NULL)
        OR (source = 'activity' AND role IS NULL AND ended_at IS NOT NULL)
    )
);

CREATE UNIQUE INDEX uq_circle_staff_periods_one_open
    ON circle_staff_periods (circle_id, user_id)
    WHERE ended_at IS NULL;

CREATE INDEX idx_circle_staff_periods_user_circle_ended
    ON circle_staff_periods (user_id, circle_id, ended_at);

-- clock_timestamp() instead of NOW(): a transaction that waited for a lock has
-- a NOW() older than the period it is about to close.
CREATE FUNCTION record_circle_staff_period() RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    changed_at TIMESTAMPTZ := clock_timestamp();
    closed_at TIMESTAMPTZ;
BEGIN
    IF TG_OP = 'UPDATE' AND (OLD.circle_id, OLD.user_id, OLD.role) = (NEW.circle_id, NEW.user_id, NEW.role) THEN
        RETURN NULL;
    END IF;
    IF TG_OP <> 'INSERT' AND OLD.role IN ('teacher', 'supervisor') THEN
        UPDATE circle_staff_periods
        SET ended_at = GREATEST(started_at, changed_at)
        WHERE circle_id = OLD.circle_id AND user_id = OLD.user_id AND ended_at IS NULL
        RETURNING ended_at INTO closed_at;
    END IF;
    IF TG_OP <> 'DELETE' AND NEW.role IN ('teacher', 'supervisor') THEN
        INSERT INTO circle_staff_periods (circle_id, user_id, role, started_at, source)
        VALUES (NEW.circle_id, NEW.user_id, NEW.role, COALESCE(closed_at, changed_at), 'membership');
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_circle_members_staff_period
    AFTER INSERT OR UPDATE OR DELETE ON circle_members
    FOR EACH ROW EXECUTE FUNCTION record_circle_staff_period();

INSERT INTO circle_staff_periods (circle_id, user_id, role, started_at, source)
SELECT circle_id, user_id, role, joined_at, 'membership'
FROM circle_members
WHERE role IN ('teacher', 'supervisor');

-- People who left before this migration keep access up to their last recorded
-- staff activity. A completed turn uses completed_at, never updated_at: a later
-- correction by someone else would extend the access.
INSERT INTO circle_staff_periods (circle_id, user_id, role, started_at, ended_at, source)
SELECT activity.circle_id, activity.user_id, NULL, MIN(activity.at), MAX(activity.at), 'activity'
FROM (
    SELECT circle_id, created_by AS user_id, created_at AS at
    FROM sessions
    UNION ALL
    SELECT s.circle_id, e.resolved_by,
           CASE WHEN e.status = 'completed' THEN e.completed_at ELSE e.updated_at END
    FROM recitation_queue_entries e
    JOIN recitation_queue q ON q.id = e.queue_id
    JOIN sessions s ON s.id = q.session_id
    WHERE e.status IN ('completed', 'skipped', 'opted_out')
      AND e.resolved_by <> e.student_id
    UNION ALL
    SELECT s.circle_id, c.actor_id, c.at
    FROM attendance_corrections c
    JOIN sessions s ON s.id = c.session_id
) activity
WHERE activity.at IS NOT NULL
  AND NOT EXISTS (
    SELECT 1
    FROM circle_members cm
    WHERE cm.circle_id = activity.circle_id
      AND cm.user_id = activity.user_id
      AND cm.role IN ('teacher', 'supervisor')
)
GROUP BY activity.circle_id, activity.user_id;

-- Append-only history of grade and note corrections.
CREATE TABLE recitation_grade_changes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    queue_entry_id UUID NOT NULL,
    previous_grade VARCHAR(30) NULL,
    new_grade VARCHAR(30) NULL,
    previous_notes VARCHAR(500) NULL,
    new_notes VARCHAR(500) NULL,
    changed_by UUID NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_recitation_grade_changes_queue_entry_id FOREIGN KEY (queue_entry_id) REFERENCES recitation_queue_entries(id),
    CONSTRAINT fk_recitation_grade_changes_changed_by FOREIGN KEY (changed_by) REFERENCES users(id),
    CONSTRAINT ck_recitation_grade_changes_previous_grade CHECK (previous_grade IS NULL OR previous_grade IN ('excellent', 'good', 'acceptable', 'needs_review', 'repeat')),
    CONSTRAINT ck_recitation_grade_changes_new_grade CHECK (new_grade IS NULL OR new_grade IN ('excellent', 'good', 'acceptable', 'needs_review', 'repeat')),
    CONSTRAINT ck_recitation_grade_changes_differs CHECK (
        previous_grade IS DISTINCT FROM new_grade OR previous_notes IS DISTINCT FROM new_notes
    )
);

CREATE INDEX idx_recitation_grade_changes_entry_changed_at
    ON recitation_grade_changes (queue_entry_id, changed_at);

-- Append-only teacher decisions on a student's Surah.
CREATE TABLE surah_assessments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    student_id UUID NOT NULL,
    circle_id UUID NOT NULL,
    surah_id INTEGER NOT NULL,
    outcome VARCHAR(20) NOT NULL,
    assessed_by UUID NOT NULL,
    assessed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    idempotency_key VARCHAR(128) NOT NULL,
    CONSTRAINT fk_surah_assessments_student_id FOREIGN KEY (student_id) REFERENCES users(id),
    CONSTRAINT fk_surah_assessments_circle_id FOREIGN KEY (circle_id) REFERENCES circles(id),
    CONSTRAINT fk_surah_assessments_surah_id FOREIGN KEY (surah_id) REFERENCES quran_surahs(id),
    CONSTRAINT fk_surah_assessments_assessed_by FOREIGN KEY (assessed_by) REFERENCES users(id),
    CONSTRAINT ck_surah_assessments_outcome CHECK (outcome IN ('memorized', 'needs_revision', 'deferred')),
    CONSTRAINT uq_surah_assessments_idempotency UNIQUE (assessed_by, idempotency_key)
);

CREATE INDEX idx_surah_assessments_student_surah_latest
    ON surah_assessments (student_id, surah_id, assessed_at DESC, id DESC);

CREATE INDEX idx_memorization_progress_student_surah
    ON memorization_progress (student_id, surah_id);

CREATE INDEX idx_memorization_progress_circle_student
    ON memorization_progress (circle_id, student_id);

CREATE INDEX idx_session_attendance_user_session
    ON session_attendance (user_id, session_id);
