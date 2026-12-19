-- F-003 / ADR-018 amendment (2026-12-19): students always see their own grades
-- and notes, so the managers_only grade visibility is removed. Converted
-- sessions reveal past grades and notes to the graded student.

-- Fail fast instead of queueing every sessions query behind a long transaction.
-- After a timeout: migrate force 23, then retry.
SET LOCAL lock_timeout = '5s';

-- Dropping the CHECK first takes the table lock that keeps a concurrent writer
-- from storing managers_only between the conversion and the new CHECK.
ALTER TABLE sessions DROP CONSTRAINT ck_sessions_queue_grade_visibility;

-- Conversion is an effective policy change, so the policy version advances.
UPDATE sessions
SET queue_grade_visibility = 'managers_and_student',
    queue_policy_version = queue_policy_version + 1
WHERE queue_grade_visibility = 'managers_only';

ALTER TABLE sessions ADD CONSTRAINT ck_sessions_queue_grade_visibility CHECK (queue_grade_visibility IN ('managers_and_student', 'all_participants'));
