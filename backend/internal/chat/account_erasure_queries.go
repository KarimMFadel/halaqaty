package chat

// eraseMessagesQuery removes the text from every message of a person. The
// generated search vector empties with it, and reply previews read the original
// message, so no quoted copy is left. An earlier deletion keeps its time.
const eraseMessagesQuery = `
UPDATE messages
SET content = NULL, deleted_at = COALESCE(deleted_at, NOW()),
    is_pinned = FALSE, pinned_by = NULL, pinned_at = NULL
WHERE sender_id = $1::uuid
`

// eraseUploadsQuery keeps object_key, which the file purge needs.
const eraseUploadsQuery = `
UPDATE chat_uploads
SET state = 'revoked', original_file_name = 'erased', updated_at = NOW()
WHERE uploader_id = $1::uuid
`

const listErasedUploadsQuery = `
SELECT u.id::text
FROM chat_uploads u
JOIN users owner ON owner.id = u.uploader_id AND owner.erased_at IS NOT NULL
WHERE u.purged_at IS NULL AND ($1::uuid IS NULL OR u.id > $1::uuid)
ORDER BY u.id
LIMIT $2
`

const accountsWithErasedUploadsQuery = `
SELECT DISTINCT u.uploader_id::text
FROM chat_uploads u
JOIN users owner ON owner.id = u.uploader_id AND owner.erased_at IS NOT NULL
WHERE u.purged_at IS NULL
`

const findErasedUploadKeyQuery = `
SELECT u.object_key
FROM chat_uploads u
JOIN users owner ON owner.id = u.uploader_id AND owner.erased_at IS NOT NULL
WHERE u.id = $1::uuid
`

// markUploadPurgedQuery repeats the values of eraseUploadsQuery, because the
// cleanup of unsent uploads can return a row to 'staged' after a failure.
const markUploadPurgedQuery = `
UPDATE chat_uploads
SET purged_at = NOW(), state = 'revoked', original_file_name = 'erased', updated_at = NOW()
WHERE id = $1::uuid
`
