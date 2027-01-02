---
description: "Task list for the session summary and follow-up report"
---

# Tasks: Session Summary and Follow-up Report

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md), [data-model.md](data-model.md), [read contract](contracts/session-recitations.md), [report content](contracts/report-content.md), [quickstart.md](quickstart.md)
**Tests**: Required by constitution VI. Write them first and see them fail.

## Phase 1: Decisions and contract

- [X] T001 Record Karim's decisions of 2026-12-26 in `specs/011-follow-up-message/spec.md`, `docs/management/product/MVP_DECISION_REGISTER.md`, and `docs/management/arabic/DECISIONS_AR.md`; rewrite the specification and `docs/engineering/design/follow-up-message-sample.html` for the picture
- [X] T002 Add `listSessionRecitations` and `SessionRecitation` to `docs/contracts/openapi.yaml`; `make api-lint` passes (depends on T001)

---

## Phase 2: User Story 1 - See the session's summary (Priority: P1) 🎯 MVP

**Goal**: Staff see who recited, who did not, and the grades
**Independent Test**: quickstart steps 1, 2, 6, and 7

### Tests

- [X] T003 [P] [US1] Contract tests in `backend/tests/contract/session_recitations_contract_test.go`: the shape, a bad ID, and a refused caller
- [X] T004 [P] [US1] Integration tests in `backend/tests/integration/session_recitations_test.go`: teacher and supervisor; student, former staff, another circle's staff, a stranger, and an archived circle refused; two turns in order; a turn without a grade; a corrected grade; skipped and opted-out turns absent; a session of another circle, and one not ended, empty; a student who left kept; an erased person without a kept name left out
- [X] T005 [P] [US1] Widget tests in `mobile/test/widget/attendance/session_summary_test.dart`: count and order of rows, two turns, no grade, nobody recited, no attendance record, attendance not ready, deleted accounts, a failed read of turns never shown as "did not recite", and correction as before; both languages, dark, 320 dp, 200% text. A student's own view stays covered by `attendance_screen_test.dart`
- [X] T006 [P] [US1] Request shape in `mobile/test/contract/openapi_requests_test.dart`

### Implementation

- [X] T007 [US1] The read in `backend/internal/progress/`, for current staff of an active circle only (depends on T004)
- [X] T008 [US1] Handler in `backend/internal/progress/circle_handler.go`; path in `backend/internal/api/routes.go` and `backend/cmd/api/routes.go` (depends on T002, T003, T007)
- [X] T009 [US1] Model, call, and provider in `mobile/lib/features/progress/` (depends on T002, T006)
- [X] T010 [US1] The summary for staff in `mobile/lib/features/attendance/presentation/attendance_screen.dart` and `session_summary.dart` (depends on T005, T009)
- [X] T011 [US1] The button's name for staff in `mobile/lib/features/sessions/presentation/room/room_layout.dart`, and the circle passed to the summary from every place that opens an ended session (depends on T010)

**Checkpoint**: Useful by itself, without a report

---

## Phase 3: User Story 2 - Share a report about one student (Priority: P1)

**Goal**: A picture, seen first, then shared from the phone
**Independent Test**: quickstart steps 3, 4, and 11

### Tests

- [X] T012 [P] [US2] Tests of the picture in `mobile/test/widget/progress/session_report_card_test.dart`: every row of `contracts/report-content.md` in both languages; empty sections absent; the assignment's `range` when there is a `rest`; no stored note and no reason; the same size and pixels under dark mode, bold, and 200% text; long names, thirty turns, a long note, and ranges across Surahs not cut
- [X] T013 [P] [US2] Tests of the screen in `mobile/test/widget/progress/session_report_screen_test.dart`: Share hands over exactly the picture on screen; a failed share says so; the language changes the report only; the notice; nothing about age; the picture read by a screen reader and opened large; both languages, dark, 320 dp, 200% text
- [X] T014 [P] [US2] Tests in `session_summary_test.dart`: a report only for current students, none when assignments did not load, none while attendance is being saved or loaded or after that failed, and marks that last only while the summary is open
- [X] T015 [P] [US2] Tests of the temporary file: `mobile/test/features/progress/report_sharer_test.dart` for when it is cleared (after a share, at start, on coming back, at sign-out), and `mobile/android/app/src/test/kotlin/com/halaqaty/mobile/SharedReportsTest.kt` for the folder, the file's name, and the age

