-- ADR-043 (OQ-078, Karim 2026-12-23): people accept short terms of use at
-- sign-up, and existing accounts are asked once. The account keeps which
-- version was accepted and when; erasure clears both.

SET LOCAL lock_timeout = '5s';

ALTER TABLE users
    ADD COLUMN terms_version VARCHAR(20),
    ADD COLUMN terms_accepted_at TIMESTAMPTZ,
    ADD CONSTRAINT ck_users_terms_accepted
        CHECK ((terms_version IS NULL) = (terms_accepted_at IS NULL));
