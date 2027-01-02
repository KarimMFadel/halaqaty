# Tasks: Home Dashboard

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md), [data-model.md](data-model.md), [contract](contracts/home.md), [quickstart.md](quickstart.md)
**Tests**: Required by constitution VI. Write them first and see them fail.

**[M]** is the phone app and **[W]** the web app. A story is done only when both are done.
Paths starting with `home/` are `mobile/lib/features/home/` for [M] and
`frontend/src/features/home/` for [W].

## Phase 1: Approval and contract

- [X] T001 Record Karim's approval and his answers to Q1 to Q4 in `spec.md`, correct the rules in `data-model.md` where an answer differs, and record them in `docs/management/product/MVP_DECISION_REGISTER.md` and `docs/management/arabic/DECISIONS_AR.md`
- [X] T002 Add `getMyHome` and its schemas from `contracts/home.md` to `docs/contracts/openapi.yaml`, all inner properties written out; `make api-lint` passes; run `npm run api:types` in `frontend/`
- [X] T003 [P] Write the shared answers in `docs/contracts/examples/home/`, one for each state of the approved sample with its numbers: student normal, weak grade, quiet, live; staff normal, quiet, live; both roles on each side and after a weak grade; new account. Add the script that writes `mobile/test/helpers/home_examples.dart` and its up-to-date check (depends on T002)
- [X] T004 [P] Write `docs/engineering/design/HOME_COPY.md` from the sample: every sentence in Arabic and English with its plural forms, and the differences the spec lists

---

## Phase 2: Foundational (server)

**Purpose**: One correct answer that both apps draw

