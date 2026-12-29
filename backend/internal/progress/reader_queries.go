package progress

import "github.com/KarimMFadel/halaqaty/backend/internal/platform/historysql"

const listSurahsQuery = `
SELECT id, name_arabic, name_transliterated, ayah_count
FROM quran_surahs
ORDER BY id`

const getSurahQuery = `
SELECT id, name_arabic, name_transliterated, ayah_count
FROM quran_surahs
WHERE id = $1`

// listPassesQuery orders by queue entry, not record ID, because data-model.md
// breaks status ties that way.
const listPassesQuery = scopedCTEs + `
SELECT surah_id, from_ayah, to_ayah, type, completed_at
FROM recitation_parts
WHERE $5::int IS NULL OR surah_id = $5
ORDER BY completed_at DESC, queue_entry_id DESC`

var selectAssessments = scopedCTEs + `
SELECT a.id::text, a.circle_id::text, c.name, a.surah_id, q.name_arabic, q.name_transliterated, a.outcome,
       ` + historysql.PersonName("a.assessed_by") + `, a.assessed_at
FROM scoped_assessments a
JOIN circles c ON c.id = a.circle_id
JOIN quran_surahs q ON q.id = a.surah_id`

var listAssessmentsQuery = selectAssessments + `
WHERE $5::int IS NULL OR a.surah_id = $5
ORDER BY a.assessed_at DESC, a.id DESC`

const recitationColumns = `r.id::text, r.session_id::text, r.circle_id::text, c.name, r.surah_id, q.name_arabic, q.name_transliterated,
       r.from_ayah, r.to_surah_id, last.name_arabic, last.name_transliterated, r.to_ayah, r.type, r.grade, r.notes, r.completed_at, r.updated_after_access`

const recitationSource = `
FROM scoped_recitations r
JOIN circles c ON c.id = r.circle_id
JOIN quran_surahs q ON q.id = r.surah_id
LEFT JOIN quran_surahs last ON last.id = r.to_surah_id`

const selectRecitations = scopedCTEs + `
SELECT ` + recitationColumns + recitationSource

const getRecitationQuery = selectRecitations + `
WHERE r.id = $5::uuid`

const listSurahRecitationsQuery = selectRecitations + `
WHERE $5 BETWEEN r.surah_id AND COALESCE(r.to_surah_id, r.surah_id)
  AND ($6::timestamptz IS NULL OR (r.completed_at, r.id) < ($6, $7::uuid))
ORDER BY r.completed_at DESC, r.id DESC
LIMIT $8`

const listSessionRecitationsQuery = selectRecitations + `
WHERE r.session_id = ANY($5::uuid[])
ORDER BY r.completed_at DESC, r.id DESC`

// listEndedSessionTurnsQuery reads a session for its staff. Someone erased
// without a kept name has no identity to list the turn under.
var listEndedSessionTurnsQuery = scopedCTEs + `
SELECT r.student_id::text, ` + historysql.PersonName("r.student_id") + `, ` + recitationColumns + recitationSource + `
JOIN sessions s ON s.id = r.session_id
WHERE r.session_id = $5::uuid AND s.status = 'ended' AND ` + historysql.PersonShown("r.student_id") + `
ORDER BY r.completed_at, r.id`

// listSessionsQuery converts whole days in the student's timezone to instants,
// so a day is complete across daylight-saving changes.
const listSessionsQuery = scopedCTEs + `,
student_zone AS (
    SELECT COALESCE((SELECT p.timezone FROM profiles p JOIN scope ON p.user_id = scope.student_id), 'UTC') AS name
)
SELECT s.session_id::text, s.circle_id::text, c.name, s.actual_start, s.status, s.attended, s.practiced
FROM student_sessions s
JOIN circles c ON c.id = s.circle_id
CROSS JOIN student_zone zone
WHERE (s.practiced OR NOT $5::boolean)
  AND ($6::date IS NULL OR s.actual_start >= $6::date::timestamp AT TIME ZONE zone.name)
  AND ($7::date IS NULL OR s.actual_start < ($7::date + 1)::timestamp AT TIME ZONE zone.name)
  AND ($8::timestamptz IS NULL OR (s.actual_start, s.session_id) < ($8, $9::uuid))
ORDER BY s.actual_start DESC, s.session_id DESC
LIMIT $10`

