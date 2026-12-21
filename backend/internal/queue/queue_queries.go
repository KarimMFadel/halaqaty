package queue

import "github.com/KarimMFadel/halaqaty/backend/internal/platform/historysql"

// This file is the ONLY home of runtime SQL for the queue package
// (constitution IV.7). Every statement is parameterized; repository methods
// reference these consts and never inline SQL.
//
// One deliberate deviation from the task letter: the per-session round
// allocation lock anchors on the sessions row, not on "rounds by session"
// FOR UPDATE — a session with zero rounds locks nothing under FOR UPDATE,
// so two concurrent first-round creations would both read MAX=0. The
// sessions row always exists, making it a stable per-session lock anchor
// (the sessions package uses an advisory lock for the same purpose).

// roundColumns is the canonical round projection shared by reads, RETURNING
// clauses, and locked claims. Nullable enum-ish values keep their NULL so
// the domain pointers (SelectedEntryID, ActivatedAt, FinalizedAt) round-trip.
const roundColumns = `id::text, session_id::text, round_number, round_type, surah_id, from_ayah, to_surah_id, to_ayah,
	grading_required, lifecycle, selected_entry_id::text, version, created_by::text, created_at, activated_at, finalized_at`

// entryColumns is the canonical entry projection. grade and teacher_notes
// are selected as their own columns so the repository can drop them per
// viewer role when assembling visibility-filtered projections
// (data-model §Visibility projection).
const entryColumns = `id::text, queue_id::text, student_id::text, position, status, grade, teacher_notes,
	version, started_at, completed_at, resolved_by::text, created_at, updated_at`

// receiptColumns is the command-receipt projection; it structurally carries
// no grade, note, name, or media material (data-model §queue_command_receipts).
const receiptColumns = `session_id::text, actor_id::text, idempotency_key, command, resource_id::text, result_version, created_at`

// outboxColumns is the outbox-event projection; event_metadata is
// server-built transition facts only (data-model §queue_event_outbox).
const outboxColumns = `event_id::text, session_id::text, round_id::text, event_type, resource_id::text,
	round_version, event_metadata, available_at, delivered_at, attempt_count, parked_at, source_event_at`

// --- Authorization lookups -------------------------------------------------

// findSessionCircleRoleQuery returns the viewer's current circle role for a
// session ('teacher', 'supervisor', 'student') or ” when the session is
// unknown or the user is not an active member. Point query — never loads the
// member list.
const findSessionCircleRoleQuery = `
SELECT COALESCE(cm.role, '')
FROM sessions s
LEFT JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = $2::uuid AND EXISTS (SELECT 1 FROM users actor WHERE actor.id = cm.user_id AND actor.deleted_at IS NULL)
WHERE s.id = $1::uuid`

// removedFromSession is true when circle member cm was removed from session s.
// removed_at is the rule sessions.Service.AuthorizeSessionTopic applies to new
// subscriptions; absence alone (a lost connection) does not count.
const removedFromSession = `EXISTS (
    SELECT 1 FROM session_participant_presence p
    WHERE p.session_id = s.id AND p.user_id = cm.user_id AND p.removed_at IS NOT NULL
  )`

// findQueueReaderRoleQuery is findSessionCircleRoleQuery for queue reads: a
// student removed from the session also has no role. Managers keep theirs.
const findQueueReaderRoleQuery = `
SELECT CASE WHEN cm.role = 'student' AND ` + removedFromSession + ` THEN '' ELSE COALESCE(cm.role, '') END
FROM sessions s
LEFT JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = $2::uuid AND EXISTS (SELECT 1 FROM users actor WHERE actor.id = cm.user_id AND actor.deleted_at IS NULL)
WHERE s.id = $1::uuid`

// listSessionRecipientsQuery reads, in one snapshot, everything that decides who
// may receive a live session event: the session's grade visibility and every
// non-deleted circle member who was not removed from the session, with their
// role and active backend (device) sessions. An archived circle has no recipients.
const listSessionRecipientsQuery = `
SELECT s.queue_grade_visibility, cm.user_id::text, cm.role, ARRAY(
    SELECT us.session_id::text FROM user_sessions us
    WHERE us.user_id = cm.user_id AND us.revoked_at IS NULL AND us.expires_at > NOW()
  )
FROM sessions s
JOIN circles c ON c.id = s.circle_id AND NOT c.is_archived
JOIN circle_members cm ON cm.circle_id = s.circle_id
JOIN users member ON member.id = cm.user_id AND member.deleted_at IS NULL
WHERE s.id = $1::uuid
  AND NOT ` + removedFromSession

// findSessionQueuePolicyQuery reads the five policy dimensions with their
// version plus the session status and owning circle needed by authorization
// and policy-change guards.
const findSessionQueuePolicyQuery = `
SELECT queue_population_policy, queue_finalization_policy, queue_opt_out_policy,
       queue_grade_visibility, queue_grade_correction, queue_policy_version,
       status, circle_id::text
FROM sessions
WHERE id = $1::uuid`

const lockSessionQueuePolicyQuery = findSessionQueuePolicyQuery + `
FOR UPDATE`

