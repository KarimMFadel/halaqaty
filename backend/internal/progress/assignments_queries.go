package progress

// circleStudentsForStaffQuery returns no row unless the caller is current staff
// of an active circle.
const circleStudentsForStaffQuery = `
SELECT ARRAY(
    SELECT m.user_id::text
    FROM circle_members m
    JOIN users u ON u.id = m.user_id AND u.deleted_at IS NULL
    WHERE m.circle_id = c.id AND m.role = 'student'
    ORDER BY m.user_id
)
FROM circles c
JOIN circle_members staff ON staff.circle_id = c.id AND staff.user_id = $1::uuid AND staff.role IN ('teacher', 'supervisor')
JOIN users caller ON caller.id = staff.user_id AND caller.deleted_at IS NULL
WHERE c.id = $2::uuid AND NOT c.is_archived`

// listOpenPartsQuery returns the parts that still have something to recite, of
// current students in active circles. A null $1 means every circle, and a null
// $2 every student.
//
// Ayahs are numbered from the start of the Quran, so that what was recited can
// be subtracted from a part. A turn counts when its session started after the
// part was set and it was not graded "repeat" (ADR-044). The entry's own
// started_at cannot tell: completing a turn clears it. partly_recited is false
// when nothing of the part was recited.
//
// The array of offsets and MATERIALIZED keep a full circle fast: joining the
// Surahs instead repeats the subtraction for each of them.
const listOpenPartsQuery = `
WITH ` + surahOffsetsCTE + `,
offsets AS (SELECT array_agg(ayahs_before ORDER BY id) AS before FROM surah_offsets),
assigned AS (
    SELECT a.*, c.name AS circle_name,
           int4multirange(int4range((before[a.surah_id] + a.from_ayah)::int, (before[COALESCE(a.to_surah_id, a.surah_id)] + a.to_ayah)::int, '[]')) AS ayahs
    FROM next_assignments a
    JOIN circle_members m ON m.circle_id = a.circle_id AND m.user_id = a.student_id AND m.role = 'student'
    JOIN users u ON u.id = a.student_id AND u.deleted_at IS NULL
    JOIN circles c ON c.id = a.circle_id AND NOT c.is_archived
    CROSS JOIN offsets
    WHERE ($1::uuid IS NULL OR a.circle_id = $1::uuid) AND ($2::uuid IS NULL OR a.student_id = $2::uuid)
),
remaining AS MATERIALIZED (
    SELECT assigned.*, ayahs - COALESCE((
        SELECT range_agg(int4range((before[p.surah_id] + p.from_ayah)::int, (before[COALESCE(p.to_surah_id, p.surah_id)] + p.to_ayah)::int, '[]'))
        FROM memorization_progress p
        JOIN sessions s ON s.id = p.session_id AND s.actual_start > assigned.set_at
        CROSS JOIN offsets
        WHERE p.student_id = assigned.student_id AND p.circle_id = assigned.circle_id AND p.type = assigned.part
          AND p.grade IS DISTINCT FROM 'repeat'
    ), '{}'::int4multirange) AS unrecited
    FROM assigned
)
SELECT r.circle_id::text, r.circle_name, r.student_id::text, r.part, r.set_at,
       r.surah_id, r.from_ayah, r.to_surah_id, r.to_ayah,
       r.unrecited <> r.ayahs AS partly_recited,
       first.id, (lower(r.unrecited) - first.ayahs_before)::int,
       NULLIF(last.id, first.id), (upper(r.unrecited) - 1 - last.ayahs_before)::int
FROM remaining r
JOIN surah_offsets first ON lower(r.unrecited) BETWEEN first.ayahs_before + 1 AND first.ayahs_before + first.ayah_count
JOIN surah_offsets last ON upper(r.unrecited) - 1 BETWEEN last.ayahs_before + 1 AND last.ayahs_before + last.ayah_count
ORDER BY r.circle_name, r.circle_id, r.student_id, array_position(ARRAY['new_memorization', 'revision', 'old_revision'], r.part::text)`

// setAssignmentPartQuery restarts the part even when the range is the same.
const setAssignmentPartQuery = `
INSERT INTO next_assignments (circle_id, student_id, part, surah_id, from_ayah, to_surah_id, to_ayah)
VALUES ($1::uuid, $2::uuid, $3, $4, $5, $6, $7)
ON CONFLICT (circle_id, student_id, part) DO UPDATE
SET surah_id = EXCLUDED.surah_id, from_ayah = EXCLUDED.from_ayah,
    to_surah_id = EXCLUDED.to_surah_id, to_ayah = EXCLUDED.to_ayah, set_at = EXCLUDED.set_at`

const clearAssignmentPartQuery = `
DELETE FROM next_assignments
WHERE circle_id = $1::uuid AND student_id = $2::uuid AND part = $3`
