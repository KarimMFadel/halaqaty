---
description: "Task list for the session summary and follow-up message"
---

# Tasks: Session Summary and Follow-up Message

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md), [data-model.md](data-model.md), [read contract](contracts/session-recitations.md), [message text](contracts/message-text.md), [quickstart.md](quickstart.md)
**Tests**: Required by constitution VI. Write them first and see them fail.

No code before T001. PR 117 (F-021, live-room part) must be on `main` before T003.

## Phase 1: Approval and contract

- [ ] T001 Record Karim's answers to K2 to K4 (K1 is recorded) and his approval of the texts and the sample in `specs/011-follow-up-message/spec.md`, `contracts/message-text.md`, `docs/management/product/MVP_DECISION_REGISTER.md`, and `docs/management/arabic/DECISIONS_AR.md`; correct the spec and these tasks where an answer differs
- [ ] T002 Add `listSessionRecitations` and `SessionRecitation` to `docs/contracts/openapi.yaml`; `make api-lint` passes (depends on T001)

---

## Phase 2: User Story 1 - See the session's summary (Priority: P1) 🎯 MVP

**Goal**: Staff see who recited, who did not, and the grades
**Independent Test**: quickstart steps 1, 2, 6, and 7

### Tests

- [ ] T003 [P] [US1] Contract tests in `backend/tests/contract/progress_staff_contract_test.go`: the shape, a bad ID, and each refused caller
- [ ] T004 [P] [US1] Integration tests in `backend/tests/integration/session_recitations_test.go`: teacher and supervisor; student, former staff, another circle's staff, and an archived circle refused; two turns in order; a turn without a grade; a corrected grade; skipped and opted-out turns absent; a session of another circle empty; a student who left kept; an erased person without a kept name left out
- [ ] T005 [P] [US1] Widget tests in `mobile/test/widget/attendance/attendance_screen_test.dart`: count and order of rows, two turns, no grade, nobody recited, no attendance record, attendance not ready, a failed read of turns never shown as "did not recite", correction as before, and a student's own view unchanged; both languages, dark, 320 dp, 200% text
- [ ] T006 [P] [US1] Request shape in `mobile/test/contract/openapi_requests_test.dart`

### Implementation

- [ ] T007 [US1] The read in `backend/internal/progress/reader.go`, `reader_queries.go`, and `types.go`, for current staff of an active circle only (depends on T004)
- [ ] T008 [US1] Handler in `backend/internal/progress/circle_handler.go`; path in `backend/internal/api/routes.go` and `backend/cmd/api/routes.go` (depends on T002, T003, T007)
- [ ] T009 [US1] Model in `mobile/lib/features/progress/domain/progress_models.dart`, call in `data/progress_api_client.dart`, provider in `application/progress_providers.dart` (depends on T002, T006)
- [ ] T010 [US1] The summary for staff in `mobile/lib/features/attendance/presentation/attendance_screen.dart` (depends on T005, T009)
- [ ] T011 [US1] The button's name for staff in `mobile/lib/features/sessions/presentation/room/room_layout.dart`, and the circle passed to the summary from `session_room_screen.dart` and the places that open it: `circle_sessions_section.dart`, `calendar_screen.dart`, `circle_retirement_screen.dart` (depends on T010)

**Checkpoint**: Useful by itself, without a message

---

## Phase 3: User Story 2 - Share a message about one student (Priority: P1)

**Goal**: A ready text, shared or copied from the phone
**Independent Test**: quickstart steps 3 and 4

### Tests

- [ ] T012 [P] [US2] Unit tests in `mobile/test/features/progress/follow_up_message_test.dart`: the whole text, in both languages, for every row of `contracts/message-text.md`; two turns; a test round; no grade; one Ayah; across Surahs; the assignment's `range` when there is a `rest`; a name in the other script; no direction marks or formatting signs; no stored note and no reason of an excuse or correction
- [ ] T013 [P] [US2] Widget tests in `mobile/test/widget/progress/follow_up_message_screen_test.dart`: Share calls the phone with exactly the text on screen; Copy; a failed share offers Copy; an empty text; the language choice changes the message only; the fixed notices; both languages, dark, 320 dp, 200% text
- [ ] T014 [P] [US2] Widget tests in `mobile/test/widget/attendance/attendance_screen_test.dart`: a message only for current students, none when assignments did not load, and marks that last only while the summary is open