// lockSessionCircleOpenQuery keeps the session's circle from being archived
// until commit. It must stay a separate statement from the archive check: after
// a wait, only a new statement sees the archive that was just committed. The
// exclusive side is lockCircleArchiveQuery in the rbac package.
const lockSessionCircleOpenQuery = `
SELECT pg_advisory_xact_lock_shared(hashtextextended('circle-archive:' || circle_id::text, 0))
FROM sessions
WHERE id = $1::uuid`

// findSessionCircleArchivedQuery reads whether the session's circle is archived.
const findSessionCircleArchivedQuery = `
SELECT c.is_archived
FROM sessions s
JOIN circles c ON c.id = s.circle_id
WHERE s.id = $1::uuid`

// findSessionCircleIDQuery derives durable progress ownership from the
// authoritative session instead of a caller-provided field.
const findSessionCircleIDQuery = `
SELECT circle_id::text FROM sessions WHERE id = $1::uuid`

// updateSessionPolicyQuery is the optimistic policy patch: it rewrites the
// five dimensions and increments queue_policy_version only when the expected
// version still matches (data-model: increments only on effective change —
// the repository compares values first and skips this statement entirely on
// no-op patches).
const updateSessionPolicyQuery = `
UPDATE sessions
SET queue_population_policy = $2,
    queue_finalization_policy = $3,
    queue_opt_out_policy = $4,
    queue_grade_visibility = $5,
    queue_grade_correction = $6,
    queue_policy_version = queue_policy_version + 1
WHERE id = $1::uuid
  AND status IN ('scheduled', 'active')
  AND queue_policy_version = $7
RETURNING queue_population_policy, queue_finalization_policy, queue_opt_out_policy,
          queue_grade_visibility, queue_grade_correction, queue_policy_version`

// --- Locked claims ----------------------------------------------------------

// lockRoundAllocationQuery is the per-session round allocation lock: it
// takes the sessions row FOR UPDATE so round create/activate/reset
// transactions serialize per session and MAX(round_number)+1 stays stable
// (CHK036). The sessions row is the anchor because the round set may be
// empty, in which case a rounds-only FOR UPDATE would lock nothing.
const lockRoundAllocationQuery = `
SELECT pg_advisory_xact_lock(hashtextextended($1::text, 0))
FROM sessions
WHERE id = $1::uuid
FOR UPDATE`

const acquireRoundAllocationLockQuery = `
SELECT pg_advisory_lock(hashtextextended($1::text, 0))`

const releaseRoundAllocationLockQuery = `
SELECT pg_advisory_unlock(hashtextextended($1::text, 0))`

// lockRoundByIDQuery loads one round holding its row lock so advance, start,
// complete, move, and finalize decisions serialize per round.
const lockRoundByIDQuery = `
SELECT ` + roundColumns + `
FROM recitation_queue
WHERE id = $1::uuid
FOR UPDATE`

const lockActiveRoundQuery = `
SELECT ` + roundColumns + `
FROM recitation_queue
WHERE session_id = $1::uuid AND lifecycle = 'active'
FOR UPDATE`

const lockLowestPreparedRoundQuery = `
SELECT ` + roundColumns + `
FROM recitation_queue
WHERE session_id = $1::uuid AND lifecycle = 'prepared'
ORDER BY round_number
LIMIT 1
FOR UPDATE`

const activateRoundQuery = `
UPDATE recitation_queue
SET lifecycle = 'active', activated_at = NOW(), version = version + 1
WHERE id = $1::uuid AND lifecycle = 'prepared'
RETURNING ` + roundColumns

// lockEntryByIDQuery loads one entry holding its row lock so state
// transitions serialize per entry inside the round lock.
const lockEntryByIDQuery = `
SELECT ` + entryColumns + `
FROM recitation_queue_entries
WHERE id = $1::uuid
FOR UPDATE`

const findEntryQueueIDQuery = `SELECT queue_id::text FROM recitation_queue_entries WHERE id = $1::uuid`

const findEntryQueueIDForSessionQuery = `
SELECT e.queue_id::text
FROM recitation_queue_entries e
JOIN recitation_queue q ON q.id = e.queue_id
WHERE e.id = $1::uuid AND q.session_id = $2::uuid`

const findEntrySessionIDQuery = `
SELECT q.session_id::text
FROM recitation_queue_entries e
JOIN recitation_queue q ON q.id = e.queue_id
WHERE e.id = $1::uuid`

const findRoundSessionIDQuery = `
SELECT session_id::text
FROM recitation_queue
WHERE id = $1::uuid`

// lockSessionQuery locks the sessions row without reading policy columns.
// Use it when the only goal is to establish the session→round→entry lock order.
const lockSessionQuery = `
SELECT 1
FROM sessions
WHERE id = $1::uuid
FOR UPDATE`

// nextRoundNumberQuery allocates the next sequential round number as
// MAX+1; it must run under lockRoundAllocationQuery (CHK036 — no reuse,
// stable under retries and concurrent creation).
const nextRoundNumberQuery = `
SELECT COALESCE(MAX(round_number), 0) + 1 FROM recitation_queue WHERE session_id = $1::uuid`

