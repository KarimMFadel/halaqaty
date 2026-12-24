# ADR-042: Chat Reports and Blocks

**Status:** Accepted and built by F-004 T102 on 2026-12-23 (migration `000039_chat_reports_and_blocks`).
**Date:** 2026-12-23
**Decision reference:** OQ-072 in [MVP_DECISION_REGISTER.md](../../../management/product/MVP_DECISION_REGISTER.md); SP-012 in [STORE_POLICY_REVIEW.md](../../compliance/STORE_POLICY_REVIEW.md)
**Amended:** 2026-12-24 by [ADR-045](ADR-045-account-moderation.md): app staff review reports in the app. 2026-12-23 (response time, reports outside chat, reporter erasure; see the amendment below).
**Amends:** ADR-021 (chat persistence) only by adding two tables and a block check to existing chat reads; no message, upload or outbox column changes.

## Context

Apple App Review Guideline 1.2 and Google Play's user-generated content policy require a way to report offensive content and to block abusive users in apps where people who do not know each other chat. Halaqaty has group chat, direct chat and live audio, with students from 13. Karim approved on 2026-12-22 the smallest version that meets both stores: report a message or a person (long press, a short reason), stored for staff review; block a person, so the blocker no longer sees their messages and direct messages between them stop. Teachers and supervisors keep removing members. The store-compliance review of PR 64 asked that blocking also cover direct-message media uploads and media link renewal.

## Decision

1. **Block table.** `user_blocks (blocker_user_id, blocked_user_id, created_at)`, primary key on the pair, both references to `users` with `ON DELETE RESTRICT`, and a check that nobody blocks themself. An index on `(blocked_user_id, blocker_user_id)` serves the two-way check. Unblocking deletes the row; there is no history.
2. **Report table.** `chat_reports`: UUID `id`, `reporter_user_id`, `reported_user_id`, nullable `message_id` (null for a report about the person), `reason` (`spam`, `harassment`, `inappropriate`, `other`), optional `note` up to 300 characters, `status` (`open`, `reviewed`), `created_at`, and `reviewed_at` (set exactly when reviewed). The message content is not copied: staff read it from `messages`, so the message's own erasure rule still applies. A person reports a message once; a person has at most one open report about the same person. A partial index on open reports serves the staff queue.
3. **Who may report or block.** A message report needs a message the reporter can see: a group message from their current membership period, or a direct message sent to them. A person report and a block need a person the reporter shares a circle with now, whose account is open; the check waits for an erasure in progress, so no block or report outlives it. Nobody reports their own message or themself, or blocks themself. Naming oneself as the person answers `422`, since everyone knows their own ID; every other refusal answers `404` with the same message, so the routes never tell whether a person or message exists. Unblocking always succeeds. Repeating a report or a block succeeds and changes nothing.
4. **What a block hides.** For the blocker only, the blocked person's group messages leave history, search, pinned messages and reply quotes; the blocker cannot reply to them; their live `chat.message` and `chat.typing` events are not delivered to the blocker; group notices are not created for the blocker and are rechecked before the push; and their group media links stop renewing for the blocker. The blocked person still sees the blocker's group messages: in a group, blocking is one way.
5. **Direct messages stop both ways.** The one query that decides whether a pair may talk (`findQualifyingDMCircleQuery` and its locking twin) now also requires that neither has blocked the other. History, sending, replying, deleting, direct uploads, sending direct media, media link renewal, typing, live direct events and direct notices all ask it, so they all stop together, and they answer as for any ineligible pair: the blocked person is not told about the block. The push recheck for direct notices adds the same condition.
6. **Routes.** `POST /reports`, `GET /users/me/blocks`, `PUT /users/me/blocks/{userId}`, `DELETE /users/me/blocks/{userId}`, all behind authentication and the per-user rate limit. There is no route that reads reports. Each new report writes a `chat.report` audit line with IDs only; blocks write `chat.block` and `chat.unblock`.
7. **Staff review.** For the pilot, staff read open reports on the server (DEPLOYMENT.md, "Chat reports"), act with the existing tools (a teacher removes the member, or the account is closed), and mark the report `reviewed`. A staff screen is not built.
8. **Erasure.** Erasing an account deletes its blocks in both directions and every report by or about it, in the chat erasure step. The erasure inventory lists both tables as deleted rows.

