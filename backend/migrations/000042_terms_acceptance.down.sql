SET LOCAL lock_timeout = '5s';

ALTER TABLE users
    DROP CONSTRAINT ck_users_terms_accepted,
    DROP COLUMN terms_accepted_at,
    DROP COLUMN terms_version;
