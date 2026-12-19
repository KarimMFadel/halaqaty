package sessions

const sessionStartedNotificationEligibleQuery = `
SELECT EXISTS (
 SELECT 1 FROM sessions s
 JOIN circles c ON c.id = s.circle_id AND NOT c.is_archived
 JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = $2
 JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
 WHERE s.id = $1 AND s.actual_start IS NOT NULL AND cm.joined_at <= s.actual_start
)`

const sessionEndedNotificationEligibleQuery = `
SELECT EXISTS (
 SELECT 1 FROM sessions s
 JOIN circles c ON c.id = s.circle_id AND NOT c.is_archived
 JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = $2
 JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
 JOIN session_participant_presence sp ON sp.session_id = s.id AND sp.user_id = cm.user_id
 WHERE s.id = $1 AND s.actual_end IS NOT NULL AND cm.joined_at <= s.actual_end
   AND sp.first_joined_at IS NOT NULL AND sp.removed_at IS NULL
)`
