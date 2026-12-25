# Data Model: Session Summary and Follow-up Message

**No table, column, or migration.** Nothing new is stored, on the server or on the phone.

## Read for the summary

| Item | From | Used for |
|---|---|---|
| Student, attendance | `session_attendance` through the existing attendance read | The row; the message's attendance line |
| Student, kind, range, grade, time | `memorization_progress` with `recitation_queue_entries.completed_at`, through the new read | The turns, oldest first |
| Current student, open parts | `circle_members`, `next_assignments` through the existing assignments read | Whether a message is offered; the assignment lines, from `range`, not `rest` |

A row is any student with attendance or a completed turn in the session, joined by ID.
Erased people without a kept name have no ID: they stay as today's attendance rows.

## On the phone only

| Item | Life |
|---|---|
| Message text, with changes and the note | While the message screen is open |
| Mark "share opened" or "copied" on a row | While the summary is open (K4) |
