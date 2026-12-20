-- 000028_recitation_range_across_surahs.down.sql
-- Refuses to run while a range across Surahs exists, because the earlier
-- columns would turn it into a wrong range in one Surah.

-- After a timeout or a refusal: migrate force 28.
SET LOCAL lock_timeout = '5s';

LOCK TABLE recitation_queue, memorization_progress IN ACCESS EXCLUSIVE MODE;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM recitation_queue WHERE to_surah_id IS NOT NULL)
        OR EXISTS (SELECT 1 FROM memorization_progress WHERE to_surah_id IS NOT NULL) THEN
        RAISE EXCEPTION 'cannot roll back recitation range migration while a range across Surahs exists';
    END IF;
END
$$;

ALTER TABLE memorization_progress
    DROP CONSTRAINT ck_progress_ayah_range,
    DROP COLUMN to_surah_id;

ALTER TABLE recitation_queue
    DROP CONSTRAINT ck_recitation_queue_ayah_range,
    DROP COLUMN to_surah_id,
    ADD CONSTRAINT ck_recitation_queue_ayah_range CHECK (from_ayah > 0 AND to_ayah >= from_ayah);