// --- Round / entry mutations ------------------------------------------------

// insertRoundQuery creates a round in the requested lifecycle (prepared or
// active); activated_at is set exactly when the round is born active.
const insertRoundQuery = `
INSERT INTO recitation_queue (session_id, round_number, round_type, surah_id, from_ayah, to_ayah,
                              grading_required, lifecycle, created_by, to_surah_id, activated_at)
VALUES ($1::uuid, $2, $3, $4, $5, $6, $7, $8, $9::uuid, $10, CASE WHEN $8::varchar = 'active' THEN NOW() ELSE NULL END)
RETURNING ` + roundColumns

// updateRoundSelectionQuery replaces the round's selected entry (advance
// replaces any existing selection) and increments the version, guarded by
// the expected optimistic-concurrency version.
const updateRoundSelectionQuery = `
UPDATE recitation_queue
SET selected_entry_id = $2::uuid, version = version + 1
WHERE id = $1::uuid
  AND version = $3
  AND ($2::uuid IS NULL OR EXISTS (
      SELECT 1 FROM recitation_queue_entries e
      WHERE e.id = $2::uuid AND e.queue_id = recitation_queue.id
  ))
RETURNING ` + roundColumns

// clearRoundSelectionQuery clears a terminal entry's selection with the same
// round-version guard as selection replacement.
const clearRoundSelectionQuery = `
UPDATE recitation_queue
SET selected_entry_id = NULL, version = version + 1
WHERE id = $1::uuid AND selected_entry_id = $2::uuid AND version = $3
RETURNING ` + roundColumns

// bumpRoundVersionQuery increments the round version for queue-visible
// mutations that do not otherwise touch the round row (e.g. entry completion).
const bumpRoundVersionQuery = `
UPDATE recitation_queue SET version = version + 1 WHERE id = $1::uuid`

// finalizeRoundQuery applies the active→finalized (or prepared→finalized)
// transition, clears the selection, stamps finalized_at, and increments the
// version, guarded by the expected version. finalized is terminal.
const finalizeRoundQuery = `
UPDATE recitation_queue
SET lifecycle = 'finalized', selected_entry_id = NULL, finalized_at = NOW(), version = version + 1
WHERE id = $1::uuid AND version = $2
RETURNING ` + roundColumns

// markUnfinishedEntriesSkippedQuery applies the mark_unfinished_skipped
// finalization policy: every waiting or reciting entry becomes skipped with
// durable manager attribution. Runs in the finalization transaction.
const markUnfinishedEntriesSkippedQuery = `
UPDATE recitation_queue_entries
SET status = 'skipped', resolved_by = NULLIF($2, '')::uuid, version = version + 1, updated_at = NOW()
WHERE queue_id = $1::uuid AND status IN ('waiting', 'reciting')`

// studentAccountOpen is false for a student whose account closed while they
// waited. Their turn is passed over, but finished entries stay as history.
const studentAccountOpen = `EXISTS (
      SELECT 1 FROM users account WHERE account.id = student_id AND account.deleted_at IS NULL)`

// accountOpenQuery reports whether a person may still receive notices.
const accountOpenQuery = `SELECT EXISTS (SELECT 1 FROM users WHERE id = $1::uuid AND deleted_at IS NULL)`

// selectNextWaitingEntryQuery claims the next waiting entry of a round in
// position order, holding its row lock for the advance transaction.
const selectNextWaitingEntryQuery = `
SELECT ` + entryColumns + `
FROM recitation_queue_entries
WHERE queue_id = $1::uuid
  AND status = 'waiting'
  AND id IS DISTINCT FROM (SELECT selected_entry_id FROM recitation_queue WHERE id = $1::uuid)
  AND ` + studentAccountOpen + `
ORDER BY position
LIMIT 1
FOR UPDATE`

// insertQueueEntryQuery materializes one waiting entry at its activation
// position (data-model §Activation materialization).
const insertQueueEntryQuery = `
INSERT INTO recitation_queue_entries (queue_id, student_id, position, status)
VALUES ($1::uuid, $2::uuid, $3, 'waiting')
RETURNING ` + entryColumns

// updateEntryTransitionQuery applies an entry state transition guarded by the
// expected entry version; grade and notes ride along (non-NULL only for
// completion), started_at/completed_at are set by the repository per target
// status, and resolved_by carries terminal attribution.
const updateEntryTransitionQuery = `
UPDATE recitation_queue_entries
SET status = $4, grade = $5, teacher_notes = $6, started_at = $7, completed_at = $8,
    resolved_by = $9::uuid, version = version + 1, updated_at = NOW()
WHERE id = $1::uuid AND version = $2 AND status = $3
RETURNING ` + entryColumns

// updateEntryGradeQuery replaces the grade and/or note of a completed entry
// for the audited correction flow (FR-013). Either grade or notes may be NULL;
// an explicit NULL note clears the existing note.
const updateEntryGradeQuery = `
UPDATE recitation_queue_entries
SET grade = $3, teacher_notes = $4, version = version + 1, updated_at = NOW()
WHERE id = $1::uuid AND version = $2 AND status = 'completed'
RETURNING ` + entryColumns

