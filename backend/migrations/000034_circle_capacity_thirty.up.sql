-- FR-002 (Karim, 2026-12-20): a circle holds at most 30 students, and 30 is
-- the default. Circles above 30 are lowered to 30; no member is removed, so a
-- circle that already has more students stays over capacity and refuses new
-- students until enough of them leave.
UPDATE circles SET max_capacity = 30 WHERE max_capacity > 30;

ALTER TABLE circles
    ALTER COLUMN max_capacity SET DEFAULT 30,
    DROP CONSTRAINT IF EXISTS circles_max_capacity_check,
    ADD CONSTRAINT circles_max_capacity_check CHECK (max_capacity BETWEEN 2 AND 30);