### Implementation

- [X] T016 [US2] `session_report.dart` and `session_report_card.dart` in `mobile/lib/features/progress/` (depends on T012)
- [X] T017 [US2] The share channel: `mobile/lib/features/progress/data/report_sharer.dart`, `SharedReports.kt`, `MainActivity.kt`, the manifest and path file, `AppDelegate.swift`, and the cleaner started in `mobile/lib/main.dart` (depends on T015)
- [X] T018 [US2] `mobile/lib/features/progress/presentation/session_report_screen.dart`, and the report button and marks in the summary (depends on T010, T013, T014, T016, T017)

---

## Phase 4: User Story 4 - The student knows (Priority: P1)

**Goal**: The fixed line on the circle page. Ships in the same version as story 2
**Independent Test**: quickstart step 8

- [X] T019 [US4] Test in `mobile/test/widget/circles/circle_detail_screen_test.dart`, then the line in `mobile/lib/features/circles/presentation/circle_detail_screen.dart`: shown to students of an active circle, not to staff, not when archived
- [X] T020 [US4] The same statement in section 5 of `mobile/assets/legal/privacy_ar.md` and `privacy_en.md`

---

## Phase 5: User Story 3 - Add the teacher's word (Priority: P2)

**Goal**: Phrases, own words, and no lost work
**Independent Test**: quickstart step 5

- [X] T021 [US3] Tests in `session_report_screen_test.dart`: a phrase added and removed; own words after the phrases; another language; the limit; the question before leaving, and none after sharing; nothing kept when opened again
- [X] T022 [US3] Phrases, own words, and the question in `session_report_screen.dart` (depends on T018, T021)

---

## Phase 6: Finish

- [X] T023 Journey in `mobile/integration_test/session_summary_flow_test.dart`; the attendance journeys and the visual suites follow the new screen (depends on T011, T018, T019, T022)
- [X] T024 [P] Documents: `JOURNEY.md` (T-07, T-17, T-18), `ROLES.md`, `FEATURES.md`, `TASK_TRACKER.md`, `PRD.md` if it names the feature, and their copies under `docs/management/arabic/` (depends on T022)
- [X] T025 All gates in `AGENTS.md`, unfiltered; walk through `quickstart.md` on one emulator beside the approved picture; record what was skipped
- [X] T026 [P] Store review with the store-compliance role: add the point to `docs/engineering/compliance/STORE_POLICY_REVIEW.md`, with the Data safety answer for the release form
- [X] T027 On a real Android phone: share to WhatsApp in both languages and read the picture. The iPhone check waits with the other iPhone checks. Done 2027-01-01 by Karim on an A52 (Android 14): shared in Arabic and English, both received pictures read and "very clear" (`docs/engineering/development/phone-tests-2027-01-01/README.md`)
- [X] T028 Independent review with architect, Go, Flutter, UX, and security roles, recorded in `specs/011-follow-up-message/evidence/`. Karim reviews access (T007) himself, or names the review that replaces his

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
US2: T012 + T013 + T015
```

## Coverage

| Requirement | Tasks |
|---|---|
| FR-001 | T010, T011, T023 |
| FR-002, FR-003 | T004, T005, T007, T010 |
| FR-004 | T005, T010 |
| FR-005 | T003, T004, T007, T028 |
| FR-006 | T014, T018 |
| FR-007 to FR-010, FR-012 | T012, T016 |
| FR-011 | T012, T013, T018 |
| FR-013, FR-015 | T021, T022 |
| FR-014 | T013, T017, T018, T025, T027 |
| FR-016 | T014, T015, T017, T025 |
| FR-017 | T012, T015, T016, T017 |
| FR-018 | T013, T018 |
| FR-019 | T019 |
| FR-020 | T020 |
| FR-021 | T005, T013, T018, T023, T025 |
| SC-001, SC-002 | T023, T025 |
| SC-003 | T012 |
| SC-004 | T027 |
| SC-005 | T015, T025, T028 |
| SC-006 | T003, T004 |
| SC-007 | Asked in the closed trial; no build work |

## Implementation Strategy

1. T001 to T011: the summary. Stop and check.
2. T012 to T020: the report and the student's line, together.
3. T021 and T022, then phase 6.
