package notifications

const pendingQueueWakeQuery = `
SELECT n.id, n.user_id, n.type, n.source_event_id, n.source_ref_type,
       n.source_ref_id, n.title, n.body, n.push_expires_at, n.preference_override
FROM notifications n
WHERE n.delivery_state = 'pending_no_device'
  AND n.type IN ('queue_next_soon', 'queue_your_turn')
  AND n.push_expires_at > NOW()
  AND n.next_attempt_at <= NOW()
  AND ($1::uuid IS NULL OR n.user_id = $1::uuid)
  AND EXISTS (SELECT 1 FROM device_tokens dt WHERE dt.user_id = n.user_id)
ORDER BY n.next_attempt_at, n.created_at, n.id LIMIT 50
`

const deferQueueWakeQuery = `
UPDATE notifications SET next_attempt_at = NOW() + INTERVAL '5 seconds'
WHERE id = $1 AND delivery_state = 'pending_no_device'
`

const wakeQueueIntentQuery = `
UPDATE notifications SET delivery_state = 'pending_attempt', next_attempt_at = NOW()
WHERE id = $1 AND delivery_state = 'pending_no_device' AND push_expires_at > NOW()
  AND EXISTS (SELECT 1 FROM device_tokens dt WHERE dt.user_id = notifications.user_id)
`
