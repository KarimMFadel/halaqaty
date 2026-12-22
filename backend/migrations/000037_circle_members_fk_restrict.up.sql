-- 000037_circle_members_fk_restrict.up.sql
-- A database that had a circles table before 000011 kept that migration's
-- ON DELETE CASCADE key, because 000014 adds RESTRICT only when no circle_id
-- key exists. Membership history must survive (ADR-019), so leave only the
-- RESTRICT key. A fresh database already has it, and nothing changes there.
ALTER TABLE circle_members
    DROP CONSTRAINT IF EXISTS fk_circle_members_circle_id_000011;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.table_constraints
        WHERE table_schema = current_schema()
          AND table_name = 'circle_members'
          AND constraint_name = 'fk_circle_members_circle_id_000014'
    ) THEN
        ALTER TABLE circle_members
            ADD CONSTRAINT fk_circle_members_circle_id_000014
            FOREIGN KEY (circle_id) REFERENCES circles(id) ON DELETE RESTRICT;
    END IF;
END
$$;