// insertGradeChangeQuery dates the change when it is written. NOW() is the start
// of the transaction, which may wait for a lock while a manager leaves; former
// staff would then read a change made after their departure.
const insertGradeChangeQuery = `
INSERT INTO recitation_grade_changes (queue_entry_id, previous_grade, new_grade, previous_notes, new_notes, changed_by, changed_at)
VALUES ($1::uuid, $2, $3, $4, $5, $6::uuid, clock_timestamp())`

// updateEntryPositionQuery moves one entry to a new slot; the caller holds
// the round lock and rewrites the affected positions inside one transaction
// (move semantics A2a — reciting and terminal entries are immovable, a
// service-layer rule enforced before this primitive runs).
const updateEntryPositionQuery = `
UPDATE recitation_queue_entries
SET position = $2, version = version + 1, updated_at = NOW()
WHERE id = $1::uuid`

// updatePreorderPositionQuery rewrites one pre-activation candidate slot;
// full-list reorder composes these inside one transaction while the round is
// prepared.
const updatePreorderPositionQuery = `
UPDATE recitation_queue_preorder
SET position = $3
WHERE queue_id = $1::uuid AND student_id = $2::uuid`

const deletePreorderQuery = `DELETE FROM recitation_queue_preorder WHERE queue_id = $1::uuid`

const insertPreorderQuery = `
INSERT INTO recitation_queue_preorder (queue_id, student_id, position, added_by)
VALUES ($1::uuid, $2::uuid, $3, $4::uuid)`

const countActivePreorderStudentsQuery = `
SELECT COUNT(*)
FROM recitation_queue q
JOIN sessions s ON s.id = q.session_id
JOIN circle_members cm ON cm.circle_id = s.circle_id
JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
WHERE q.id = $1::uuid
  AND cm.role = 'student'
  AND cm.user_id = ANY($2::uuid[])`

const lockQueueEntriesQuery = `
SELECT ` + entryColumns + `
FROM recitation_queue_entries
WHERE queue_id = $1::uuid
ORDER BY position
FOR UPDATE`

const setAllEntryPositionsQuery = `
UPDATE recitation_queue_entries SET position = position + 1000000 WHERE queue_id = $1::uuid`

// --- Population (activation materialization) --------------------------------

// lockPopulationStudentsQuery waits for account closures of the circle's
// students, so the population read after it cannot add a closed account.
const lockPopulationStudentsQuery = `
SELECT u.id
FROM users u
WHERE u.id IN (
    SELECT cm.user_id
    FROM sessions s
    JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.role = 'student'
    WHERE s.id = $1::uuid
)
ORDER BY u.id
FOR KEY SHARE OF u`

// listPresentAtActivationPopulationQuery yields the activation order under
// present_at_activation: pre-ordered students who are currently present keep
// their relative order first; then currently-present student members without
// a preorder row follow by F-005 first_joined_at with the user UUID
// tie-break (deterministic under concurrent equal timestamps).
const listPresentAtActivationPopulationQuery = `
SELECT student_id::text FROM (
    SELECT po.student_id, 0 AS seg, po.position::bigint AS seg_order, NULL::timestamptz AS joined_at, NULL::uuid AS tie_break
    FROM recitation_queue_preorder po
    JOIN sessions s ON s.id = $1::uuid
    JOIN circle_members pcm ON pcm.circle_id = s.circle_id AND pcm.user_id = po.student_id AND pcm.role = 'student'
    JOIN users u ON u.id = po.student_id AND u.deleted_at IS NULL
    JOIN session_participant_presence p
      ON p.session_id = $1::uuid AND p.user_id = po.student_id AND p.is_currently_present
    WHERE po.queue_id = $2::uuid
    UNION ALL
    SELECT cm.user_id, 1, NULL::bigint, p.first_joined_at, cm.user_id
    FROM circle_members cm
    JOIN sessions s ON s.id = $1::uuid AND s.circle_id = cm.circle_id
    JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
    JOIN session_participant_presence p
      ON p.session_id = $1::uuid AND p.user_id = cm.user_id AND p.is_currently_present
    WHERE cm.role = 'student'
      AND NOT EXISTS (
          SELECT 1 FROM recitation_queue_preorder po
          WHERE po.queue_id = $2::uuid AND po.student_id = cm.user_id
      )
) population
ORDER BY seg, seg_order, joined_at, tie_break`

// listAllActiveStudentsPopulationQuery yields the activation order under
// all_active_students: pre-ordered students first (no presence gate), then
// every remaining student member by circle_members.joined_at with the user
// UUID tie-break.
const listAllActiveStudentsPopulationQuery = `
SELECT student_id::text FROM (
    SELECT po.student_id, 0 AS seg, po.position::bigint AS seg_order, NULL::timestamptz AS joined_at, NULL::uuid AS tie_break
    FROM recitation_queue_preorder po
    JOIN sessions s ON s.id = $1::uuid
    JOIN circle_members pcm ON pcm.circle_id = s.circle_id AND pcm.user_id = po.student_id AND pcm.role = 'student'
    JOIN users u ON u.id = po.student_id AND u.deleted_at IS NULL
    WHERE po.queue_id = $2::uuid
    UNION ALL
    SELECT cm.user_id, 1, NULL::bigint, cm.joined_at, cm.user_id
    FROM circle_members cm
    JOIN sessions s ON s.id = $1::uuid AND s.circle_id = cm.circle_id
    JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
    WHERE cm.role = 'student'
      AND NOT EXISTS (
          SELECT 1 FROM recitation_queue_preorder po
          WHERE po.queue_id = $2::uuid AND po.student_id = cm.user_id
      )
) population
ORDER BY seg, seg_order, joined_at, tie_break`

