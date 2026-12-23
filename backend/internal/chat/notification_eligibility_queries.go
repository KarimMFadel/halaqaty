package chat

var groupNotificationEligibleQuery = `
SELECT EXISTS (
 SELECT 1 FROM messages m
 JOIN circles c ON c.id = m.circle_id AND NOT c.is_archived
 JOIN circle_members cm ON cm.circle_id = m.circle_id AND cm.user_id = $2
 JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
 WHERE m.id = $1 AND m.deleted_at IS NULL AND m.sender_id <> $2
   AND m.sent_at >= cm.joined_at
   AND ` + notBlockedBy("$2", "m.sender_id") + `
)`

var directNotificationEligibleQuery = `
SELECT EXISTS (
 SELECT 1 FROM messages m
 JOIN users u ON u.id = m.dm_recipient_id AND u.deleted_at IS NULL
 JOIN circle_members sender ON sender.user_id = m.sender_id
 JOIN circle_members recipient ON recipient.circle_id = sender.circle_id AND recipient.user_id = m.dm_recipient_id
 JOIN circles c ON c.id = sender.circle_id AND c.is_archived = FALSE
 WHERE m.id = $1 AND m.circle_id IS NULL AND m.deleted_at IS NULL AND m.dm_recipient_id = $2
   AND ((sender.role IN ('teacher', 'supervisor') AND recipient.role = 'student')
     OR (sender.role = 'student' AND recipient.role IN ('teacher', 'supervisor')))
   AND ` + pairNotBlocked("m.sender_id", "m.dm_recipient_id") + `
)`