## Consequences

- Two new tables, no new columns on existing tables. `ARCHITECTURE.md` lists them.
- Every group history, search, pin and reply-quote read gains one `NOT EXISTS` on the primary key of `user_blocks`; the direct-pair check gains one on both indexes. Each is an index lookup per row.
- A teacher who blocks a student stops seeing that student's group messages, including ones the teacher might moderate. Removing the member remains the teacher's tool; the app says what blocking hides.
- A blocked pair's direct history is hidden from both until unblocked; nothing is deleted.
- Reports about an erased person are deleted with the account, so staff lose them; by then the account and its messages are gone.
- Group read receipts are not filtered: the blocker can still see that the blocked person read the blocker's group message, and a blocker who still holds a hidden message's ID can mark it read. Hiding it was left out to keep the change small. Direct read receipts use the pair check, so they stop both ways.
- The pin limit counts pins the blocker cannot see, and a moderator can still pin or unpin a hidden message by its ID.
- While blocked, neither person can delete a direct message they sent, since deletion asks the pair check too; the message stays hidden from both until unblock.

## Amendment 2026-12-23: response time, reports outside chat, reporter erasure

Karim decided three points from the store-compliance review of T102 (SP-012). The register holds the rules: OQ-073, OQ-075 and OQ-077.

1. **Response time (OQ-073).** Staff handle every report within 48 hours. A watch counts the open reports every 15 minutes from the partial index on open reports, and `/metrics` shows `reports.OverdueReports` (open 24 hours or longer), `reports.OldestOpenSeconds` and `reports.LastMeasuredUnix`. Any overdue report raises an alert (DEPLOYMENT.md 7.4 and 7.7). No column changes.
2. **Reports outside chat (OQ-075).** The circle member list and the live room's people list offer "report this person" and block, with the same sheet and routes as chat. The rules of decision 3 still apply: the two people share a circle now. No API change.
3. **Reporter erasure (OQ-077).** Decision 8 changes. Erasing an account still deletes its blocks both ways and every report about it. A report it made stays, with `reporter_user_id` and `note` cleared, so staff keep the complaint. Migration `000041_keep_reports_after_reporter_erasure` makes `reporter_user_id` nullable and adds a check that a report without a reporter has no note. Its down migration refuses while such reports exist, rather than delete them.

Checked against the earlier erasure decisions before building (Karim's condition): OQ-056 erases the person's own text (messages, files, what staff wrote about them) and keeps history without identity, which is what clearing the ID and note does; the reason, the reported person and the reported message are about someone else. OQ-071's restore step re-runs the same erasure step, so a restore clears these reports again. OQ-069 and the birth year are not involved. ADR-035's note on history without a name applies here too: in a direct-message report, the reported message still names its recipient, who is the erased reporter's tombstone ID with no profile, as in every other kept history row; where the person chose to keep their name on circle records (OQ-071), that tombstone keeps the name, as their other records do. Nothing conflicted.

**Consequences.** The erasure inventory lists `chat_reports.reporter_user_id` and `note` as erased instead of the whole row. A report by an erased person cannot be deduplicated against a later one, since it has no reporter. How long reviewed reports are kept is not decided; they stay until the reported person is erased. The `chat.report` audit line names the reporter and the report ID, so the report stays linkable to its reporter in the logs until archived logs are deleted after 90 days (DEPLOYMENT.md 7.5 and 7.7); the anonymity is complete only after that.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Copy the message content into the report | A second copy of personal text that erasure would have to find; staff can read the message itself |
| Free-text reason only | Harder to sort and count; the fixed list plus an optional note covers both |
| Two-way hiding in groups | The blocked person would lose messages from the teacher who blocked them; stores require only that the blocker stops seeing the abuser |
| A staff screen and report API | Not needed for the pilot; an audited server query is enough (T102) |
| Telling the blocked person | Invites retaliation; the stores do not ask for it |
