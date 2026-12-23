-- ADR-042 amendment (OQ-077, Karim 2026-12-23): when the person who made a
-- report is erased, the report stays for staff without their ID or note.
-- Reports about an erased person are still deleted.

SET LOCAL lock_timeout = '5s';

ALTER TABLE chat_reports ALTER COLUMN reporter_user_id DROP NOT NULL;

-- A report without a reporter is an erased person's report, and their note
-- went with them.
ALTER TABLE chat_reports
    ADD CONSTRAINT ck_chat_reports_anonymous_without_note
    CHECK (reporter_user_id IS NOT NULL OR note IS NULL);
