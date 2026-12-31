package progress

import "github.com/KarimMFadel/halaqaty/backend/internal/platform/historysql"

// circleRelationQuery returns no row for a missing circle or a closed caller
// account, which the resolver treats as forbidden.
const circleRelationQuery = `
SELECT staff.role,
       (SELECT MAX(p.ended_at) FROM circle_staff_periods p WHERE p.circle_id = c.id AND p.user_id = caller.id),
       EXISTS (
           SELECT 1
           FROM circle_members m
           JOIN users student ON student.id = m.user_id AND student.deleted_at IS NULL
           WHERE m.circle_id = c.id AND m.user_id = $3::uuid AND m.role = 'student'
       ),
       c.is_archived
FROM users caller
JOIN circles c ON c.id = $2::uuid
LEFT JOIN circle_members staff
    ON staff.circle_id = c.id AND staff.user_id = caller.id AND staff.role IN ('teacher', 'supervisor')
WHERE caller.id = $1::uuid AND caller.deleted_at IS NULL`

// listFormerCirclesQuery must agree with circleRelationQuery on who is former staff.
const listFormerCirclesQuery = `
SELECT c.id::text, c.name, MAX(p.ended_at) AS access_until
FROM users caller
JOIN circle_staff_periods p ON p.user_id = caller.id AND p.ended_at IS NOT NULL
JOIN circles c ON c.id = p.circle_id
WHERE caller.id = $1::uuid AND caller.deleted_at IS NULL
  AND NOT EXISTS (
      SELECT 1
      FROM circle_members staff
      WHERE staff.circle_id = c.id AND staff.user_id = caller.id AND staff.role IN ('teacher', 'supervisor')
  )
GROUP BY c.id, c.name
ORDER BY access_until DESC, c.id DESC`

// listStaffCirclesQuery must agree with circleRelationQuery on who is current
// staff of an active circle.
const listStaffCirclesQuery = `
SELECT c.id::text, c.name, staff.role = 'teacher'
FROM users caller
JOIN circle_members staff ON staff.user_id = caller.id AND staff.role IN ('teacher', 'supervisor')
JOIN circles c ON c.id = staff.circle_id AND NOT c.is_archived
WHERE caller.id = $1::uuid AND caller.deleted_at IS NULL
ORDER BY staff.joined_at, c.id`

// circleStudentIDsQuery lists everyone who is or may have been a student of the
// circle. It grants nothing: listStudentSessionsQuery shows only those whom the
// scope allows.
const circleStudentIDsQuery = `
SELECT user_id::text FROM circle_members WHERE circle_id = $1::uuid AND role = 'student'
UNION
SELECT student_id::text FROM memorization_progress WHERE circle_id = $1::uuid
UNION
SELECT student_id::text FROM surah_assessments WHERE circle_id = $1::uuid
UNION
SELECT a.user_id::text FROM session_attendance a JOIN sessions s ON s.id = a.session_id WHERE s.circle_id = $1::uuid`

// surahOffsetsCTE numbers Ayahs from the start of the Quran: Ayah n of a Surah is
// ayahs_before + n.
const surahOffsetsCTE = `surah_offsets AS (
    SELECT id, ayah_count, SUM(ayah_count) OVER (ORDER BY id) - ayah_count AS ayahs_before FROM quran_surahs
)`

// scopedCTEs holds the access rules as SQL. Every progress query starts with it
// and reads only from the scoped_* sets, and from recitation_parts, so the
// cutoff applies before any filter, total, or page. Parameters $1 to $4 come
// from Scope.args.
//
// recitation_parts splits a range across Surahs into one row per Surah, for
// rules about a single Surah; scoped_recitations keeps one row per turn, for
// lists and counts (ADR-033). Filter the parts by Surah, time, or grade: all of
// them, for a circle with Juz-long turns, are too many to total. That is why
// recited Ayahs come from surah_offsets, the Ayahs before each Surah, instead.
//
// Each part carries the turn's grade, which only the circle's weak-Surah insight
// uses. Karim has not decided whether a weak grade on a long range counts there.
// To exclude it, add "r.to_surah_id IS NULL" to listSurahInsightsQuery over
// scoped_recitations.
//
// Any change after former staff left hides both the grade and the note: code
// that keeps no history may have edited either one, so the row cannot prove
// which value they knew. created_at separates a change from the first write.
const scopedCTEs = `
WITH scope AS (
    SELECT student_id, $2::uuid AS circle_id,
           $3::uuid AS attendance_circle_id, $4::timestamptz AS access_until
    FROM unnest($1::uuid[]) AS student_id
),
scoped_recitations AS (` + scopedRecitations + `),
recitation_parts AS (` + recitationParts + `),
` + surahOffsetsCTE + `,
scoped_assessments AS (` + scopedAssessments + `),
scoped_attendance AS (` + scopedAttendance + `),
student_sessions AS (
    SELECT COALESCE(a.student_id, p.student_id) AS student_id, s.id AS session_id, s.circle_id, s.actual_start,
           s.status = 'ended' AS ended, a.status,
           ` + attendedCondition + ` AS attended,
           p.session_id IS NOT NULL AS practiced,
           COALESCE(p.recitation_count, 0) AS recitation_count, COALESCE(p.recited_ayahs, 0) AS recited_ayahs
    FROM scoped_attendance a
    FULL JOIN (
        SELECT r.student_id, r.session_id, COUNT(*) AS recitation_count,
               SUM(r.to_ayah - r.from_ayah + 1 + COALESCE(last.ayahs_before - first.ayahs_before, 0)) AS recited_ayahs
        FROM scoped_recitations r
        LEFT JOIN surah_offsets first ON first.id = r.surah_id AND r.to_surah_id IS NOT NULL
        LEFT JOIN surah_offsets last ON last.id = r.to_surah_id
        GROUP BY r.student_id, r.session_id
    ) p ON p.session_id = a.session_id AND p.student_id = a.student_id
    JOIN sessions s ON s.id = COALESCE(a.session_id, p.session_id)
    WHERE s.actual_start IS NOT NULL
)`

