package progress

// circleRelationQuery returns no row for a missing circle or a closed caller
// account, which the resolver treats as forbidden.
const circleRelationQuery = `
SELECT staff.role,
       (SELECT MAX(p.ended_at) FROM circle_staff_periods p WHERE p.circle_id = c.id AND p.user_id = caller.id),
       EXISTS (SELECT 1 FROM circle_members m WHERE m.circle_id = c.id AND m.user_id = $3::uuid AND m.role = 'student'),
       c.is_archived
FROM users caller
JOIN circles c ON c.id = $2::uuid
LEFT JOIN circle_members staff
    ON staff.circle_id = c.id AND staff.user_id = caller.id AND staff.role IN ('teacher', 'supervisor')
WHERE caller.id = $1::uuid AND caller.deleted_at IS NULL`

// scopedCTEs holds the access rules as SQL. Every progress query starts with it
// and reads only from the scoped_* sets, so the cutoff applies before any
// filter, total, or page. Parameters $1 to $4 come from Scope.args.
//
// A correction made after former staff left hides the changed value. A row
// updated after its newest change row was edited by code that keeps no history,
// so both values are hidden. created_at separates that from the first write.
const scopedCTEs = `
WITH scope AS (
    SELECT $1::uuid AS student_id, $2::uuid AS circle_id,
           $3::uuid AS attendance_circle_id, $4::timestamptz AS access_until
),
scoped_recitations AS (
    SELECT mp.id, mp.queue_entry_id, mp.session_id, mp.circle_id, mp.surah_id, mp.from_ayah, mp.to_ayah, mp.type, e.completed_at,
           CASE WHEN NOT withheld.grade THEN mp.grade END AS grade,
           CASE WHEN NOT withheld.notes THEN mp.notes END AS notes,
           withheld.grade OR withheld.notes AS updated_after_access
    FROM scope
    JOIN memorization_progress mp ON mp.student_id = scope.student_id
    JOIN recitation_queue_entries e ON e.id = mp.queue_entry_id
    CROSS JOIN LATERAL (
        SELECT scope.access_until IS NOT NULL
               AND mp.updated_at > GREATEST(scope.access_until, mp.created_at, MAX(ch.changed_at)) AS untracked,
               COALESCE(BOOL_OR(ch.previous_grade IS DISTINCT FROM ch.new_grade) FILTER (WHERE ch.changed_at > scope.access_until), FALSE) AS grade_changed,
               COALESCE(BOOL_OR(ch.previous_notes IS DISTINCT FROM ch.new_notes) FILTER (WHERE ch.changed_at > scope.access_until), FALSE) AS notes_changed
        FROM recitation_grade_changes ch
        WHERE ch.queue_entry_id = mp.queue_entry_id
    ) later
    CROSS JOIN LATERAL (
        SELECT later.untracked OR later.grade_changed AS grade, later.untracked OR later.notes_changed AS notes
    ) withheld
    WHERE e.completed_at IS NOT NULL
      AND (scope.circle_id IS NULL OR mp.circle_id = scope.circle_id)
      AND (scope.access_until IS NULL OR e.completed_at <= scope.access_until)
),
scoped_assessments AS (
    SELECT a.*
    FROM scope
    JOIN surah_assessments a ON a.student_id = scope.student_id
    WHERE (scope.circle_id IS NULL OR a.circle_id = scope.circle_id)
      AND (scope.access_until IS NULL OR a.assessed_at <= scope.access_until)
),
scoped_attendance AS (
    SELECT sa.session_id,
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
),
student_sessions AS (
    SELECT s.id AS session_id, s.circle_id, s.actual_start, a.status,
           a.status IN ('present', 'late') OR (a.status = 'excused' AND p.session_id IS NOT NULL) AS attended,
           p.session_id IS NOT NULL AS practiced
    FROM scoped_attendance a
    FULL JOIN (SELECT DISTINCT session_id FROM scoped_recitations) p ON p.session_id = a.session_id
    JOIN sessions s ON s.id = COALESCE(a.session_id, p.session_id)
    WHERE s.actual_start IS NOT NULL
)`

const hasVisibleRecordQuery = scopedCTEs + `
SELECT EXISTS (SELECT 1 FROM scoped_recitations)
    OR EXISTS (SELECT 1 FROM scoped_attendance)
    OR EXISTS (SELECT 1 FROM scoped_assessments)`
