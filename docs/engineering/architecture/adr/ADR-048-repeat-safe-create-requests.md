# ADR-048: Repeat-Safe Create Requests

**Status:** Accepted
**Date:** 2026-12-31
**Decider:** Karim (product owner) approved the fix; the design is technical
**Decision reference:** finding 11 of [ARCHITECTURE-REVIEW-2026-12-25.md](../../audits/ARCHITECTURE-REVIEW-2026-12-25.md)
**Extends:** the replay rule of F-006 ([data model](../../../../specs/006-schedule-calendar-attendance/data-model.md))

## Context

`POST /circles` and `POST /circles/{circleId}/sessions` made a new item for every request. A second press, or a retry after the answer was lost on a weak connection, made two circles or two sessions. Schedules, planned sessions and attendance corrections already solve this: the app sends an `Idempotency-Key`, and the server keeps one row in `schedule_request_replays` for each person and key.

## Decision

1. **Reuse the table; no migration.** `schedule_request_replays` holds a person, a key, a fingerprint of the command, a status and the ID of the made item. Nothing in it is about schedules except the name. Circles and ad-hoc sessions store their rows there, as attendance corrections already do.
2. **One code path.** The replay code moves from `internal/scheduling` to `internal/platform/idempotency`, because `rbac` and `sessions` cannot import `scheduling`. The row and the item commit in one transaction. A lock on person and key makes two requests at the same moment wait for each other.
3. **The key is optional here.** Installed apps send none and keep working as before: every request makes an item. A malformed key is refused with 400.
4. **A key is private and names one content.** It is looked up only under the signed-in person, so another person's equal key is a different key. The same key with other content, for another circle, or for another kind of command gets 409. That answer names no item.
5. **Permission is checked on every repeat**, before the key is looked at. Who may create a circle or a session does not change.
6. **A repeat returns the item as it is now, or 409.** It is refused when the creator is no longer a member of the circle, the circle is archived, or the session has ended. An app that receives 409 drops the key, so the next press makes a new item. For a session the mobile app sends once more by itself: the refused key belongs to a session that has ended.
7. **Clients keep one key per action** until an answer arrives (on the web, until the page closes after success), and use a new one when the content changes. A timeout, 429 or 5xx is not an answer: the earlier request may have worked.

## Consequences

- No new table or column, and no down migration. An older server ignores the header.
- Erasure is unchanged. The rows are already in the erasure inventory as kept: they hold IDs, the random key and a hash, and no text.
- The table name is now narrower than its use. Renaming it would need a migration that breaks the running server during a deploy, for no gain.
- Rows are still never deleted. Creating circles and sessions adds a few rows per person.
- An app that is closed before the answer arrives loses its key. Opening it again and creating the same circle makes a second one.

## Alternatives considered

| Option | Rejected because |
|---|---|
| A key column with a unique index on `circles` and on `sessions` | Two new columns on tables read everywhere, two more lines in the erasure inventory, and no check that the content is the same |
| A new general table | The same columns as the existing one, and two places to look for a used key |
| Refuse a circle with the same name within a minute | Guesses. Two circles with one name are allowed |
| Require the key | Breaks the installed apps |
| Return an ended session or archived circle | The app would open something the person cannot use |
