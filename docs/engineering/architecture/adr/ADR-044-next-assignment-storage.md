# ADR-044: Next Assignment Storage

**Status:** Proposed. Not approved and not built.
**Date:** 2026-12-23
**Decider:** Karim (product owner)
**Decision reference:** F-021 in [MVP_DECISION_REGISTER.md](../../../management/product/MVP_DECISION_REGISTER.md)
**Amends:** ADR-019, only by naming one table that is not history and may cascade from a membership.

## Context

F-021 stores what each student prepares for next time in a circle: up to three optional ranges (new memorisation, near revision, far revision). A part stays open until it is recited or changed. After a partial recitation the application suggests the rest. No table holds this today, and a new table needs an ADR.

An assignment is an instruction for the future. It is not a record of what happened, so the rules for student history (ADR-019, ADR-029) do not fit it.

## Decision

1. **One table, current values only.** `next_assignments`, with primary key `(circle_id, student_id, part)`. `part` is `new_memorization`, `revision`, or `old_revision`, the values the rounds use. The range uses the four columns and the check of ADR-033. `set_at` is when it was set, also when the same range is set again. A change replaces the row, the last save wins, and clearing deletes it. There is no version column.
2. **It belongs to the membership.** `(circle_id, student_id)` references `circle_members (circle_id, user_id)` with `ON DELETE CASCADE`. Leaving, removal, and any later way of ending a membership delete the assignment in the same transaction. Joining again starts empty.
3. **"Recited" and "the rest" are worked out when reading.** The server takes the `memorization_progress` rows of the same student, circle, and type, from sessions whose `actual_start` is after `set_at`, leaves out those graded `repeat`, and subtracts their ranges from the part. Nothing left means the part is done and is not returned. Otherwise the rest is the shortest continuous range holding what is left. Finishing a turn writes nothing here, so `backend/internal/queue/` does not change. Both the session rule and the `repeat` rule wait for Karim (Q6 and Q4 in the specification); neither changes the table.
4. **Who may see and change it.** The student reads their own. Current teachers and supervisors of that circle read and change it. Former staff, other students, and staff of other circles are refused. The former-staff access and the "all circles" view of ADR-029 do not include it. It is not shown or changed while the circle is archived, the person is not a student there, or the student's account is closed.
5. **Erasure.** A deactivated account keeps its rows, so a return restores them. Erasure deletes them, also when the person left their name, because an assignment is not part of anyone's isnad. Erasure keeps the membership row, so this needs its own delete in the erasure transaction and a line in the erasure inventory. Applying the erased list after a restore runs the same delete.
6. **No author column.** Who set a part is not asked for or shown.

Migration: `000043_next_assignments`, or the next free number when it is built.

## Consequences

- A done part keeps its row until it is replaced, cleared, or the membership ends. It is never returned.
- One recitation can close a part without any staff action, and staff never see a stale "done" flag.
- A part set during a session is for the next one. If the student recites it in the same session, staff clear or replace it by hand.
- There is no history. The follow-up message (F-011) can read the current assignment, but nobody can ask what was assigned last month. If the trial needs that, it takes a new decision.
- A teacher and a supervisor who disagree cannot see which of them changed a part.
- Deploy the migration and server before the application. An older application keeps working and never shows assignments. A newer application on an older server treats them as not loaded and uses the round's range.
- The down migration drops the table and every open assignment. Progress is untouched.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Three ranges as columns on `circle_members` | Twelve nullable columns on a table that every access check reads |
| Close or shorten the part inside the turn's transaction | Changes the queue's most sensitive transaction, needs a stored state that a grade correction must undo, and would change the part without staff accepting it |
| Append-only assignments with a status | A history nobody asked for, and more personal data to erase |
| Plain foreign keys and a delete in each leave path | A later path could forget it. ADR-029 used a trigger for the same reason |
| `set_by` for accountability | One more person's data to handle for a question nobody has asked. It can be added later |
| Count turns completed after `set_at`, in any session | A turn under way, or a second round the same evening, would close what was set for next time |
| Count turns that started after `set_at` | The queue clears a turn's `started_at` when it completes, and the queue would have to change |
| A version column | Two people changing the same part of the same student at once is rare in a circle, and the screen shows the result |
| One free-text field | Cannot fill in the turn or work out the rest |

## References

- [F-021 specification](../../../../specs/021-next-assignment/spec.md), [plan](../../../../specs/021-next-assignment/plan.md), [data model](../../../../specs/021-next-assignment/data-model.md)
- [ADR-019](ADR-019-no-cascade-student-history.md), [ADR-029](ADR-029-student-progress-access-and-history.md), [ADR-033](ADR-033-recitation-range-across-surahs.md), [ADR-035](ADR-035-account-closure-states-and-circle-transfer.md), [ADR-041](ADR-041-erased-list-export-and-circle-takeover.md)
