# Tasks: Next Assignment

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md), [data-model.md](data-model.md), [contracts](contracts/assignments.md), [quickstart.md](quickstart.md)
**Tests**: Required by constitution VI. Write them first and see them fail.

**Nothing starts before T001.** After it, each task says when it can start:

- **(NOW)**: does not touch the live room screens.
- **(ROOM)**: waits until the approved room look (branch `claude/live-room-approved-design-27c34c`) is merged to `main` and this branch has it.
- **Needs Qn**: also waits for that answer. If the answer differs from the recommendation, change the spec and the task first.

## Phase 1: Approval and contract

- [ ] T001 Record Karim's answers to Q1–Q5 and his approval in `specs/021-next-assignment/spec.md` and `docs/management/product/MVP_DECISION_REGISTER.md`, update `docs/management/arabic/DECISIONS_AR.md`, and set `docs/engineering/architecture/adr/ADR-044-next-assignment-storage.md` to Accepted
- [ ] T002 (NOW) Add the three operations and two schemas from `contracts/assignments.md` to `docs/contracts/openapi.yaml`; `make api-lint` passes
- [ ] T003 [P] (NOW) Add `next_assignments` to `docs/engineering/architecture/ARCHITECTURE.md` (diagram and table notes)

---

## Phase 2: Foundational (server storage)

**Purpose**: The table and its deletion rules, before anything writes to it

- [ ] T004 (NOW) Integration test in `backend/tests/integration/next_assignments_migration_test.go`: up, down, and up again on a fresh schema; range check; one row per part; the row goes when the membership is deleted
- [ ] T005 (NOW) Migration `backend/migrations/000043_next_assignments.up.sql` and `.down.sql`, or the next free number (depends on T004)
- [ ] T006 (NOW) Erasure test in `backend/internal/auth/account_erasure_integration_test.go` (rows gone with and without a kept name; kept for a deactivated account) and the line in `backend/internal/auth/erasure_inventory_integration_test.go`
- [ ] T007 (NOW) Delete the person's assignments in `backend/internal/auth/account_erasure.go` and `account_erasure_queries.go`; add the inventory row in `specs/001-auth-roles-profile/data-model.md` (depends on T005, T006)

**Checkpoint**: An assignment cannot outlive the membership or the account

---

## Phase 3: User Story 1 - Set and see the assignment (Priority: P1) 🎯 MVP

**Goal**: Staff set it on the student's page; the student sees it in My progress
**Independent Test**: quickstart steps 1, 2, and 9

- [ ] T008 [P] [US1] (NOW) Contract tests for the three operations in `backend/tests/contract/next_assignments_contract_test.go`
- [ ] T009 [P] [US1] (NOW) Integration tests in `backend/tests/integration/next_assignments_access_test.go`: every role in FR-012, former staff, another circle's staff, an archived circle, a closed account, a student who became staff; changing one part keeps the others; two staff changing different parts at once; progress map and statistics unchanged (SC-004)
- [ ] T010 [US1] (NOW) Reads and the locked change in `backend/internal/progress/assignments.go` and `assignments_queries.go` (depends on T005, T009)
- [ ] T011 [US1] (NOW) Handlers in `backend/internal/progress/handler.go` and `circle_handler.go`; paths in `backend/internal/api/routes.go` and `backend/cmd/api/routes.go`; messages in `backend/internal/platform/httpconst/` (depends on T002, T008, T010)
- [ ] T012 [P] [US1] (NOW) App tests: request shapes in `mobile/test/contract/openapi_requests_test.dart`; loading, failure, and only changed parts sent in `mobile/test/features/progress/next_assignment_test.dart`
- [ ] T013 [US1] (NOW) `mobile/lib/features/progress/domain/next_assignment.dart`, calls in `data/progress_api_client.dart`, and `application/next_assignment_providers.dart` (depends on T002, T012)
- [ ] T014 [P] [US1] (NOW) Widget tests in `mobile/test/widget/progress/next_assignment_test.dart`: the student's card with the circle filter, empty, and failed states; the staff editor setting, changing, and clearing, a failed save, and nothing for former staff; both languages, 320 dp, 200% text
- [ ] T015 [US1] (NOW) `mobile/lib/features/progress/presentation/next_assignment_card.dart`, shown in `my_progress_screen.dart` (depends on T013, T014)
- [ ] T016 [US1] (NOW) `mobile/lib/features/progress/presentation/next_assignment_editor.dart`, shown in `student_progress_screen.dart` (depends on T013, T014)
- [ ] T017 [US1] (NOW) Journey in `mobile/integration_test/next_assignment_flow_test.dart` (depends on T015, T016)

