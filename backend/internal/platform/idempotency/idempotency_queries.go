package idempotency

const getReplayQuery = `
SELECT actor_id::text, idempotency_key, command_fingerprint, response_status, response_resource_id::text
FROM schedule_request_replays
WHERE actor_id = $1::uuid AND idempotency_key = $2`

const lockReplayQuery = `
SELECT pg_advisory_xact_lock(hashtextextended($1::text || ':' || $2::text, 0))`

const insertReplayQuery = `
INSERT INTO schedule_request_replays
  (actor_id, idempotency_key, command_fingerprint, response_status, response_resource_id)
VALUES ($1::uuid, $2, $3, $4, $5::uuid)
ON CONFLICT (actor_id, idempotency_key) DO NOTHING`
