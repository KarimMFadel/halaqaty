-- 000037_circle_members_fk_restrict.down.sql
-- Intentionally empty. The RESTRICT key is the correct state, and the legacy
-- CASCADE key is not restored, because it would let a hard delete remove
-- membership history.
SELECT 1;
