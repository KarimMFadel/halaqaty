SET LOCAL lock_timeout = '5s';

-- Restoring NOT NULL would need the reports of erased people deleted, and
-- staff may still need them. Refuse rather than lose them.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM chat_reports WHERE reporter_user_id IS NULL) THEN
        RAISE EXCEPTION 'chat_reports holds reports by erased people; review or delete them before rolling back';
    END IF;
END $$;

ALTER TABLE chat_reports DROP CONSTRAINT ck_chat_reports_anonymous_without_note;
ALTER TABLE chat_reports ALTER COLUMN reporter_user_id SET NOT NULL;
