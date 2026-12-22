-- 000033_profile_birth_year.up.sql
-- F-001 / ADR-040 (OQ-069): sign-up asks for the birth year and refuses under
-- 13. The column stays nullable; the API requires it at sign-up. Existing
-- (test) accounts are filled by a one-off data update, not here. The year
-- is profile data and is erased with the profile. The service applies the age
-- rule; this check only keeps impossible years out.

-- After a timeout: migrate force to the previous version (32 once F-008's
-- 000032 is in), then retry.
SET LOCAL lock_timeout = '5s';

ALTER TABLE profiles
    ADD COLUMN birth_year SMALLINT NULL,
    ADD CONSTRAINT ck_profiles_birth_year CHECK (birth_year BETWEEN 1900 AND 2100);
