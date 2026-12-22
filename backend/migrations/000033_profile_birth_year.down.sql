-- 000033_profile_birth_year.down.sql
-- Drops the stored birth years. Run the previous backend afterwards: it does
-- not read the column, and sign-up no longer checks the age.

-- After a timeout: migrate force 33, then retry.
SET LOCAL lock_timeout = '5s';

ALTER TABLE profiles DROP COLUMN birth_year;