**Checkpoint**: Useful by itself, without the live room

---

## Phase 4: User Story 2 - It stays open until it is recited (Priority: P1)

**Goal**: A recited part goes; the rest is suggested
**Independent Test**: quickstart step 5, with turns completed through the existing API

- [ ] T018 [US2] (NOW) Integration tests in `backend/tests/integration/next_assignments_rest_test.go`: recited in full, start, middle, end, two turns, across Surahs, more than assigned; another type, a test round, another circle, a turn before `set_at`; skipped and opted out; the same range set again; 30 students within 500 ms
- [ ] T019 [US2] (NOW) Done and rest in `backend/internal/progress/assignments_queries.go` (depends on T010, T018)
- [ ] T020 [US2] (NOW) Show and accept the suggestion in `mobile/lib/features/progress/presentation/next_assignment_editor.dart`, test first in `mobile/test/widget/progress/next_assignment_test.dart` (depends on T016, T019)
- [ ] T021 [US2] (NOW) **Needs Q4.** Turns graded "Repeat" do not count, also after a grade correction: test and condition in the files of T018 and T019

**Checkpoint**: The assignment keeps itself up to date

---

## Phase 5: User Story 3 - Ready on the student's next turn (Priority: P1)

**Goal**: The turn starts from the matching part
**Independent Test**: quickstart steps 3 and 7

- [ ] T022 [P] [US3] (ROOM) Widget tests in `mobile/test/widget/sessions/queue/queue_grading_panel_test.dart` and `queue_manager_panel_test.dart`: an unchanged turn sends the part, not nothing, when it differs from the round (research 6); no part and a failed load behave as today; a round without grades opens the range only; a part that arrives late never replaces a changed range
- [ ] T023 [P] [US3] (ROOM) Widget test in `mobile/test/widget/sessions/room/student_turn_view_test.dart`: the student sees their own part and nobody else's
- [ ] T024 [US3] (ROOM) Load assignments in `mobile/lib/features/sessions/presentation/session_room_screen.dart` when the room opens, the current turn changes, and a turn is completed (depends on T013, T019)
- [ ] T025 [US3] (ROOM) Start the recited range from the part in `queue/queue_grading_panel.dart` and `recitation_range_fields.dart` under `mobile/lib/features/sessions/presentation/` (depends on T022)
- [ ] T026 [US3] (ROOM) Show the part by the current student, and confirm the range in a round without grades, in `mobile/lib/features/sessions/presentation/queue/queue_manager_panel.dart` (depends on T024, T025)
- [ ] T027 [US3] (ROOM) The student's own part in `mobile/lib/features/sessions/presentation/room/student_turn.dart` (depends on T023, T024)
- [ ] T028 [US3] (ROOM) Extend `mobile/integration_test/teacher_round_journey_test.dart` and the pictures in `wave2_sessions_visual_test.dart` (depends on T026, T027)

**Checkpoint**: The teacher no longer types each student's range

---

## Phase 6: User Story 4 - Set it right after the turn (Priority: P2)

**Goal**: The step after "Save grade"
**Independent Test**: quickstart step 4

- [ ] T029 [US4] (ROOM) **Needs Q3.** Widget tests in `mobile/test/widget/sessions/room/next_assignment_step_test.dart`: opens after a completed turn of a current student; "Not now"; the rest saved with one tap; a failed save keeps the choices and the grade
- [ ] T030 [US4] (ROOM) **Needs Q3.** `mobile/lib/features/sessions/presentation/room/next_assignment_step.dart`, with the editor of T016 and `DockButtons` (depends on T020, T029)
- [ ] T031 [US4] (ROOM) **Needs Q3.** Open and close the step in `queue/queue_manager_panel.dart` and `session_room_screen.dart` under `mobile/lib/features/sessions/presentation/` (depends on T026, T030)
- [ ] T032 [US4] (ROOM) **Needs Q3.** Add the step to `mobile/integration_test/teacher_round_journey_test.dart` and `wave2_sessions_visual_test.dart` (depends on T031)

