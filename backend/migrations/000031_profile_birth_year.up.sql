-- 000031_profile_birth_year.up.sql
-- F-001 / ADR-037 (OQ-069): sign-up asks for the birth year and refuses under
-- 13. Accounts made before this keep NULL until the person adds it. The year
-- is profile data and is erased with the profile. The service applies the age
-- rule; this check only keeps impossible years out.

-- After a timeout: migrate force 30, then retry.
SET LOCAL lock_timeout = '5s';

ALTER TABLE profiles
    ADD COLUMN birth_year SMALLINT NULL,
    ADD CONSTRAINT ck_profiles_birth_year CHECK (birth_year BETWEEN 1900 AND 2100);