// listCirclesQuery sorts circles without a session last, at the epoch.
const listCirclesQuery = scopedCTEs + `,
current_circles AS (
    SELECT m.circle_id
    FROM scope
    JOIN circle_members m ON m.user_id = scope.student_id AND m.role = 'student'
    WHERE scope.circle_id IS NULL OR m.circle_id = scope.circle_id
),
circle_totals AS (
    SELECT circle_id,
           COUNT(*) FILTER (WHERE attended) AS attended_sessions,
           COUNT(*) FILTER (WHERE attended AND practiced) AS practiced_sessions,
           MAX(actual_start) AS last_session_at
    FROM student_sessions
    GROUP BY circle_id
),
history AS (
    SELECT circle_id, cc.circle_id IS NOT NULL AS is_active_member,
           COALESCE(t.attended_sessions, 0) AS attended_sessions,
           COALESCE(t.practiced_sessions, 0) AS practiced_sessions,
           t.last_session_at,
           COALESCE(t.last_session_at, 'epoch'::timestamptz) AS sort_at
    FROM current_circles cc
    FULL JOIN circle_totals t USING (circle_id)
)
SELECT h.circle_id::text, c.name, h.is_active_member, h.attended_sessions, h.practiced_sessions, h.last_session_at
FROM history h
JOIN circles c ON c.id = h.circle_id
WHERE (h.is_active_member OR NOT $5::boolean)
  AND ($6::timestamptz IS NULL OR (h.sort_at, h.circle_id) < ($6, $7::uuid))
ORDER BY h.sort_at DESC, h.circle_id DESC
LIMIT $8`

const studentTimezoneQuery = scopedCTEs + `
SELECT COALESCE(p.timezone, 'UTC')
FROM scope
LEFT JOIN profiles p ON p.user_id = scope.student_id`

const listSessionFactsQuery = scopedCTEs + `
SELECT s.actual_start, ` + sessionFactColumns + `
FROM student_sessions s
ORDER BY s.actual_start, s.session_id`

// sessionFactColumns follows actual_start, in the field order of sessionFacts.
const sessionFactColumns = `COALESCE(s.status, ''), COALESCE(s.attended, FALSE),
       COALESCE(s.recitation_count, 0), COALESCE(s.recited_ayahs, 0)`

// listStudentSessionsQuery returns each student's sessions after $5, oldest
// first, or one row with a null start for a student without any.
//
// The support count covers the whole history, so it is computed here: a circle's
// history is too slow to load. It counts the ended sessions attended since the
// last one with a recitation or an absence. An excused session without a
// recitation is not attended, so it neither adds nor resets.
//
// It follows the single-student rules: a person is listed with a visible record,
// or to current staff as a current student. Former staff never learn who is
// still a member, and an erased person has no identity to list.
var listStudentSessionsQuery = scopedCTEs + `,
last_practice AS (
    SELECT student_id, MAX(completed_at) AS at FROM scoped_recitations GROUP BY student_id
),
recorded_students AS (
    SELECT student_id FROM last_practice
    UNION
    SELECT student_id FROM scoped_attendance
    UNION
    SELECT student_id FROM scoped_assessments
),
support_resets AS (
    SELECT DISTINCT ON (student_id) student_id, actual_start, session_id
    FROM student_sessions
    WHERE ended AND (practiced OR status = 'absent')
    ORDER BY student_id, actual_start DESC, session_id DESC
),
support_counts AS (
    SELECT s.student_id, COUNT(*) AS sessions
    FROM student_sessions s
    LEFT JOIN support_resets reset ON reset.student_id = s.student_id
    WHERE s.ended AND s.attended
      AND (reset.student_id IS NULL OR (s.actual_start, s.session_id) > (reset.actual_start, reset.session_id))
    GROUP BY s.student_id
),
current_students AS (
    SELECT m.user_id AS student_id
    FROM scope
    JOIN circle_members m ON m.circle_id = scope.circle_id AND m.user_id = scope.student_id AND m.role = 'student'
    JOIN users u ON u.id = m.user_id AND u.deleted_at IS NULL
    WHERE scope.access_until IS NULL
)
SELECT scope.student_id::text,
       ` + historysql.PersonName("scope.student_id") + ` AS display_name,
       CASE WHEN scope.access_until IS NULL THEN c.student_id IS NOT NULL END,
       l.at,
       CASE WHEN scope.access_until IS NULL THEN COALESCE(support.sessions, 0) END,
       s.actual_start, ` + sessionFactColumns + `
FROM scope
LEFT JOIN recorded_students r ON r.student_id = scope.student_id
LEFT JOIN support_counts support ON support.student_id = scope.student_id
LEFT JOIN student_sessions s ON s.student_id = scope.student_id AND s.actual_start > $5
LEFT JOIN current_students c ON c.student_id = scope.student_id
LEFT JOIN last_practice l ON l.student_id = scope.student_id
WHERE (r.student_id IS NOT NULL OR c.student_id IS NOT NULL)
  AND ` + historysql.PersonShown("scope.student_id") + `
ORDER BY display_name, scope.student_id, s.actual_start, s.session_id`

// listSurahInsightsQuery ignores withheld grades, because they are null.
const listSurahInsightsQuery = scopedCTEs + `
SELECT r.surah_id, q.name_arabic, q.name_transliterated, COUNT(*) AS weak_grade_count, COUNT(DISTINCT r.student_id) AS student_count
FROM recitation_parts r
JOIN quran_surahs q ON q.id = r.surah_id
WHERE r.grade IN ('needs_review', 'repeat') AND r.completed_at > $5
GROUP BY r.surah_id, q.name_arabic, q.name_transliterated
ORDER BY weak_grade_count DESC, student_count DESC, r.surah_id`
