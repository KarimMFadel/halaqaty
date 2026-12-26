-- Prints one person's data as JSON, for a request for a copy (DEPLOYMENT.md 7.8).
-- Reads only. Run with: psql -qAt -v id=<user id> -f personal_data_export.sql
-- Left out on purpose: messages other people sent, reports about the person and
-- who made them, who decided a warning, and phone or sign-in tokens.
\set ON_ERROR_STOP on
SET default_transaction_read_only = on;
SELECT jsonb_pretty(jsonb_build_object(
  'exported_at', NOW(),
  'account', (SELECT to_jsonb(t) FROM (
      SELECT id, email, created_at, deleted_at, erase_after, terms_version, terms_accepted_at
      FROM users WHERE id = :'id') t),
  'profile', (SELECT to_jsonb(p) - 'user_id' FROM profiles p WHERE user_id = :'id'),
  'circles', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT c.name, m.role, m.joined_at
      FROM circle_members m JOIN circles c ON c.id = m.circle_id WHERE m.user_id = :'id' ORDER BY 3) t),
  'join_requests', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT c.name AS circle, r.state, r.created_at
      FROM circle_join_requests r JOIN circles c ON c.id = r.circle_id WHERE r.requester_user_id = :'id' ORDER BY 3) t),
  'invitations', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT c.name AS circle, i.role, i.state, i.recipient_user_id = :'id' AS received, i.created_at, i.resolved_at
      FROM circle_invitations i JOIN circles c ON c.id = i.circle_id
      WHERE :'id' IN (i.recipient_user_id, i.inviter_user_id) ORDER BY i.created_at) t),
  'messages_sent', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT c.name AS circle, m.circle_id IS NULL AS private, m.message_type, m.content,
             u.original_file_name, u.object_key, u.purged_at AS file_removed_at, m.sent_at, m.deleted_at
      FROM messages m LEFT JOIN circles c ON c.id = m.circle_id LEFT JOIN chat_uploads u ON u.id = m.upload_id
      WHERE m.sender_id = :'id' ORDER BY m.sent_at) t),
  'messages_read', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT message_id, read_at FROM message_reads WHERE user_id = :'id' ORDER BY read_at) t),
  'recitations', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT c.name AS circle, r.surah_id, r.from_ayah, r.to_surah_id, r.to_ayah, r.type, r.grade, r.notes, r.date
      FROM memorization_progress r LEFT JOIN circles c ON c.id = r.circle_id WHERE r.student_id = :'id' ORDER BY r.date) t),
  'turns', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT status, grade, teacher_notes, started_at, completed_at, created_at
      FROM recitation_queue_entries WHERE student_id = :'id' ORDER BY created_at) t),
  'grade_changes', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT g.previous_grade, g.new_grade, g.previous_notes, g.new_notes, g.changed_at
      FROM recitation_grade_changes g JOIN recitation_queue_entries e ON e.id = g.queue_entry_id
      WHERE e.student_id = :'id' ORDER BY g.changed_at) t),
  'surah_assessments', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT surah_id, outcome, assessed_at FROM surah_assessments WHERE student_id = :'id' ORDER BY assessed_at) t),
  'next_assignments', (SELECT jsonb_agg(to_jsonb(n) - 'student_id') FROM next_assignments n WHERE student_id = :'id'),
  'attendance', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT session_id, effective_status, first_presence_at, finalized_at
      FROM session_attendance WHERE user_id = :'id' ORDER BY first_presence_at) t),
  'time_in_sessions', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT session_id, first_joined_at, last_joined_at, last_left_at, reconnect_count
      FROM session_participant_presence WHERE user_id = :'id' ORDER BY first_joined_at) t),
  'attendance_corrections', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT session_id, previous_status, new_status, reason, at
      FROM attendance_corrections WHERE user_id = :'id' ORDER BY at) t),
  'excuses', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT original_local_date, reason, status, submitted_at
      FROM attendance_excuse_requests WHERE student_id = :'id' ORDER BY submitted_at) t),
  'reports_sent', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT reason, note, status, created_at FROM chat_reports WHERE reporter_user_id = :'id' ORDER BY created_at) t),
  'warnings_and_closures', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT kind, reason, explanation, created_at, expires_at, reversed_at
      FROM account_actions WHERE user_id = :'id' ORDER BY created_at) t),
  'people_blocked', (SELECT COUNT(*) FROM user_blocks WHERE blocker_user_id = :'id'),
  'phones', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT platform, device_label, created_at, last_seen_at FROM device_tokens WHERE user_id = :'id') t),
  'notifications', (SELECT jsonb_agg(to_jsonb(t)) FROM (
      SELECT type, title, body, created_at, read_at FROM notifications WHERE user_id = :'id' ORDER BY created_at) t),
  'notification_settings', (SELECT jsonb_agg(to_jsonb(n) - 'id' - 'user_id') FROM notification_preferences n WHERE user_id = :'id')
));
