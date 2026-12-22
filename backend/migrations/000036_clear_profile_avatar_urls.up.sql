-- F-001 T156 (plan-vs-code audit E-04): the first release shows the first
-- letter of the name instead of a picture, and the API no longer accepts
-- avatar_url. Clear the links stored before. The column stays: erasure still
-- clears it, and picture upload may use it later.

-- After a timeout the version is dirty at 36: run `migrate force 35`, then
-- `up` again.
SET LOCAL lock_timeout = '5s';

UPDATE profiles SET avatar_url = NULL WHERE avatar_url IS NOT NULL;