### Implementation

- [ ] T015 [US2] `mobile/lib/features/progress/domain/follow_up_message.dart` (depends on T012)
- [ ] T016 [US2] `mobile/lib/features/progress/presentation/follow_up_message_screen.dart`, with the share call in one function (depends on T013, T015)
- [ ] T017 [US2] The message button and the marks in `attendance_screen.dart` (depends on T010, T014, T016)

---

## Phase 4: User Story 4 - The student knows (Priority: P1)

**Goal**: The fixed line on the circle page. Ships in the same version as story 2
**Independent Test**: quickstart step 8

- [ ] T018 [US4] Widget test in the circle page's existing test under `mobile/test/widget/`, then the line in `mobile/lib/features/circles/presentation/circle_detail_screen.dart`: shown to students of an active circle, not to staff, not when archived
- [ ] T019 [US4] The same statement in section 5 of `mobile/assets/legal/privacy_ar.md` and `privacy_en.md`, together with the first publication of the texts (F-001 T176), because a new version asks everyone to agree again (ADR-043) (depends on T001)

---

## Phase 5: User Story 3 - Change the message and add a note (Priority: P2)

**Goal**: Phrases, own words, and no lost work
**Independent Test**: quickstart step 5

- [ ] T020 [US3] Widget tests in `follow_up_message_screen_test.dart`: a phrase added and removed; the text changed; the questions before another language, "Original text", and leaving; no question after sharing or copying; the ready text when opened again
- [ ] T021 [US3] Phrases, "Original text", and the questions in `follow_up_message_screen.dart` (depends on T016, T020)

---

## Phase 6: Finish

- [ ] T022 Journey in `mobile/integration_test/session_summary_flow_test.dart` and pictures in `mobile/integration_test/wave2_sessions_visual_test.dart`, compared with the sample (depends on T011, T017, T018, T021)
- [ ] T023 [P] Documents: `JOURNEY.md` (T-17 step 5, T-18), `ROLES.md`, `FEATURES.md`, `PRD.md`, `TASK_TRACKER.md` under `docs/management/product/`, and their copies under `docs/management/arabic/` (depends on T022)
- [ ] T024 All gates in `AGENTS.md`, unfiltered; walk through `quickstart.md` on one emulator beside the sample; record what was skipped
- [ ] T025 [P] Store review with the store-compliance role: add the point to `docs/engineering/compliance/STORE_POLICY_REVIEW.md`, with the Data safety answer for the release form
- [ ] T026 On an Android phone: share to WhatsApp in both languages and read the result, with a name in each script, a range across Surahs, and two turns. The iPhone check waits with the other iPhone checks
- [ ] T027 Independent review with architect, Go, Flutter, UX, and security roles, recorded in `specs/011-follow-up-message/evidence/`. Karim reviews access (T007) himself, or names the review that replaces his

---

## Dependencies & Execution Order

```text
T001 ─ T002 ─ US1 ─ US2 ┬ US3 ─ phase 6
                        └ US4 (same version as US2)
```

- US1 can ship alone. US2 never ships without US4.
- One pull request is enough; the server part is about three files.

### Parallel Opportunities

```text
US1: T003 + T004 (server tests) beside T005 + T006 (app tests)
US2: T012 + T013
```

## Coverage

| Requirement | Tasks |
|---|---|
| FR-001 | T010, T011, T022 |
| FR-002, FR-003 | T004, T005, T007, T010 |
| FR-004 | T005, T010 |
| FR-005 | T003, T004, T007, T027 |
| FR-006 | T014, T017 |
| FR-007 to FR-010, FR-012, FR-017 | T012, T015, T026 |
| FR-011 | T012, T013, T016 |
| FR-013, FR-015 | T020, T021 |
| FR-014 | T013, T016, T026 |
| FR-016 | T013, T014, T020, T027 |
| FR-018 | T013, T016 |
| FR-019 | T018 |
| FR-020 | T019 |
| FR-021 | T005, T013, T022, T024 |
| SC-001, SC-002 | T022, T024 |
| SC-003 | T012 |
| SC-004 | T026 |
| SC-005 | T020, T027 |
| SC-006 | T003, T004 |
| SC-007 | Asked in the closed trial; no build work |

## Implementation Strategy

1. T001 to T011: the summary. Stop and check.
2. T012 to T019: the message and the student's line, together.
3. T020 and T021, then phase 6.
