package progress

import "github.com/KarimMFadel/halaqaty/backend/internal/platform/historysql"

const listGradedRecitationsQuery = scopedCTEs + `
SELECT r.id::text, r.surah_id, r.from_ayah, r.to_surah_id, r.to_ayah,
       (first.ayahs_before + r.from_ayah)::int, (last.ayahs_before + r.to_ayah)::int,
       r.grade, COALESCE(r.notes, ''), r.completed_at
FROM scoped_recitations r
JOIN surah_offsets first ON first.id = r.surah_id
JOIN surah_offsets last ON last.id = COALESCE(r.to_surah_id, r.surah_id)
WHERE r.grade IS NOT NULL
ORDER BY r.completed_at DESC, r.id DESC`

const planForEachListQuery = `SET LOCAL plan_cache_mode = force_custom_plan`

// listStaffStudentsQuery lists the current students of the circles in $1, with
// when they joined, and everyone else with a turn recorded there after $2.
var listStaffStudentsQuery = `
SELECT COALESCE(m.user_id, r.student_id)::text, COALESCE(m.circle_id, r.circle_id)::text, m.joined_at, COALESCE(m.display_name, '')
FROM (
    SELECT m.circle_id, m.user_id, m.joined_at, ` + historysql.PersonName("m.user_id") + ` AS display_name
    FROM circle_members m
    JOIN users u ON u.id = m.user_id AND u.deleted_at IS NULL
    WHERE m.circle_id = ANY($1::uuid[]) AND m.role = 'student'
) m
FULL JOIN (
    SELECT DISTINCT circle_id, student_id FROM memorization_progress WHERE circle_id = ANY($1::uuid[]) AND created_at > $2
) r ON r.circle_id = m.circle_id AND r.student_id = m.user_id`

// listRecentTurnsQuery totals the turns after $3 by student and by the Surahs
// that they start and end in. Its weak grades are those of listSurahInsightsQuery.
const listRecentTurnsQuery = staffScopedCTEs + `
SELECT student_id::text, circle_id::text, surah_id, COALESCE(to_surah_id, surah_id), MAX(completed_at),
       COUNT(*) FILTER (WHERE grade IN ('needs_review', 'repeat'))
FROM scoped_recitations
WHERE created_at > $3 AND completed_at > $3
GROUP BY student_id, circle_id, surah_id, to_surah_id`

// listQuietStudentsQuery returns the current students in scope whose last
// recitation in the circle, or joining it if later, was before $3, when the
// circle ended at least $4 sessions since that they were not excused from.
const listQuietStudentsQuery = staffScopedCTEs + `,
quiet AS (
    SELECT m.user_id AS student_id, m.circle_id, GREATEST(l.at, m.joined_at) AS since, COALESCE(l.at >= m.joined_at, FALSE) AS has_recited
    FROM scope
    JOIN circle_members m ON m.circle_id = scope.circle_id AND m.user_id = scope.student_id AND m.role = 'student'
    JOIN users u ON u.id = m.user_id AND u.deleted_at IS NULL
    LEFT JOIN (
        SELECT student_id, circle_id, MAX(completed_at) AS at FROM scoped_recitations GROUP BY student_id, circle_id
    ) l ON l.student_id = m.user_id AND l.circle_id = m.circle_id
)
SELECT q.student_id::text, q.circle_id::text, q.since, q.has_recited
FROM quiet q
WHERE q.since < $3 AND $4 <= (
    SELECT COUNT(*)
    FROM sessions s
    WHERE s.circle_id = q.circle_id AND s.status = 'ended' AND s.actual_start > q.since
      AND NOT EXISTS (
          SELECT 1 FROM scoped_attendance a
          WHERE a.session_id = s.id AND a.student_id = q.student_id AND a.status = 'excused'
      )
)
ORDER BY q.since, q.student_id, q.circle_id`

