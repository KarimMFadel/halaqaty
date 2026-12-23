# Research: Next Assignment

Checked against `29d8a65` and, for the room, branch `claude/live-room-approved-design-27c34c` at `5310ffe`.

## 1. Where "recited" is decided

- **Decision**: Work it out when reading, from completed turns created after the part was set.
- **Rationale**: Finishing a turn stays untouched. Two partial turns together close a part. The suggestion is still there for another member of staff, after "Not now", and after restarting the application.
- **Alternatives considered**: closing the part inside `TurnService.Complete`, or in the application; see [ADR-044](../../docs/engineering/architecture/adr/ADR-044-next-assignment-storage.md).

## 2. Working out the rest

- **Decision**: Number the Ayahs in the query with the `surah_offsets` idea in `scope_queries.go`, then subtract with PostgreSQL ranges: `int4multirange(part) - range_agg(recited)`. `isempty` means done; `lower` and `upper` give the rest.
- **Rationale**: PostgreSQL 16 is used locally and in CI, and multiranges exist since 14. Stored ranges stay as ADR-033 has them; the numbers exist only inside the query. A query on typed-in values gave the right answer for a recitation at the start, in the middle, over the whole part, for none, and for two turns crossing a Surah.
- **Alternatives considered**: the same arithmetic in Go or in Dart. More code, and Dart alone could not tell another member of staff.

## 3. One request for a change

- **Decision**: One `PATCH` with only the parts that change; `null` clears a part. No version and no idempotency key.
- **Rationale**: Two people can change different parts without undoing each other. Repeating a request gives the same result.
- **Alternatives considered**: replacing all three parts at once loses the other person's change; one request per part can save half of a step.

## 4. Where the code lives

- **Decision**: `backend/internal/progress/`, beside `assessments.go`. In the app, `mobile/lib/features/progress/`, plus one step widget in `sessions/presentation/room/`.
- **Rationale**: The package already has the request handling, the range type from `queue`, and the lock order of `lockAssessmentAccess`. A new package would copy them. Being in this package does not put assignments in progress: no progress query reads the new table (FR-013).

## 5. How the room gets it

- **Decision**: The room reads the circle's assignments by REST when it opens, when the current turn changes, and after a turn is completed. No new WebSocket event and no new field in `QueueState`.
- **Rationale**: The rounds and their contract stay as they are. With one teacher, almost every change comes from the same phone.
- **Alternatives considered**: adding the part to each queue entry. It would need rules for hiding it from other students in a payload everyone receives.

## 6. The recited range must be sent

- **Finding**: `QueueGradingPanel` sends no range when it equals the round's range, and the server then records the round's range. If the part were passed in as `assignedRange`, an unchanged turn would record the **round's** range, not the student's.
- **Decision**: The panel gets the part as a separate starting range and still compares with the round's range before sending.

## 7. Rounds without grades

- **Finding**: Finishing such a turn completes it at once with no range (`onCompleteWithoutGrade`). The server already accepts `recited_range` there.
- **Decision**: With a matching part, the same panel opens with the range only, so nothing is recorded that the teacher did not see. Without one, it completes at once, as today.

## 8. Notification

- **Finding**: `grade_posted` is created by the queue outbox for graded turns only and opens `RecitationDetailScreen`. It is usually sent before the assignment is saved in the step that follows.
- **Decision**: Leave the notification and its text alone. The screen it opens reads the current assignment, so it is right whenever the student opens it.
