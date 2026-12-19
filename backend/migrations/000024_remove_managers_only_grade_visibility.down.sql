-- Restores the 000017 CHECK so managers_only is accepted again.
-- IRREVERSIBLE DATA: sessions converted by the up migration stay
-- managers_and_student, because their former managers_only value was not kept.
ALTER TABLE sessions DROP CONSTRAINT ck_sessions_queue_grade_visibility;
ALTER TABLE sessions ADD CONSTRAINT ck_sessions_queue_grade_visibility CHECK (queue_grade_visibility IN ('managers_and_student', 'managers_only', 'all_participants'));