- [X] T005 [P] Contract test in `backend/tests/contract/home_contract_test.go`: `200` for a student, staff, both, and nobody's circle; `401`; `no-store`; T003's files match the schema (depends on T002, T003)
- [X] T006 [P] Tests, then `between` and `Upcoming` in `backend/internal/scheduling/calendar_service.go`: next month, a moved, cancelled and stopped occurrence, a one-off, a session earlier today, an archived circle, the person's excuse, across a clock change; `Month` answers as before
- [X] T007 Measure trial queries before building on them: 10 circles of 30 students with 500 recitations each, circle by circle and as one query over the allowed circles. Record the numbers and the choice in `research.md` 4
- [X] T008 [P] Table tests in `backend/internal/progress/home_rules_test.go`: same passage (equal, shifted, half, a page in a Juz', across Surahs, not chained), a weak passage cleared by the whole Surah, weak, improved, improved then fell or became weak, fell but not weak, ungraded between two graded, proof keeping its weak grade after three better ones, milestone and its order, completes, revision groups at 7, 14, 21, 29 and 30 days, steady run
- [X] T009 [P] Integration tests in `backend/tests/integration/home_progress_test.go`: each fact of `data-model.md`, both sides of every limit, including a Surah completed 7 days ago, deferred and approved assessments, a new student without recitations, a student who left and joined again, excused sessions, six weekly sessions, and a circle without sessions
- [X] T010 Rules and reads in `backend/internal/progress/home_rules.go`, `home.go` and `home_queries.go` (depends on T007, T008, T009)
- [X] T011 [P] Integration tests, then queries, for active sessions, pending requests, pending excuses and unread notices, in `backend/internal/sessions/`, `rbac/`, `attendance/`, `notifications/` and `chat/`. Excuses: a cancelled, stopped and past session, and the person's own. Messages: read, deleted, blocked, sent before joining, a left or archived circle, an erased sender
- [X] T012 Integration tests in `backend/tests/integration/home_access_test.go` for SC-006: every role, former staff, a supervisor without assessments, two circles with different roles, an archived circle, a left student, a closed and an erased person
- [X] T013 `backend/internal/home/` (`types.go`, `service.go`, `handler.go`) with unit tests of the composition and of one failing reader (depends on T006, T010, T011)
- [X] T014 Routes in `backend/internal/api/routes.go` and `backend/cmd/api/routes.go`, wiring in `main.go`; T005 and T012 pass (depends on T013)
- [X] T015 Measure the finished answer with the data of T007: within 500 ms (depends on T014)
- [X] T016 `$clean-code-guard` and `$test-guard` on the server change
- [X] T017 Server gates: unit, contract, integration, `make coverage`, lint, format, `make api-lint`, `make secrets`
- [X] T018 Independent review of the server change, with the access part named

**Checkpoint**: The answer is right for every role before any screen is drawn

---

## Phase 3: User Story 1 - What is next (Priority: P1) 🎯 MVP

**Independent Test**: quickstart steps 1 to 3, 5 and 12

- [X] T019 [P] [US1] [M] Tests in `mobile/test/features/home/home_provider_test.dart`: reading T003's files, reload triggers, a live session that ends without a notice, one reload in 10 seconds after a burst and none lost, an answer given on a pushed page seen on return within 5 seconds, old data kept after a failure, and the next session unchanged after Calendar moves (finding 9)
- [X] T020 [P] [US1] [W] Tests in `home/home.test.tsx`: the same cases
- [X] T021 [US1] [M] `home/domain/`, `home/data/`, `home/application/home_provider.dart` (depends on T019)
- [X] T022 [US1] [W] `home/queries.ts`, `home/routes.tsx` and `frontend/src/app/routes.tsx` (depends on T020)
- [X] T023 [US1] [M] Widget tests in `mobile/test/widget/home/`, then `HomeScreen`, `SessionBlock`, the countdown, loading and error; delete `mobile/lib/app/home_screen.dart`. States: upcoming, due, live, none, excuse, no assignment. In the same change, move every test that knew the old Home: `mobile/test/widget_test.dart`, `mobile/test/app/missing_user_loader_test.dart`, `mobile/test/widget/wave5/cross_app_surfaces_audit_test.dart`, `mobile/integration_test/ux_visual_journey_test.dart`, `wave0_shell_visual_test.dart` and `mobile/tool/wave5_visual_capture_test.dart` (depends on T021)
- [X] T024 [US1] [W] The same states in `home/HomePage.tsx` and `home/cards/SessionBlock.tsx`, with the seven-day strip; delete `features/circles/HomePage.tsx` and `nextSession.ts` with its cases in `circles.test.ts` (depends on T022)
- [X] T025 [US1] [M] Lay out the three tallest states of the sample (weak grade in Arabic, both roles as student, both roles as teacher in English) with real status, bottom bar (80, not the sample's 65) and gesture insets at 390 by 844. If one does not fit, reduce spacing, then chart heights, never text or touch size, before the other cards are built

---

## Phase 4: User Story 2 - What waits for staff (Priority: P1)

**Independent Test**: quickstart steps 4, 7 and 8

- [X] T026 [US2] [M] Tests, then readiness, the waiting card and its menu: one entry, several, a supervisor, nothing waiting (depends on T023)
- [X] T027 [US2] [W] First `frontend/src/ui/Menu.tsx`: a trigger of any shape and items keyed by ID, with two equal names in `ui.test.tsx`; then the same card in `home/cards/` (depends on T024)

---

## Phase 5: User Story 3 - Progress and encouragement (Priority: P1)

**Independent Test**: quickstart steps 3 and 6

- [X] T028 [US3] [M] Tests for the choice of message and tiles (FR-011) for every combination, also with no, one and two of them; `?tab=map` in `progress_routes.dart` with its test; then the milestone, grades, revision, journey and proof (depends on T023)
- [X] T029 [US3] [W] The same cards in the sample's order, the care card first after a weak grade (depends on T024)

---

## Phase 6: User Story 4 - Who needs attention (Priority: P2)

**Independent Test**: quickstart step 9

- [X] T030 [US4] [M] Tests, then the last sessions, "Who needs you" and good news tiles (depends on T026)
- [X] T031 [US4] [W] Tests, then those cards with the Surah to watch (depends on T027)

---

## Phase 7: User Story 5 - Both roles, and a new person (Priority: P2)

**Independent Test**: quickstart steps 1, 10 and 11

- [X] T032 [US5] [M] Tests, then the switch, remembered for each account, with "Now" on the hidden side's button, and the start options with waiting invitations and requests (depends on T028, T030)
- [X] T033 [US5] [W] The same (depends on T029, T031)

---

## Phase 8: User Story 6 - What is new (Priority: P3)

- [X] T034 [US6] [W] Tests, then `home/cards/News.tsx`, using `destinationOf`, with members and the notification list where it has no page, marking only the opened notice read (depends on T033)
- [X] T035 [US6] [M] Check that the bell's number and list still cover what the web lists; no list on Home

---

## Phase 9: Both apps together

- [X] T036 [M] Journeys in `mobile/integration_test/home_flow_test.dart` for a student, a teacher and a new account
- [X] T037 [M] Visual suite in `mobile/integration_test/home_visual_test.dart` for every state of the sample
- [X] T038 [W] Pictures of the same states at 1280 and 390 wide
- [X] T039 No scrolling at 390 by 844 in every state (FR-009); nothing cut off at 360 by 640 with 130% text and at 320 dp with 200% text, both apps and languages
- [ ] T040 Screen reader names, order, one reading of the countdown, keyboard use on the web, targets and contrast in both themes (FR-023, FR-024). 2027-01-02: names and order from the phones' accessibility tree, targets, contrast and the web keyboard passed (`docs/engineering/development/phone-tests-2027-01-01/README.md`). With TalkBack on a phone, the countdown changed for over three minutes without interrupting. Left: a person moving through the page and staying on the session card
- [X] T041 Put the phone, the web and the sample side by side for every state, fix what differs, and compare the words with `HOME_COPY.md` (SC-005)
- [X] T042 Run `quickstart.md` on an emulator and in a browser; write down what was not tried on a real phone
- [X] T043 Karim's review of the access part, or the independent review he names instead, and an attack review of the whole change with each reviewer's percentage
- [X] T044 Gates of the changed apps: Flutter tests, analyze, format, the affected integration files; `npm run typecheck && npm run lint && npm test && npm run build`; the server gates again if it changed
- [X] T045 Documents: `$docs-guard` on the contract; remove the Home row from `docs/management/product/TASK_TRACKER.md` and close finding 9 in `docs/engineering/audits/ARCHITECTURE-REVIEW-2026-12-25.md`; close the Home items in `docs/engineering/design/FUTURE_UI_FOLLOW_UPS.md`; `JOURNEY.md` S-02 and staff steps with `JOURNEY_AR.md`; the feature table of `frontend/README.md`; the status in `FEATURES.md` and `FEATURES_AR.md`

## Dependencies

- T001 blocks everything. T002 to T004, then Phase 2, then Phase 3.
- After Phase 3, stories 2 and 3 can go in parallel, and [M] beside [W] in every story: they share no file.
- Nothing is released before Phase 8 is done in both apps.

## Requirement coverage

| Requirements | Tasks |
|---|---|
| FR-001, FR-005, FR-007, FR-008 | T004, T026 to T034, T041 |
| FR-002, FR-015 | T005, T012, T013 |
| FR-003, FR-010 | T006, T019, T023, T024 |
| FR-004, FR-009 | T023 to T025, T039 |
| FR-006, FR-022 | T019, T020, T034 |
| FR-011 to FR-014 | T008 to T010, T028, T029 |
| FR-016 to FR-019 | T009 to T012, T026, T027, T030, T031 |
| FR-020, FR-021, FR-025 | T011, T012, T032 to T035 |
| FR-023, FR-024 | T040 |
| SC-001 | T042, and the trial: ask five people |
| SC-002 to SC-006 | T042, T041, T015, T041, T012 |