// --- Command receipts -------------------------------------------------------

// insertCommandReceiptQuery reserves an idempotency key: it inserts only
// when the (session, actor, key) triple is free. Concurrent same-key
// inserts serialize on the primary key; the loser then reads the winner's
// committed row via findCommandReceiptQuery.
const insertCommandReceiptQuery = `
INSERT INTO queue_command_receipts (session_id, actor_id, idempotency_key, command)
VALUES ($1::uuid, $2::uuid, $3, $4)
ON CONFLICT (session_id, actor_id, idempotency_key) DO NOTHING`

// findCommandReceiptQuery loads the committed receipt for one idempotency
// key; it backs the replay path (same command) and the duplicate-command
// conflict (same key, another command).
const findCommandReceiptQuery = `
SELECT ` + receiptColumns + `
FROM queue_command_receipts
WHERE session_id = $1::uuid AND actor_id = $2::uuid AND idempotency_key = $3`

// updateCommandReceiptResultQuery records the committed resource and round
// version on the reserved receipt so replays return the committed outcome.
const updateCommandReceiptResultQuery = `
UPDATE queue_command_receipts
SET resource_id = $4::uuid, result_version = $5
WHERE session_id = $1::uuid AND actor_id = $2::uuid AND idempotency_key = $3`

// --- Transactional outbox ---------------------------------------------------

// insertOutboxEventQuery writes one client event or internal convergence
// intent in the same transaction as the queue mutation it describes.
const insertOutboxEventQuery = `
INSERT INTO queue_event_outbox (event_id, session_id, round_id, event_type, resource_id,
                                round_version, event_metadata, available_at, attempt_count, source_event_at)
VALUES ($1::uuid, $2::uuid, $3::uuid, $4, $5::uuid, $6, $7,
        COALESCE($8::timestamptz, NOW()), $9, $10)`

// claimDueOutboxEventsQuery atomically leases due, undelivered, unparked
// events. The lease prevents another dispatcher from selecting the same row
// after this statement commits; a crashed worker becomes retryable later.
const claimDueOutboxEventsQuery = `
WITH claimed AS (
    SELECT event_id AS claimed_event_id
    FROM queue_event_outbox
    WHERE available_at <= NOW() AND delivered_at IS NULL AND parked_at IS NULL
    ORDER BY session_id, round_id, round_version, available_at, event_id
    LIMIT $1
    FOR UPDATE SKIP LOCKED
)
UPDATE queue_event_outbox AS outbox
SET available_at = NOW() + INTERVAL '30 seconds'
FROM claimed
WHERE outbox.event_id = claimed.claimed_event_id
RETURNING ` + outboxColumns

// claimReplayOutboxEventsQuery leases due pending and parked rows during
// startup/operator replay. A claimed parked row is re-parked if delivery fails.
const claimReplayOutboxEventsQuery = `
WITH claimed AS (
    SELECT event_id AS claimed_event_id
    FROM queue_event_outbox
    WHERE delivered_at IS NULL AND (parked_at IS NOT NULL OR available_at <= NOW())
    ORDER BY session_id, round_id, round_version, parked_at NULLS FIRST, available_at, event_id
    LIMIT $1
    FOR UPDATE SKIP LOCKED
)
UPDATE queue_event_outbox AS outbox
SET available_at = NOW() + INTERVAL '30 seconds', parked_at = NULL
FROM claimed
WHERE outbox.event_id = claimed.claimed_event_id
RETURNING ` + outboxColumns

// markOutboxEventDeliveredQuery completes an event; the delivered guard makes
// duplicate marks converge and also permits successful operator replay of a
// parked event.
const markOutboxEventDeliveredQuery = `
UPDATE queue_event_outbox
SET delivered_at = NOW()
WHERE event_id = $1::uuid AND delivered_at IS NULL`

// retryOutboxEventQuery counts one failed delivery attempt and schedules the
// next try; the backoff interval is computed in Go and passed as parameter.
const retryOutboxEventQuery = `
UPDATE queue_event_outbox
SET attempt_count = attempt_count + 1, available_at = $2
WHERE event_id = $1::uuid AND delivered_at IS NULL AND parked_at IS NULL`

// parkOutboxEventQuery parks an event whose retries are exhausted; parked
// rows await operator replay and are never silently dropped.
const parkOutboxEventQuery = `
UPDATE queue_event_outbox
SET parked_at = NOW()
WHERE event_id = $1::uuid AND delivered_at IS NULL AND parked_at IS NULL`