// listCompleteSurahsQuery returns which of the students' Surahs, given as the
// arrays $3 to $5, are fully recited in the circle, and whether that is good
// news: no Ayah's last grade is weak, which was not yet so at $6. A turn without
// a grade does not make up for a weak one. The grades of a Surah travel as arrays:
// joining parts to itself takes minutes. Without a turn since $6, nothing is new,
// and they are left out. It splits a range across Surahs like recitation_parts,
// but only into the Surahs asked for. It looks up each of them by index, with a scope of
// its own that OFFSET 0 keeps apart: joined as one set, PostgreSQL reads and
// sorts through the whole history of every circle. The caller asks only about
// students of its StaffScope, because that scope of its own checks none.
const listCompleteSurahsQuery = staffScopedCTEs + `,
wanted AS (
    SELECT w.student_id, w.circle_id, q.id AS surah_id, q.ayah_count
    FROM unnest($3::uuid[], $4::uuid[], $5::int[]) AS w(student_id, circle_id, surah_id)
    JOIN quran_surahs q ON q.id = w.surah_id
),
parts AS (
    SELECT w.student_id, w.circle_id, w.surah_id, w.ayah_count, int4range(r.from_ayah, r.to_ayah, '[]') AS ayahs, r.grade, r.completed_at
    FROM wanted w
    CROSS JOIN LATERAL (
        WITH scope AS (SELECT w.student_id, w.circle_id, w.circle_id AS attendance_circle_id, NULL::timestamptz AS access_until)
        SELECT * FROM (` + scopedRecitations + `) one
        WHERE one.surah_id = w.surah_id AND one.to_surah_id IS NULL
        OFFSET 0
    ) r
    UNION ALL
    SELECT w.student_id, w.circle_id, w.surah_id, w.ayah_count,
           int4range(CASE WHEN w.surah_id = r.surah_id THEN r.from_ayah ELSE 1 END,
                     CASE WHEN w.surah_id = r.to_surah_id THEN r.to_ayah ELSE w.ayah_count END, '[]'),
           r.grade, r.completed_at
    FROM wanted w
    JOIN scoped_recitations r ON r.student_id = w.student_id AND r.circle_id = w.circle_id
    WHERE r.to_surah_id IS NOT NULL AND w.surah_id BETWEEN r.surah_id AND r.to_surah_id
),
complete AS (
    SELECT student_id, circle_id, surah_id, MAX(completed_at) AS last_recited_at,
           COALESCE(range_agg(ayahs) FILTER (WHERE completed_at <= $6)
               @> int4range(1, ayah_count, '[]'), FALSE) AS was_complete,
           array_agg(ayahs) FILTER (WHERE grade IS NOT NULL) AS graded_ayahs,
           array_agg(grade) FILTER (WHERE grade IS NOT NULL) AS grades,
           array_agg(completed_at) FILTER (WHERE grade IS NOT NULL) AS graded_at
    FROM parts
    GROUP BY student_id, circle_id, surah_id, ayah_count
    HAVING range_agg(ayahs) @> int4range(1, ayah_count, '[]')
)
SELECT c.student_id::text, c.circle_id::text, c.surah_id, c.last_recited_at,
       NOT weak.is_left AND (NOT c.was_complete OR weak.was_left)
FROM complete c
CROSS JOIN LATERAL (
    WITH graded AS MATERIALIZED (
        SELECT * FROM unnest(c.graded_ayahs, c.grades, c.graded_at) AS g(ayahs, grade, completed_at)
        WHERE c.last_recited_at > $6
    )
    SELECT COALESCE(bool_or(NOT COALESCE(later.made_up @> w.ayahs, FALSE)), FALSE) AS is_left,
           COALESCE(bool_or(w.completed_at <= $6 AND NOT COALESCE(later.was_made_up @> w.ayahs, FALSE)), FALSE) AS was_left
    FROM graded w
    CROSS JOIN LATERAL (
        SELECT range_agg(r.ayahs) AS made_up, range_agg(r.ayahs) FILTER (WHERE r.completed_at <= $6) AS was_made_up
        FROM graded r
        WHERE r.completed_at > w.completed_at AND r.grade NOT IN ('needs_review', 'repeat')
    ) later
    WHERE w.grade IN ('needs_review', 'repeat')
) weak
ORDER BY c.last_recited_at DESC, c.student_id, c.circle_id, c.surah_id`

// listStaffDecisionsQuery is newest first.
const listStaffDecisionsQuery = staffScopedCTEs + `
SELECT student_id::text, circle_id::text, surah_id, outcome, assessed_at
FROM scoped_assessments
ORDER BY assessed_at DESC, id DESC`

const latestSessionCircleQuery = `
SELECT circle_id::text FROM sessions
WHERE circle_id = ANY($1::uuid[]) AND status = 'ended' AND actual_start IS NOT NULL
ORDER BY actual_start DESC, id DESC
LIMIT 1`

// listLastSessionStudentsQuery lists who was recorded in the last $2 ended
// sessions of circle $1 that recorded anyone.
const listLastSessionStudentsQuery = `
SELECT s.id::text, a.user_id::text
FROM (
    SELECT id FROM sessions
    WHERE circle_id = $1::uuid AND status = 'ended' AND actual_start IS NOT NULL
      AND EXISTS (SELECT 1 FROM session_attendance WHERE session_id = sessions.id AND finalized_at IS NOT NULL)
    ORDER BY actual_start DESC, id DESC
    LIMIT $2
) s
JOIN session_attendance a ON a.session_id = s.id AND a.finalized_at IS NOT NULL`

// listLastSessionsQuery totals the sessions in $3, oldest first. Erased people
// count, as in every total.
const listLastSessionsQuery = staffScopedCTEs + `
SELECT s.id::text, COUNT(*) FILTER (WHERE ` + attendedCondition + `),
       COUNT(*) FILTER (WHERE ` + attendedCondition + ` AND p.session_id IS NOT NULL), COUNT(*)
FROM scoped_attendance a
JOIN sessions s ON s.id = a.session_id
LEFT JOIN (
    SELECT DISTINCT student_id, session_id FROM scoped_recitations WHERE session_id = ANY($3::uuid[])
) p ON p.session_id = a.session_id AND p.student_id = a.student_id
WHERE a.session_id = ANY($3::uuid[]) AND a.status IS NOT NULL
GROUP BY s.id, s.actual_start
ORDER BY s.actual_start, s.id`

// listNamesQuery serves callers that already know the students are theirs.
var listNamesQuery = `
SELECT student_id::text, ` + historysql.PersonName("student_id") + ` AS display_name
FROM unnest($1::uuid[]) AS student_id
ORDER BY display_name, student_id`
