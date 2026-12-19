package progress

const getAssessmentQuery = selectAssessments + `
WHERE a.id = $5::uuid`

const lockAssessmentAccountsQuery = `
SELECT 1
FROM users
WHERE id = ANY($1::uuid[]) AND deleted_at IS NULL
ORDER BY id
FOR KEY SHARE`

const lockAssessmentMembershipsQuery = `
SELECT 1
FROM circles c
JOIN circle_members teacher ON teacher.circle_id = c.id AND teacher.user_id = $2::uuid AND teacher.role = 'teacher'
JOIN circle_members student ON student.circle_id = c.id AND student.user_id = $3::uuid AND student.role = 'student'
WHERE c.id = $1::uuid AND NOT c.is_archived
FOR SHARE OF c, teacher, student`

// insertAssessmentQuery returns no row when the teacher already used the key,
// after waiting for a concurrent attempt with the same key. The default
// assessed_at is the transaction start, which can be before a lock wait: staff
// who left during that wait would see the assessment as older than their cutoff.
const insertAssessmentQuery = `
INSERT INTO surah_assessments (student_id, circle_id, surah_id, outcome, assessed_by, idempotency_key, assessed_at)
VALUES ($1::uuid, $2::uuid, $3, $4, $5::uuid, $6, clock_timestamp())
ON CONFLICT (assessed_by, idempotency_key) DO NOTHING
RETURNING id::text`

const findRepeatedAssessmentQuery = `
SELECT id::text
FROM surah_assessments
WHERE student_id = $1::uuid AND circle_id = $2::uuid AND surah_id = $3 AND outcome = $4
  AND assessed_by = $5::uuid AND idempotency_key = $6`
