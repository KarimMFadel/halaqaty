-- 000025_progress_history.down.sql
-- Refuses to discard recorded history. Open and inferred staff periods can be
-- rebuilt by the up migration; closed membership periods cannot.

-- After a timeout or a refusal: migrate force 25.
SET LOCAL lock_timeout = '5s';

LOCK TABLE circle_members, circle_staff_periods, recitation_grade_changes, surah_assessments IN ACCESS EXCLUSIVE MODE;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM circle_staff_periods WHERE source = 'membership' AND ended_at IS NOT NULL)
        OR EXISTS (SELECT 1 FROM recitation_grade_changes)
        OR EXISTS (SELECT 1 FROM surah_assessments) THEN
        RAISE EXCEPTION 'cannot roll back progress history migration while recorded history exists';
    END IF;
END
$$;

DROP INDEX idx_session_attendance_user_session;
DROP INDEX idx_memorization_progress_circle_student;
DROP INDEX idx_memorization_progress_student_surah;

DROP TABLE surah_assessments;
DROP TABLE recitation_grade_changes;

DROP TRIGGER trg_circle_members_staff_period ON circle_members;
DROP FUNCTION record_circle_staff_period();
DROP TABLE circle_staff_periods;