---

## Phase 7: User Story 5 - The student finds it from the grade (Priority: P2)

**Goal**: The assignment shows under the grade
**Independent Test**: quickstart step 6, with a turn completed through the existing API

- [ ] T033 [US5] (NOW) **Needs Q2.** Widget tests in `mobile/test/widget/progress/recitation_detail_screen_test.dart`: the assignment of the recitation's circle only; nothing when there is none; the staff view of a recitation is unchanged
- [ ] T034 [US5] (NOW) **Needs Q2.** Show `NextAssignmentCard` in `mobile/lib/features/progress/presentation/recitation_detail_screen.dart` (depends on T015, T033)

---

## Phase 8: Finish

- [ ] T035 (ROOM) **Needs Q5.** Rename the revision rounds in `mobile/lib/features/sessions/presentation/session_ui_labels.dart` and the tests that read them
- [ ] T036 [P] (ROOM) Remove "not built yet" for F-021 in `JOURNEY.md`, `ROLES.md`, `FEATURES.md`, and `PRD.md` under `docs/management/product/`, and in their copies under `docs/management/arabic/`; update `TASK_TRACKER.md`
- [ ] T037 (ROOM) All gates in `AGENTS.md`, unfiltered; walk through `specs/021-next-assignment/quickstart.md` on one emulator beside the sample; record what was skipped
- [ ] T038 (ROOM) Independent review with architect, Go, Flutter, UX, and security roles, recorded in `specs/021-next-assignment/evidence/`. Karim reviews access and erasure (T007, T010) himself, or names the review that replaces his

---

## Dependencies & Execution Order

```text
T001 ─ T002 ┬ phase 2 ─ US1 ┬ US2 ─┬ US3 (ROOM) ─ US4 (ROOM, Q3) ─ phase 8
     └ T003 │               └ US5 (Q2)
```

- **Can start after T001, without the room**: T002 to T020. Also T021 (Q4), T033 and T034 (Q2).
- **Wait for the room merge**: T022 to T032, and T035 to T038.
- If the room is late, phases 1 to 4 and 7 are a useful pull request by themselves. Run T037 and T038 for that part then, and again for the rest.

### Parallel Opportunities

- After T005: T008, T009, and T012. After T013: T015 and T016 in different files.
- US3: T022 and T023.

```text
US1: "Contract tests in next_assignments_contract_test.go" + "Access tests in next_assignments_access_test.go"
US3: "Grading panel tests" + "Student's turn test"
```

## Coverage

| Requirement | Tasks |
|---|---|
| FR-001, FR-003 | T009, T010, T011, T014, T016 |
| FR-002 | T004, T005, T008, T010 |
| FR-004 | T022, T029, T031 |
| FR-005 | T029 to T032 |
| FR-006 | T018, T019, T021 |
| FR-007 | T018, T019, T020, T030 |
| FR-008 | T023, T024, T026, T027 |
| FR-009 | T022, T024, T025, T026, T028 |
| FR-010 | T009, T014, T015 |
| FR-011 | T033, T034 |
| FR-012 | T009, T010, T038 |
| FR-013 | T009 |
| FR-014 | T004 to T007 |
| FR-015 | T010, T011 (current parts for staff) |
| FR-016 | T014, T022, T028, T029, T032, T037 |
| SC-001, SC-002 | T029 to T031 |
| SC-003 | T022, T026, T028 |
| SC-004 | T009 |
| SC-005 | T009 |
| SC-006 | T004, T006 |
| SC-007 | Observed in the closed trial; no build work |
| Q5, documents | T035, T036 (no FR of their own) |

## Implementation Strategy

1. T001 to T017: setting and seeing. Stop and check.
2. T018 to T021, T033, and T034: it keeps itself up to date and is found from the grade.
3. After the room merges: US3, then US4, then phase 8.
