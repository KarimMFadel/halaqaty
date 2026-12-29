# Data Model: Session Summary and Follow-up Report

**No table, column, or migration.** Nothing new is stored on the server.

## Read for the summary

| Item | From | Used for |
|---|---|---|
| Student, attendance | `session_attendance` through the existing attendance read | The row; the report's attendance section |
| Student, kind, range, grade, time | `memorization_progress` with `recitation_queue_entries.completed_at`, through the new read | The turns, oldest first |
| Current student, open parts | `circle_members`, `next_assignments` through the existing assignments read | Whether a report is offered; the assignment section, from `range`, not `rest` |

A row is any student with attendance or a completed turn in the session, joined by ID.
Erased people without a kept name have no ID: they are listed last and not counted.

## On the phone only

| Item | Life |
|---|---|
| Report, phrases, own words | While the report screen is open |
| The picture's file, in the private cache folder | Ten minutes, or until sign-out (FR-016) |
| Mark "Share opened" on a row | While the summary is open (K4) |
