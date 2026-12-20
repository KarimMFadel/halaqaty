-- 000027_quran_divisions.down.sql
-- Holds only reference data that the up migration restores.

-- After a timeout: migrate force 27.
SET LOCAL lock_timeout = '5s';

DROP TABLE quran_divisions;