// countOutboxEventsQuery reports the pending and parked outbox backlog for a
// session (operational counts; the dispatcher alert consumes them).
const countOutboxEventsQuery = `
SELECT COUNT(*) FILTER (WHERE delivered_at IS NULL AND parked_at IS NULL),
       COUNT(*) FILTER (WHERE delivered_at IS NULL AND parked_at IS NOT NULL)
FROM queue_event_outbox
WHERE session_id = $1::uuid`

// --- Progress ---------------------------------------------------------------

// upsertProgressQuery is the idempotent completion / re-grade upsert keyed by
// queue_entry_id: the first completion inserts, later corrections update
// grade/notes/updated_at on the same row (CHK035 — corrections converge to
// one record state). The recited range and the other turn facts never change.
// updated_at uses the write time for the reason given at insertGradeChangeQuery.
const upsertProgressQuery = `
INSERT INTO memorization_progress (student_id, circle_id, session_id, queue_entry_id, surah_id,
                                   surah_name, from_ayah, to_ayah, type, grade, notes, date, to_surah_id)
VALUES ($1::uuid, $2::uuid, $3::uuid, $4::uuid, $5, $6, $7, $8, $9, $10, $11, $12, $13)
ON CONFLICT (queue_entry_id) DO UPDATE
SET grade = EXCLUDED.grade, notes = EXCLUDED.notes, updated_at = clock_timestamp()`

const findProgressIDByQueueEntryQuery = `
SELECT id
FROM memorization_progress
WHERE queue_entry_id = $1::uuid`

// --- Opt-out requests -------------------------------------------------------

// findOwnEntryForSessionQuery resolves a student's own entry in the session's
// active round. No active round or no entry for the student resolves to no rows.
const findOwnEntryForSessionQuery = `
SELECT ` + entryColumns + `
FROM (
    SELECT ` + entryColumns + `
    FROM recitation_queue_entries
    WHERE queue_id = (SELECT id FROM recitation_queue WHERE session_id = $1::uuid AND lifecycle = 'active')
) e
WHERE e.student_id = $2::text
  AND EXISTS (SELECT 1 FROM users actor WHERE actor.id = $2::uuid AND actor.deleted_at IS NULL)`

// findOptOutRequestByEntryAndRequesterQuery returns the latest request for an
// entry created by the requesting student (pending or decided).
const findOptOutRequestByEntryAndRequesterQuery = `
SELECT id::text, queue_entry_id::text, requested_by::text, status, decided_by::text, requested_at, decided_at, idempotency_key
FROM queue_opt_out_requests
WHERE queue_entry_id = $1::uuid AND requested_by = $2::uuid
ORDER BY requested_at DESC
LIMIT 1`

// findPendingOptOutRequestByEntryQuery returns the single pending request for
// an entry, enforced by the partial unique index.
const findPendingOptOutRequestByEntryQuery = `
SELECT id::text, queue_entry_id::text, requested_by::text, status, decided_by::text, requested_at, decided_at, idempotency_key
FROM queue_opt_out_requests
WHERE queue_entry_id = $1::uuid AND status = 'pending'`

// optOutRequestScopeQuery identifies the lock scope without taking row locks.
const optOutRequestScopeQuery = `
SELECT q.session_id::text, q.id::text, e.id::text
FROM queue_opt_out_requests r
JOIN recitation_queue_entries e ON e.id = r.queue_entry_id
JOIN recitation_queue q ON q.id = e.queue_id
WHERE r.id = $1::uuid`

// lockOptOutRequestByIDQuery locks one opt-out request row for a decision.
// findOwnOptOutRequestQuery reads one request made by the given student,
// without a lock, to answer a repeated command.
const findOwnOptOutRequestQuery = `
SELECT id::text, queue_entry_id::text, requested_by::text, status, decided_by::text, requested_at, decided_at, idempotency_key
FROM queue_opt_out_requests
WHERE id = $1::uuid AND requested_by = $2::uuid`

// findEntryByIDQuery reads one entry without a lock.
const findEntryByIDQuery = `
SELECT ` + entryColumns + `
FROM recitation_queue_entries
WHERE id = $1::uuid`

const lockOptOutRequestByIDQuery = `
SELECT id::text, queue_entry_id::text, requested_by::text, status, decided_by::text, requested_at, decided_at, idempotency_key
FROM queue_opt_out_requests
WHERE id = $1::uuid
FOR UPDATE`

// insertOptOutRequestQuery creates one opt-out request row. decided_by is set
// only for auto-approved requests; pending requests leave it NULL.
const insertOptOutRequestQuery = `
INSERT INTO queue_opt_out_requests (queue_entry_id, requested_by, status, decided_by, decided_at, idempotency_key)
VALUES ($1::uuid, $2::uuid, $3, $4::uuid, CASE WHEN $4::uuid IS NOT NULL THEN NOW() ELSE NULL END, $5)
RETURNING id::text, queue_entry_id::text, requested_by::text, status, decided_by::text, requested_at, decided_at, idempotency_key`

