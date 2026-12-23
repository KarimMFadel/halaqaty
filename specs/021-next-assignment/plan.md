# Implementation Plan: Next Assignment

**Branch**: `021-next-assignment` | **Date**: 2026-12-23 | **Spec**: [spec.md](spec.md)
**Input**: Feature specification from `/specs/021-next-assignment/spec.md`

**Status**: Design complete, not approved. No code exists. Q1 to Q8 in the spec and [ADR-044](../../docs/engineering/architecture/adr/ADR-044-next-assignment-storage.md) wait for Karim.

## Summary

One small table holds up to three ranges per student and circle. Three REST operations
read and change it. The server works out from completed turns whether a part is done and
what is left, so the recitation queue does not change. The app shows the assignment in My
progress and on the student's page for staff, then fills it in on the turn in the live
room. Choices and rejected options are in [research.md](research.md).

## Technical Context

**Language/Version**: Go 1.26; Flutter 3.47.4
**Primary Dependencies**: existing `pgx`, Riverpod 2, go_router, dio; nothing new
**Storage**: PostgreSQL 16; one new table ([data-model.md](data-model.md))
**Testing**: Go unit, contract, integration; Flutter unit, widget, `integration_test/`, visual suites
**Target Platform**: Android first, Arabic RTL first
**Project Type**: Mobile app and API
**Performance Goals**: the circle list for 30 students within the 500 ms target of ADR-029
**Constraints**: no change to `backend/internal/queue/`, WebSocket events, notifications, or audio
**Scale/Scope**: one teacher and five students in the trial; at most 30 people and 90 rows a circle

## Constitution Check

| Gate | Before design | After design |
|---|---|---|
| I. Approved spec before code | **Open**: feature approved, spec not | **Open**: T001 blocks every other task |
| II. Mission | Pass | Pass: no late marks, no ranking, no reminders |
| III. Stack | Pass | Pass: nothing new |
| IV. Roles from PostgreSQL, checked input, parameterized SQL | Required | Pass: checked under lock in the same transaction as the change |
| V. Audio | Pass | Pass: untouched |
| VI. Tests first, 80% Go coverage, migration on a fresh schema | Required | In [tasks.md](tasks.md) |
| VII. YAGNI | Required | Pass: no history, version, event, or notification |
| Schema change needs an ADR | Required | **Open**: ADR-044 is Proposed |
| Contract before endpoint | Required | Pass: [proposal](contracts/assignments.md), T002 first |

The two open gates are approvals, not design faults. Planning finished on the
recommendations in the spec; implementation may not start on them.

## Design: server

`backend/internal/progress/assignments.go` and `assignments_queries.go`; handlers in
`handler.go` and `circle_handler.go`; paths in `backend/internal/api/routes.go` and
`backend/cmd/api/routes.go`.

1. **Read**: one query for the caller's circles, and one for a circle. Both join `circle_members` with `role = 'student'`, open accounts, and `NOT is_archived`. Both use the same expression for the rest, which joins `sessions` on `actual_start > set_at`. The circle query also requires the caller to be current staff.
2. **Change**: in one transaction, lock the two accounts, then the circle and both memberships, in the order of `lockAssessmentAccess`, allowing `teacher` and `supervisor`. No matching row means `403`. Then write or delete only the named parts. No version: the last save of a part wins.
3. **Erasure**: one delete in the list in `account_erasure.go`, before the account is marked erased.
4. `Resolver` in `scope.go` is not used: it admits former staff and other circles, which FR-012 refuses.

## Design: app

- **Data**: `NextAssignment` in `features/progress/domain/`, three calls in `progress_api_client.dart`, and two providers, for my assignments and for a circle's.
- **Student**: `NextAssignmentCard` above the tabs in My progress, following its circle filter, and under the grade in `RecitationDetailScreen`. With nothing open it takes no space. A failed load shows one line with "Try again".
- **Staff, any time**: `NextAssignmentEditor` in the same place on the student's page: three rows, each opening `RecitationRangeFields(isAssigning: true)` in place with "Use this range", plus Clear, and one Save for the rows that were confirmed, cleared, or accepted. A rest shows on its row as a suggestion and is accepted by tapping it. A fixed line says the assignment starts from the next session. Former staff do not see it.
- **Staff, in the room** (after the approved look merges): what is left of a part set before the session shows by the current student's name; grading starts from it; `NextAssignmentStep` holds the same editor with the rest of the part just recited already accepted, and uses `DockButtons` for "Save assignment" and "Not now".

### The room on the coming branch

Read from `claude/live-room-approved-design-27c34c` with git; not changed.

| File there | What F-021 does |
|---|---|
| `queue/queue_manager_panel.dart` | Shows the current student's part; opens the panel for a round without grades when there is a part (Q7); shows the step after a completed turn |
| `queue/queue_grading_panel.dart` | Takes what is left of the part as a separate starting range (research 6); can hide grade and note |
| `recitation_range_fields.dart` | Its `RecitedRangeEditor` starts from the part. `RecitationRangeFields` keeps its interface on both branches, so the editor for story 1 does not wait |
| `room/student_turn.dart` | One line with the student's own part |
| `room/turn_layout.dart`, `room/next_step.dart` | Reused; the step is a state of the panel, not a new `NextStepAction` |
| `session_room_screen.dart` | Loads assignments, leaves out those set after the session started, and passes them down |

## Privacy

An assignment is about one student and is as private as a grade. It never enters a queue
payload, a notification, or a log line. Tests cover each role in FR-012, leaving, and
erasure. The access and erasure parts need Karim's own review, or an independent review he
names instead (T039).

## Project Structure

### Documentation (this feature)

```text
specs/021-next-assignment/
├── spec.md, plan.md, research.md, data-model.md, quickstart.md, tasks.md
├── next-assignment-sample.html
├── checklists/requirements.md
└── contracts/assignments.md
```

### Source Code (repository root)

```text
backend/
├── migrations/000043_next_assignments.{up,down}.sql
├── internal/progress/assignments.go, assignments_queries.go
├── internal/auth/account_erasure.go, account_erasure_queries.go
└── tests/contract/, tests/integration/
mobile/
├── lib/features/progress/{domain,data,application,presentation}/
├── lib/features/sessions/presentation/{room,queue}/
└── test/, integration_test/
```

**Structure Decision**: Extend the progress package and feature. No new package or feature folder.

## Texts of other features

A yes to Q3 changes `JOURNEY.md` T-13, and a yes to Q7 changes F-020 and the journey in both
languages. The spec lists them under the questions. T037 makes the changes with the code.

## Rollout

Migration, then server, then app. Old and new versions work together (ADR-044, Consequences).

## Complexity Tracking

No violation to justify.
