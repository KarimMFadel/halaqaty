-- ADR-044: what a student prepares for next time in a circle, at most one range
-- per part. Current values only; nothing here counts as progress.

SET LOCAL lock_timeout = '5s';

CREATE TABLE next_assignments (
    circle_id UUID NOT NULL,
    student_id UUID NOT NULL,
    part VARCHAR(30) NOT NULL,
    surah_id INTEGER NOT NULL,
    from_ayah INTEGER NOT NULL,
    to_surah_id INTEGER NULL,
    to_ayah INTEGER NOT NULL,
    set_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (circle_id, student_id, part),
    CONSTRAINT fk_next_assignments_membership FOREIGN KEY (circle_id, student_id)
        REFERENCES circle_members (circle_id, user_id) ON DELETE CASCADE,
    CONSTRAINT fk_next_assignments_surah_id FOREIGN KEY (surah_id) REFERENCES quran_surahs (id),
    CONSTRAINT fk_next_assignments_to_surah_id FOREIGN KEY (to_surah_id) REFERENCES quran_surahs (id),
    CONSTRAINT ck_next_assignments_part CHECK (part IN ('new_memorization', 'revision', 'old_revision')),
    -- The same rule as memorization_progress (ADR-033).
    CONSTRAINT ck_next_assignments_ayah_range CHECK (
        from_ayah > 0 AND to_ayah > 0
        AND CASE WHEN to_surah_id IS NULL THEN to_ayah >= from_ayah ELSE to_surah_id > surah_id END
    )
);