// decideOptOutRequestQuery applies a terminal decision to a pending request.
const decideOptOutRequestQuery = `
UPDATE queue_opt_out_requests
SET status = $2, decided_by = $3::uuid, decided_at = NOW()
WHERE id = $1::uuid AND status = 'pending'
RETURNING id::text, queue_entry_id::text, requested_by::text, status, decided_by::text, requested_at, decided_at, idempotency_key`

// --- Late-join append -------------------------------------------------------

// findEntryByStudentAndRoundQuery checks for an existing materialized entry
// before appending a late joiner; duplicates converge to a no-op.
const findEntryByStudentAndRoundQuery = `
SELECT ` + entryColumns + `
FROM recitation_queue_entries
WHERE queue_id = $1::uuid AND student_id = $2::uuid`

// nextEntryPositionQuery allocates the next position at the end of the round.
const nextEntryPositionQuery = `
SELECT COALESCE(MAX(position), 0) + 1 FROM recitation_queue_entries WHERE queue_id = $1::uuid`

// findSessionStudentMembershipQuery returns the caller's current circle role
// and membership timestamp for late-join eligibility under all_active_students.
const findSessionStudentMembershipQuery = `
SELECT cm.role, cm.joined_at
FROM circle_members cm
JOIN sessions s ON s.circle_id = cm.circle_id
JOIN users actor ON actor.id = cm.user_id AND actor.deleted_at IS NULL
WHERE s.id = $1::uuid AND cm.user_id = $2::uuid`

// --- Visibility projection --------------------------------------------------

// findQueueRoundQuery loads one round without locking (snapshot reads).
const findQueueRoundQuery = `
SELECT ` + roundColumns + `
FROM recitation_queue
WHERE id = $1::uuid`

const findSurahNamesQuery = `SELECT name_arabic, name_transliterated FROM quran_surahs WHERE id = $1`

const findCurrentQueueRoundQuery = `
SELECT ` + roundColumns + `
FROM recitation_queue
WHERE session_id = $1::uuid
ORDER BY CASE lifecycle WHEN 'active' THEN 0 WHEN 'prepared' THEN 1 ELSE 2 END,
         CASE WHEN lifecycle = 'finalized' THEN -round_number ELSE round_number END
LIMIT 1`

const findLowestPreparedQueueRoundQuery = `
SELECT ` + roundColumns + `
FROM recitation_queue
WHERE session_id = $1::uuid AND lifecycle = 'prepared'
ORDER BY round_number
LIMIT 1`

// lockEntryStudentQuery makes the caller wait for an erasure in progress, which
// holds the account FOR UPDATE, and makes later erasures wait for the caller.
const lockEntryStudentQuery = `
SELECT u.erased_at IS NOT NULL
FROM recitation_queue_entries e
JOIN users u ON u.id = e.student_id
WHERE e.id = $1::uuid
FOR KEY SHARE OF u`

// findProfileDisplayNamesQuery returns no row for an erased person, and an empty
// name for an account without a profile.
var findProfileDisplayNamesQuery = `
SELECT u.id::text, COALESCE(p.display_name, '')
FROM users u
LEFT JOIN profiles p ON p.user_id = u.id
WHERE u.id = ANY($1::uuid[]) AND ` + historysql.PersonShown("u.id")

// listQueueEntriesQuery loads a round's entries in position order; grade and
// teacher_notes are dropped per policy + viewer by the repository before the
// projection leaves the package.
const listQueueEntriesQuery = `
SELECT ` + entryColumns + `
FROM recitation_queue_entries
WHERE queue_id = $1::uuid
  AND (status <> 'waiting' OR ` + studentAccountOpen + `)
ORDER BY position`

// listEntryOptOutsQuery returns the opt-out request the viewer may see on each
// entry of a round: the latest one to its own student, and to managers only one
// they can still answer.
const listEntryOptOutsQuery = `
SELECT DISTINCT ON (r.queue_entry_id) r.queue_entry_id::text, r.id::text, r.status
FROM queue_opt_out_requests r
JOIN recitation_queue_entries e ON e.id = r.queue_entry_id
JOIN recitation_queue q ON q.id = e.queue_id
WHERE e.queue_id = $1::uuid
  AND CASE WHEN $3::boolean
      THEN r.status = 'pending' AND e.status IN ('waiting', 'reciting') AND q.lifecycle = 'active'
      ELSE e.student_id::text = $2::text
  END
ORDER BY r.queue_entry_id, r.requested_at DESC`

// listPreorderCandidatesQuery loads the manager-only pre-activation
// candidate list (CHK008 — non-managers receive an empty array). It
// leaves out students who left the circle or closed their account: a reorder that
// names them is refused.
const listPreorderCandidatesQuery = `
SELECT po.queue_id::text, po.student_id::text, po.position, po.added_by::text, po.created_at
FROM recitation_queue_preorder po
JOIN recitation_queue q ON q.id = po.queue_id
JOIN sessions s ON s.id = q.session_id
JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = po.student_id AND cm.role = 'student'
JOIN users u ON u.id = po.student_id AND u.deleted_at IS NULL
WHERE po.queue_id = $1::uuid
ORDER BY po.position`

// --- Session-end convergence ------------------------------------------------

