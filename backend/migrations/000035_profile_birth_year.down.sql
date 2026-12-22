-- 000035_profile_birth_year.down.sql
-- Drops the stored birth years. Run the previous backend afterwards: it does
-- not read the column, and sign-up no longer checks the age.

-- After a timeout the version is dirty at 34: run `migrate force 35`, then
-- retry `down 1`.
SET LOCAL lock_timeout = '5s';

ALTER TABLE profiles DROP COLUMN birth_year;
