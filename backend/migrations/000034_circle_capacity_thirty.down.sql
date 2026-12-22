-- Restores the earlier range and default. Capacities lowered by the up
-- migration stay at 30: their earlier values were not kept.
ALTER TABLE circles
    ALTER COLUMN max_capacity SET DEFAULT 50,
    DROP CONSTRAINT IF EXISTS circles_max_capacity_check,
    ADD CONSTRAINT circles_max_capacity_check CHECK (max_capacity BETWEEN 2 AND 200);