// findSessionsNeedingConvergence returns ended sessions that still have at
// least one active or prepared recitation round awaiting finalization.
const findSessionsNeedingConvergenceQuery = `
SELECT DISTINCT s.id::text
FROM sessions s
JOIN recitation_queue q ON q.session_id = s.id
WHERE s.status = 'ended'
  AND q.lifecycle IN ('active', 'prepared')`

// listSessionRoundsToFinalize returns every active or prepared round for a
// session, ordered so the active round (if any) is finalized first and any
// prepared rounds follow in round-number order.
const listSessionRoundsToFinalizeQuery = `
SELECT ` + roundColumns + `
FROM recitation_queue
WHERE session_id = $1::uuid AND lifecycle IN ('active', 'prepared')
ORDER BY CASE lifecycle WHEN 'active' THEN 0 ELSE 1 END, round_number`

const resolvePromptOccurrenceQuery = `
SELECT i.parent_event_id::text, i.occurrence_ordinal, i.prompt_type, i.recipient_id::text,
       i.queue_entry_id::text, i.invalidated_at, o.session_id::text, o.round_id::text,
       o.round_version, o.source_event_at, o.event_metadata
FROM queue_prompt_occurrence_index i
JOIN queue_event_outbox o ON o.event_id = i.parent_event_id
JOIN recitation_queue q ON q.id = o.round_id AND q.session_id = o.session_id
JOIN recitation_queue_entries e ON e.id = i.queue_entry_id AND e.queue_id = q.id AND e.student_id = i.recipient_id
WHERE i.projected_event_id = $1::uuid`

const promptOccurrenceEligibleQuery = `
SELECT EXISTS (
 SELECT 1 FROM queue_prompt_occurrence_index i
 JOIN queue_event_outbox o ON o.event_id = i.parent_event_id
 JOIN sessions s ON s.id = o.session_id AND s.status = 'active'
 JOIN circles c ON c.id = s.circle_id AND NOT c.is_archived
 JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = i.recipient_id
 JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
 JOIN recitation_queue q ON q.id = o.round_id AND q.session_id = s.id AND q.lifecycle = 'active'
 JOIN recitation_queue_entries e ON e.id = i.queue_entry_id AND e.queue_id = q.id AND e.student_id = i.recipient_id
 WHERE i.projected_event_id = $1::uuid AND i.recipient_id = $2::uuid AND o.session_id = $3::uuid
   AND i.prompt_type = $4 AND i.invalidated_at IS NULL
   AND NOT ` + removedFromSession + `
   AND ((i.prompt_type = 'queue.your_turn' AND e.status = 'reciting') OR
        (i.prompt_type = 'queue.next_soon' AND e.status = 'waiting' AND e.id IS DISTINCT FROM q.selected_entry_id
         AND e.id = (SELECT candidate.id FROM recitation_queue_entries candidate
                     WHERE candidate.queue_id = q.id AND candidate.status = 'waiting'
                       AND candidate.id IS DISTINCT FROM q.selected_entry_id
                       AND ` + studentAccountOpen + `
                     ORDER BY candidate.position LIMIT 1)))
)`

// gradeNotificationEligibleQuery has no session-status condition: a grade stays
// worth announcing after the session ends.
const gradeNotificationEligibleQuery = `
SELECT EXISTS (
 SELECT 1 FROM memorization_progress mp
 JOIN sessions s ON s.id = mp.session_id
 JOIN circles c ON c.id = s.circle_id AND NOT c.is_archived
 JOIN circle_members cm ON cm.circle_id = s.circle_id AND cm.user_id = mp.student_id
 JOIN users u ON u.id = cm.user_id AND u.deleted_at IS NULL
 WHERE mp.id = $1::uuid AND mp.student_id = $2::uuid
   AND NOT ` + removedFromSession + `
)`

const currentPromptNextQuery = `
SELECT e.id::text, e.student_id::text, e.position
FROM recitation_queue q
JOIN recitation_queue_entries e ON e.queue_id = q.id
WHERE q.id = $1::uuid AND q.lifecycle = 'active' AND e.status = 'waiting'
  AND e.id IS DISTINCT FROM q.selected_entry_id
  AND ` + studentAccountOpen + `
ORDER BY e.position LIMIT 1`

const promptEntryFactsQuery = `
SELECT e.id::text, e.student_id::text, q.round_type, q.surah_id, q.from_ayah, q.to_surah_id, q.to_ayah
FROM recitation_queue_entries e JOIN recitation_queue q ON q.id = e.queue_id
WHERE e.id = $1::uuid AND q.id = $2::uuid AND e.status = 'reciting'`

const promptSourceTimeQuery = `SELECT clock_timestamp()`
const invalidatePromptOccurrenceQuery = `UPDATE queue_prompt_occurrence_index SET invalidated_at = $2 WHERE queue_entry_id = $1::uuid AND prompt_type = 'queue.next_soon' AND invalidated_at IS NULL`
const insertPromptOccurrenceQuery = `INSERT INTO queue_prompt_occurrence_index(projected_event_id, parent_event_id, occurrence_ordinal, prompt_type, recipient_id, queue_entry_id) VALUES ($1::uuid, $2::uuid, $3, $4, $5::uuid, $6::uuid)`
