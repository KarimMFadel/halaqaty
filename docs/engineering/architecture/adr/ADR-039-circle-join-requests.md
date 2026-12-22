# ADR-039: Circle Join Requests

**Status:** Accepted and built. Approved by Karim on 2026-12-22, with the answers below. Built by F-002 T099 on 2026-12-22 (migration `000038_circle_join_requests`); see "As built" below.
**Date:** 2026-12-22
**Decision reference:** OQ-070 in [MVP_DECISION_REGISTER.md](../../../management/product/MVP_DECISION_REGISTER.md)
**Amends:** ADR-010 (circle roles and invitations) only by adding a way in; named invitations are unchanged.

## Context

OQ-070: any member may share the circle link. Each circle's teachers and supervisors choose whether joining is **open** (anyone with the link, or from discovery, joins at once) or needs **approval** (the person asks, and a current teacher or supervisor accepts or declines). Approval applies to joins from discovery and from the link. Discovery (public or private) is a separate setting, and any combination is allowed. Capacity (30, FR-002) and the membership limit (10, FR-008) still apply. Named invitations stay as they are.

Today every join is immediate: `POST /circles/{id}/join` (discovery) and `POST /circles/join` (invite code) insert a student membership in one transaction. There is no record of a request and no way to wait for a decision.

## Decision

1. **Circle setting.** Add `circles.join_policy VARCHAR(20) NOT NULL DEFAULT 'open'` with `CHECK (join_policy IN ('open', 'approval'))`. Existing circles keep joining at once. Create and update accept `join_policy`. Active teachers and supervisors may change it (Karim, 2026-12-22); because `PUT /circles/{id}` is teacher-only, T099 lets supervisors change this one setting and nothing else.
2. **Request table.** Add `circle_join_requests`:
   - `id UUID PK`, `circle_id` → `circles`, `requester_user_id` → `users`, both `ON DELETE RESTRICT`.
   - `source VARCHAR(20) NOT NULL CHECK (source IN ('discovery', 'link'))`, so staff can see how the person came.
   - `state VARCHAR(20) NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'accepted', 'declined', 'cancelled'))`.
   - `created_at`, `resolved_at` (null only while pending, same check as `circle_invitations`), `resolved_by_user_id` (null when the system or the requester ended it).
   - A partial unique index allows one pending request per circle and person. A partial index on pending rows by `(circle_id, created_at, id)` serves the staff list, and one by `(requester_user_id, created_at, id)` serves "my requests".
   - No message field: a free-text note would be new personal data to moderate and erase.
3. **Asking.** Both join routes keep their paths. When the circle's policy is `approval` and the caller is not a member, the route creates (or returns the existing) pending request and answers `202 Accepted` with the request. An `open` circle answers as today (`201`/`200`). The request is refused at once with today's `409` errors when the circle is archived or full, or the person already has 10 active circles, so nobody waits for a request that cannot be accepted.
4. **Deciding.** Active teachers and supervisors of the circle list pending requests and accept or decline each one:
   - `GET /circles/{circleId}/join-requests`
   - `POST /circles/{circleId}/join-requests/{requestId}/accept`
   - `POST /circles/{circleId}/join-requests/{requestId}/decline`

   Accepting runs the join transaction of today, in the same lock order: requester user lock, then the circle `FOR UPDATE`, then the member rows. It checks again that the circle is active and not full and that the requester is active and under the limit, inserts the student membership, and marks the request `accepted`. If a check fails, the request stays pending and the answer is the matching `409`; staff may decline it instead.
5. **The requester.** `GET /users/me/join-requests` lists their pending requests, and `DELETE /circles/{circleId}/join-requests/mine` cancels one. After a decline they may ask again 24 hours after the decision (Karim, 2026-12-22); an earlier request is refused with `409`. The existing per-user rate limit applies.
6. **Learning the result.** Two notification types are added to `notifications.type` and the preference list:
   - `circle_join_requested` to each active teacher and supervisor, in the same transaction as the request, using the recipients query and expiry of today's `student_joined_circle`. It is a push for each request, not only a list entry (Karim, 2026-12-22).
   - `circle_join_resolved` to the requester when a request is accepted or declined, in the decision's transaction.

   Both go through the existing outbox, so a failed push never undoes the request or the decision.
7. **How requests end.**
   - Archiving the circle cancels its pending requests in the archive transaction. The requester gets no notification; the circle no longer appears to them.
   - A full circle keeps its requests pending; accepting is refused until a place frees up, and staff may decline.
   - Switching the circle to `open` leaves pending requests for a decision; it does not accept them.
   - Closing the requester's account (deactivation or deletion) cancels their pending requests in the closing transaction. Erasure deletes all their request rows, as it does other personal rows (ADR-035).
   - Requests do not expire, like named invitations (OQ-036).
8. **Contracts.** `docs/contracts/openapi.yaml` gains the routes, `JoinRequest` and `JoinRequestList` schemas, `join_policy` on circle create, update and read, and the `202` answers. Discovery shows `join_policy`, so the button can say "Ask to join".

## Consequences

- One new column, one new table, two new notification types, and a migration that extends two `CHECK` constraints. `ARCHITECTURE.md` must list them, and the migration number is taken when T099 starts.
- Join responses gain a `202` case. Older app builds expect a membership after any 2xx join answer, so they would likely open a circle they cannot load yet. The app must be updated before a circle switches to approval; until then every circle stays `open`.
- Staff of a busy circle get one notification per request. If that is too many, the preference turns it off.
- The erasure inventory and its tests must include the new table.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Store requests as `circle_invitations` rows | The sender and recipient are reversed, the requester may not choose the role, and staff decide instead of the recipient. Mixing them would weaken the "nobody becomes a teacher without accepting" checks |
| A pending membership row in `circle_members` | Every membership, role and roster query would have to exclude it, which is easy to miss and would leak circle content |
| New join routes for approval circles | The app would need to know the policy before asking, and the link page would need two flows |
| Requests that expire after a fixed time | Needs a job or lazy expiry, and named invitations already do not expire |
| No notification to staff | Requests would wait unseen; staff have no other prompt |
| Accept a request automatically when the circle switches to open | It would bypass the capacity check that staff see when deciding |

## As built (F-002 T099, 2026-12-22)

- Migration `000038_circle_join_requests` adds the column, the table, its four indexes and the two notification types; `circle_join_requested` is configurable and on by default, `circle_join_resolved` is always on.
- Both notices point at the circle (`source_ref` type `circle`), so the app opens the circle's request list; the request ID is in the notice's source event ID, and the push for a request is sent only while that request waits and its recipient is still an active teacher or supervisor of that circle. No new `source_ref` type was needed.
- `PUT /circles/{id}` is open to teachers and supervisors; a supervisor's body may hold only `join_policy`, anything else is `403`.
- The list schema is named `JoinRequestListResponse`, like the other list responses.
- Asking again too soon answers `409 ERR_JOIN_REQUEST_TOO_SOON`.
- When a member leaves or is removed, they are also disconnected from an active live session in that circle (T100, through a small interface that `internal/sessions` implements).
- The app: an approval switch on create and edit and on the staff request list, "Ask to join" in discovery, the waiting request under My circles with a way to withdraw it, and the request list with Accept and Decline for teachers and supervisors.

## Karim's answers (2026-12-22)

All three are decided and not built; T099 builds them with the rest of this ADR. PR 41 (T093–T097) contains none of them.

1. Supervisors as well as teachers may switch a circle between open and approval.
2. Staff get a push notification for each join request.
3. A declined person may ask again after 24 hours.
