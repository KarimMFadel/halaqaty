# ADR-011: Circle Retirement Uses Archive-Only Semantics

**Status:** Accepted  
**Date:** 2026-08-07  
**Deciders:** Karim (product owner)

## Decision

Circle retirement is represented by the existing `circles.is_archived` state. No
hard-delete endpoint, repository method, SQL statement, or cascading deletion is
introduced for circles. Archived circles remain readable for retained history and
reporting, while new joins and other activity are rejected.

## Consequences

- Foreign keys and history remain intact after retirement.
- Archive operations must be teacher-authorized and idempotent.
- A circle with an active session cannot be archived through this operation
  (Karim, 2026-12-19). Archive and session start lock the circle row before any
  session row, so they cannot leave an archived circle with an active session.
- Queue and grade changes are refused after archiving. They take a shared
  per-circle archive advisory lock before any other lock, and archiving takes it
  exclusively first, so neither can deadlock with membership changes, which lock
  users before the circle row. Any other archive path must take the same lock.
  Members keep read access.
- Session start holds the circle row while it references users, and membership
  changes lock users before the circle row. They cannot deadlock because
  membership changes lock users `FOR NO KEY UPDATE` and session admission locks
  the account `FOR KEY SHARE`. Account closure locks `FOR UPDATE` and excludes
  both. Do not strengthen the first two. Manager account closure (route not
  registered) still locks users before circles and can deadlock with a start;
  fix that before enabling the route.
- Archiving checks the caller's role before it takes the archive lock, and again
  under it, so a refused request cannot delay queue changes.
- API documentation uses `DELETE /circles/{circleId}` only as the archive action;
  its description must explicitly prohibit hard deletion.

## References

- [ADR-010](ADR-010-circle-role-management.md)
- [Circle Management feature](../../../../specs/002-circle-management/spec.md)
