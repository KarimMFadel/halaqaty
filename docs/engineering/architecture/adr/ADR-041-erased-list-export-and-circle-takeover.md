# ADR-041: Erased-List Export and Taking Over a Circle of an Erased Owner

**Status:** Accepted and built. Decisions by Karim on 2026-12-22 and 2026-12-23 (OQ-071, SP-002 to SP-004). Built by F-001 T148 and T149 on 2026-12-23 (migration `000040_circle_takeover_notices`).
**Date:** 2026-12-23
**Amended:** 2026-12-24 by [ADR-045](ADR-045-account-moderation.md): accounts closed by app staff
**Decision reference:** OQ-071 in [MVP_DECISION_REGISTER.md](../../../management/product/MVP_DECISION_REGISTER.md); SP-002, SP-003 and SP-004 in [STORE_POLICY_REVIEW.md](../../compliance/STORE_POLICY_REVIEW.md)
**Amends:** ADR-024 (erasure) and ADR-035 (closure and circle transfer) only as stated below. No table or column is added.

## Context

A restored database dump can bring back people who were erased, or lose a deletion request made after the dump. The daily list next to each dump is up to a day old. Circles still owned by an erased person came back active, with no owner who can act.

## Decision

1. **Export (T148).** At the end of each hourly run, the erasure worker writes the list of pending and recently erased accounts off the server: account ID, `erase_after`, `keep_name`, nothing else. It covers people waiting for erasure and people erased in the last 35 days, which reaches past every kept dump. The worker writes only when the list changed since its last write; the first run after a start always writes. Each write is a new object `erased-hourly/halaqaty_erased_<UTC time>.csv` in the backup bucket, so no write replaces another; `backup.sh` deletes objects older than 35 days. The bucket is set with `ERASED_LIST_EXPORT_*`; without it, or when a write fails, `ExportFailures` rises and an alert fires. The MinIO SDK stays in `internal/chat/minio` (ADR-023).
2. **Restore step 4.** The command `api reapply-erased-list` reads the daily and hourly lists from stdin and, in one transaction, closes each listed account again with its original `erase_after` and `keep_name`, ends its sessions, transfers and join requests, and reopens its erased uploads for the worker. It then archives every active circle still owned by a listed person, writing the `circle.archive` audit event and the usual archive notices, so raw SQL is no longer needed (answers the SP-004 architect question).
3. **Takeover (T149).** `POST /circles/{circleId}/takeover` lets a current teacher or supervisor member, with an open account, take over a circle that is archived and whose owner is fully erased (`erased_at` set). A returning owner keeps their archived circles (OQ-006). The caller becomes the owner and a teacher; the circle reopens; open ownership transfers end. Lock order is the transfer order: person, archive lock, circle row, members. The first caller wins and the next gets `409 ERR_CIRCLE_TAKEOVER_UNAVAILABLE`. The 10-circle limit does not stop a takeover (Karim, 2026-12-23: the limit is a guide, not a hard stop). The circle keeps its invite link. The audit event is `circle.takeover`, with the previous owner ID. `GET /circles/{id}` returns `can_take_over` so the app shows the button only when the server would accept.
4. **Notices.** Two always-on types are added to `ck_notifications_type`: `circle_takeover_available`, sent by restore step 4 to each current teacher and supervisor of an archived circle; and `circle_reopened`, sent to every other current member when someone takes the circle over. When the erasure worker erases the owner of archived circles, in the same transaction, each current member with an open account is told: teachers and supervisors get `circle_takeover_available`, the others `circle_archived` saying it stays archived until one of them takes it over (Karim, 2026-12-23).
5. **Cancellations after the dump.** Each list starts with `# written <UTC time>`, taken before the list is read, and ends with `# end <count>`; a timed list without its end line or with a wrong count stops the step, because it may be cut short. Lines outside a timed list form a list of unknown age. When one list is newer than all the others, a person named only in older, timed lists cancelled after them: restore step 4 opens their account again (`deleted_at`, `erase_after` cleared, `keep_name` false), as the cancel did. With no such newest list, or for a person also in a list without a time, nobody is reopened, so a failing export never undoes a deletion request. Both point at the circle; the app opens the circle screen, because archived circles are not in My circles.

## Consequences

- The data-loss window for deletions after a restore is one hour instead of a day.
- An archived circle of an erased owner stays read-only until a staff member takes it over; if it has no current teacher or supervisor, it stays archived.
- Restore lists and audit events (`circle.takeover` with `previous_owner_id`, and restore's `circle.archive`, a system action recorded under the erased owner's ID) keep account IDs alone: up to about 10 weeks in lists, 90 days in archived logs. The privacy policy (SP-008) must say so.
- Known gap: archive notices use a fixed source ID per circle, so a circle archived a second time after a takeover may not notify its members again.
