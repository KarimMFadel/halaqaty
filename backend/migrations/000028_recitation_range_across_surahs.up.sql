-- 000028_recitation_range_across_surahs.up.sql
-- Lets one recitation range end in another Surah (ADR-033).
--
-- surah_id and from_ayah are the start; to_surah_id and to_ayah are the end.
-- to_surah_id is null whenever the range stays in one Surah, so existing rows
-- need no backfill.

-- After a timeout: migrate force 27, then retry.
SET LOCAL lock_timeout = '5s';

-- CASE, because OR would accept a backward range whose comparison with a null
-- end Surah is unknown.
ALTER TABLE recitation_queue
    ADD COLUMN to_surah_id INTEGER NULL,
    ADD CONSTRAINT fk_recitation_queue_to_surah_id FOREIGN KEY (to_surah_id) REFERENCES quran_surahs(id),
    DROP CONSTRAINT ck_recitation_queue_ayah_range,
    ADD CONSTRAINT ck_recitation_queue_ayah_range CHECK (
        from_ayah > 0 AND to_ayah > 0
        AND CASE WHEN to_surah_id IS NULL THEN to_ayah >= from_ayah ELSE to_surah_id > surah_id END
    );

-- The row holds the recited range, which may differ from the round's.
ALTER TABLE memorization_progress
    ADD COLUMN to_surah_id INTEGER NULL,
    ADD CONSTRAINT fk_progress_to_surah_id FOREIGN KEY (to_surah_id) REFERENCES quran_surahs(id),
    ADD CONSTRAINT ck_progress_ayah_range CHECK (
        from_ayah > 0 AND to_ayah > 0
        AND CASE WHEN to_surah_id IS NULL THEN to_ayah >= from_ayah ELSE to_surah_id > surah_id END
    );
