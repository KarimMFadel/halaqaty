-- 000029_quran_division_boundaries.down.sql
-- Holds only reference data that the up migration restores.

-- After a timeout: migrate force 29.
SET LOCAL lock_timeout = '5s';

DELETE FROM quran_divisions;
