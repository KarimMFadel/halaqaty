package chat

import (
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/historysql"
)

// groupNoticeVisible is true while the user may see the group message. The push
// and Home share it, so neither names a circle that the other would not.
func groupNoticeVisible(message, user string) string {
	return `EXISTS (
 SELECT 1 FROM messages m
 JOIN circles c ON c.id = m.circle_id AND NOT c.is_archived
 JOIN circle_members cm ON cm.circle_id = m.circle_id AND cm.user_id = ` + user + `
 JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
 WHERE m.id = ` + message + ` AND m.deleted_at IS NULL AND m.sender_id <> ` + user + `
   AND m.sent_at >= cm.joined_at
   AND ` + notBlockedBy(user, "m.sender_id") + `
)`
}

// directNoticeVisible is the same for a direct message to the user.
func directNoticeVisible(message, user string) string {
	return `EXISTS (
 SELECT 1 FROM messages m
 JOIN users u ON u.id = m.dm_recipient_id AND u.deleted_at IS NULL
 JOIN circle_members sender ON sender.user_id = m.sender_id
 JOIN circle_members recipient ON recipient.circle_id = sender.circle_id AND recipient.user_id = m.dm_recipient_id
 JOIN circles c ON c.id = sender.circle_id AND c.is_archived = FALSE
 WHERE m.id = ` + message + ` AND m.circle_id IS NULL AND m.deleted_at IS NULL AND m.dm_recipient_id = ` + user + `
   AND ((sender.role IN ('teacher', 'supervisor') AND recipient.role = 'student')
     OR (sender.role = 'student' AND recipient.role IN ('teacher', 'supervisor')))
   AND ` + pairNotBlocked("m.sender_id", "m.dm_recipient_id") + `
)`
}

var (
	groupNotificationEligibleQuery  = `SELECT ` + groupNoticeVisible("$1", "$2")
	directNotificationEligibleQuery = `SELECT ` + directNoticeVisible("$1", "$2")
)

// unreadMessageNoticesCTE holds the user's unread message notices of 30 days,
// like the notification list, without messages they already read in the chat.
const unreadMessageNoticesCTE = `
WITH unread AS (
    SELECT n.type, n.created_at, msg.id, msg.circle_id, msg.sender_id
    FROM notifications n
    JOIN messages msg ON msg.id = n.source_ref_id
    WHERE n.user_id = $1::uuid AND NOT n.is_read AND n.created_at >= NOW() - INTERVAL '30 days'
      AND n.source_ref_type = '` + string(notifications.SourceMessage) + `'
      AND NOT EXISTS (SELECT 1 FROM message_reads mr WHERE mr.message_id = msg.id AND mr.user_id = $1::uuid)
)`

// listUnreadConversationsQuery gives one row for each circle and for each person
// who wrote directly, newest first. It names no sender whose account is closed.
var listUnreadConversationsQuery = unreadMessageNoticesCTE + `
SELECT type, (array_agg(id ORDER BY created_at DESC, id DESC))[1] AS latest_id, COUNT(*), MAX(created_at) AS latest,
       circle_id::text, NULL::text, NULL::text
FROM unread
WHERE type = '` + string(notifications.EventGroupMessage) + `' AND ` + groupNoticeVisible("unread.id", "$1::uuid") + `
GROUP BY type, circle_id
UNION ALL
SELECT type, (array_agg(id ORDER BY created_at DESC, id DESC))[1], COUNT(*), MAX(created_at),
       NULL, sender_id::text, ` + historysql.PersonName("unread.sender_id") + `
FROM unread
WHERE type = '` + string(notifications.EventPrivateMessage) + `' AND ` + directNoticeVisible("unread.id", "$1::uuid") + `
  AND EXISTS (SELECT 1 FROM users u WHERE u.id = unread.sender_id AND u.deleted_at IS NULL)
GROUP BY type, sender_id
ORDER BY latest DESC, latest_id DESC
LIMIT $2`