// staffScopedCTEs holds the same rules for students of several circles at once,
// as $1 and $2, two arrays of the same length. Both come from a StaffScope,
// which has no former staff, so it has no cutoff. The sets are not materialized:
// ten circles are too much history to read whole, so filter them, and filter
// created_at too, which finds recent turns without looking up each one.
const staffScopedCTEs = `
WITH scope AS (
    SELECT student_id, circle_id, circle_id AS attendance_circle_id, NULL::timestamptz AS access_until
    FROM unnest($1::uuid[], $2::uuid[]) AS pair(student_id, circle_id)
),
scoped_recitations AS NOT MATERIALIZED (` + scopedRecitations + `),
scoped_assessments AS NOT MATERIALIZED (` + scopedAssessments + `),
scoped_attendance AS NOT MATERIALIZED (` + scopedAttendance + `)`

// attendedCondition reads attendance a and the student's recitations p of the
// same session, if any: an excused student who recited did attend.
const attendedCondition = `(a.status IN ('present', 'late') OR (a.status = 'excused' AND p.session_id IS NOT NULL))`

const scopedRecitations = `
    SELECT mp.id, mp.student_id, mp.queue_entry_id, mp.session_id, mp.circle_id, mp.surah_id, mp.from_ayah, mp.to_surah_id, mp.to_ayah, mp.type, e.completed_at, mp.created_at,
           CASE WHEN NOT later.changed THEN mp.grade END AS grade,
           CASE WHEN NOT later.changed THEN mp.notes END AS notes,
           later.changed AS updated_after_access
    FROM scope
    JOIN memorization_progress mp ON mp.student_id = scope.student_id
    JOIN recitation_queue_entries e ON e.id = mp.queue_entry_id
    CROSS JOIN LATERAL (
        SELECT scope.access_until IS NOT NULL AND (
            mp.updated_at > GREATEST(scope.access_until, mp.created_at)
            OR EXISTS (
                SELECT 1
                FROM recitation_grade_changes ch
                WHERE ch.queue_entry_id = mp.queue_entry_id AND ch.changed_at > scope.access_until
            )
        ) AS changed
    ) later
    WHERE e.completed_at IS NOT NULL
      AND (scope.circle_id IS NULL OR mp.circle_id = scope.circle_id)
      AND (scope.access_until IS NULL OR e.completed_at <= scope.access_until)
`

const recitationParts = `
    SELECT student_id, queue_entry_id, surah_id, from_ayah, to_ayah, type, grade, completed_at
    FROM scoped_recitations
    WHERE to_surah_id IS NULL
    UNION ALL
    SELECT r.student_id, r.queue_entry_id, s.id,
           CASE WHEN s.id = r.surah_id THEN r.from_ayah ELSE 1 END,
           CASE WHEN s.id = r.to_surah_id THEN r.to_ayah ELSE s.ayah_count END,
           r.type, r.grade, r.completed_at
    FROM scoped_recitations r
    JOIN quran_surahs s ON s.id BETWEEN r.surah_id AND r.to_surah_id
`

const scopedAssessments = `
    SELECT a.*
    FROM scope
    JOIN surah_assessments a ON a.student_id = scope.student_id
    WHERE (scope.circle_id IS NULL OR a.circle_id = scope.circle_id)
      AND (scope.access_until IS NULL OR a.assessed_at <= scope.access_until)
`

const scopedAttendance = `
    SELECT sa.user_id AS student_id, sa.session_id,
           CASE WHEN scope.access_until IS NULL THEN sa.effective_status
                ELSE COALESCE((
                    SELECT ac.new_status
                    FROM attendance_corrections ac
                    WHERE ac.session_id = sa.session_id AND ac.user_id = sa.user_id AND ac.at <= scope.access_until
                    ORDER BY ac.at DESC, ac.id DESC
                    LIMIT 1
                ), sa.base_status)
           END AS status
    FROM scope
    JOIN session_attendance sa ON sa.user_id = scope.student_id
    JOIN sessions s ON s.id = sa.session_id
    WHERE sa.finalized_at IS NOT NULL
      AND (scope.attendance_circle_id IS NULL OR s.circle_id = scope.attendance_circle_id)
      AND (scope.access_until IS NULL OR sa.finalized_at <= scope.access_until)
`

// hasVisibleRecordQuery is false for an erased person: their records count only
// in the circle's totals.
var hasVisibleRecordQuery = scopedCTEs + `
SELECT EXISTS (SELECT 1 FROM scope WHERE ` + historysql.PersonShown("scope.student_id") + `)
   AND (EXISTS (SELECT 1 FROM scoped_recitations)
    OR EXISTS (SELECT 1 FROM scoped_attendance)
    OR EXISTS (SELECT 1 FROM scoped_assessments))`
