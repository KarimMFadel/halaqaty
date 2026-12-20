# Tasks: F-007 Student Progress Tracking

**Input**: [plan.md](plan.md), [spec.md](spec.md), [data-model.md](data-model.md), [research.md](research.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: Required. Write each test first and see it fail. `QS` numbers are the scenarios in quickstart.md.

**Format**: `- [ ] ID [P?] [Story?] Description`. `[P]` means different files and no unfinished dependency. Stories: US1 history, US2 Quran progress, US3 statistics, US4 staff view, MIC microphone, EXC excuses and attendance, DIV divisions.

**Pull requests**: one per phase. Mark a task `[X]` only with current evidence.

## Phase 1: Microphone and request to speak (ships first)

**Goal**: Nobody is heard until they open their own microphone, and nobody else can open it (XF-005, XF-006).
**Independent test**: QS 24–31 and 64–70. Needs no other F-007 phase.

- [X] T001 [MIC] Update `docs/contracts/openapi.yaml`, `specs/005-live-sessions-livekit/contracts/live-sessions.openapi.yaml`, `docs/contracts/ws_events.md`, and the session routes in `docs/engineering/architecture/ARCHITECTURE.md`: remove unmute, add `requestParticipantToSpeak` and `session.speak_requested`
- [X] T002 [P] [MIC] Write failing adapter tests in `backend/internal/sessions/livekit/adapter_moderation_test.go`: mute-all continues after an error, a participant who has left counts as success, and no request ever sets `Muted: false`
- [X] T003 [P] [MIC] Write failing service tests for request to speak in `backend/internal/sessions/speak_request_test.go`: both manager roles, student, self, absent target, inactive session, and the 15-second limit across managers
- [X] T004 [P] [MIC] Write failing contract tests in `backend/tests/contract/live_sessions_moderation_contract_test.go`: the unmute route returns `404`, and speak-request returns each documented status
- [X] T005 [MIC] Remove `UnmuteParticipant` from the gateway interface, service, handler, adapter, routes, and every test fake
- [X] T006 [MIC] Make the adapter mute-only and continue through every participant in `backend/internal/sessions/livekit/adapter.go`
- [X] T007 [MIC] Implement request to speak in `backend/internal/sessions/speak_request.go`, its handler action and route, and the hub notifier in `backend/cmd/api/main.go`
- [X] T008 [P] [MIC] Write failing Flutter tests for the adapter, controller, banner, and room screen under `mobile/test/`
- [X] T009 [MIC] Publish nothing on connect, turn voice processing off, set 48 kbps, and expose microphone state through `mobile/lib/features/sessions/application/media_session.dart` and `data/livekit_media_session.dart`
- [X] T010 [MIC] Add permission state and Open settings through a platform channel in `mobile/android/` and `mobile/ios/`, plus the iOS microphone text in Arabic and English
- [X] T011 [MIC] Add the header microphone button, pending and failure states, and manager-mute announcement in `mobile/lib/features/sessions/`
- [X] T012 [MIC] Stop the microphone on Back, session end, and opening chat
- [X] T013 [MIC] Add the request-to-speak banner and the manager action, and remove the unmute client methods
- [ ] T014 [MIC] Run the backend and mobile gates in `AGENTS.md`; update affected widget, integration, and visual tests
- [ ] T015 [MIC] On real devices and a real LiveKit room, check QS 24–31 and 64–70, compare the Android audio source options, and prove that a server-side unmute is refused
- [X] T016 [MIC] Attack review of this phase; report each role's percentage to Karim

## Phase 2: Foundation (blocks phases 3–7)

- [X] T017 Confirm the F-003 grade-visibility branch (PR 29, migration `000024`) is merged
- [X] T018 Merge `contracts/progress.openapi.yaml` and the remaining cross-feature changes into `docs/contracts/openapi.yaml`, replacing the draft F-007 schemas; run `make api-lint`
  - Done here: only the paths whose draft F-007 schemas were replaced, with everything they use. T069, T070, and T071 merge the rest.
- [X] T019 [P] Update the schema and progress access sections of `docs/engineering/architecture/ARCHITECTURE.md`
- [X] T020 [P] Write failing integration tests for staff periods in `backend/tests/integration/progress_staff_periods_test.go`: insert, delete, role change, rejoin, lock wait, backfill evidence, and down-migration refusal
- [X] T021 Add `backend/migrations/000025_progress_history.up.sql` and `.down.sql`: staff periods, trigger, backfill, grade changes, assessments, read indexes
- [X] T022 [P] Write failing tests for grade history in `backend/internal/queue/turn_service_test.go`: both values, actor, time, unchanged resubmission (QS 11, 22)
- [X] T023 Write grade changes in the correction transaction of `backend/internal/queue/turn_service.go`
- [X] T024 [P] Write failing scope tests in `backend/internal/progress/scope_test.go` for every row of the access matrix
- [X] T025 Implement the scope resolver and its queries in `backend/internal/progress/scope.go` and `scope_queries.go`

**Checkpoint**: access is decided in one place and denied by default.

## Phase 3: US1 history and US2 Quran Map (P1)

**Independent test**: QS 1–3, 10, 12, 23, 40, 43, 50–53, 57, 58.

- [X] T026 [P] [US2] Write failing unit tests for range merging, coverage, status, and staleness in `backend/internal/progress/calculations_test.go`
- [X] T027 [P] [US1] Write failing contract and integration tests for the student history, map, Surah detail, and recitation endpoints under `backend/tests/`
- [X] T028 [US2] Implement the pure calculations in `backend/internal/progress/calculations.go`
- [X] T029 [US1] Implement student history, circle history, and single-recitation queries and handlers in `backend/internal/progress/`
- [X] T030 [US2] Implement the map and Surah detail queries and handlers in `backend/internal/progress/`
- [X] T031 [US1] Register routes in `backend/internal/api/` and `backend/cmd/api/`
- [X] T032 [US1] Write the UX and UI briefs for the progress screens and get Karim's visual approval
- [X] T033 [P] [US1] Write failing Flutter tests for My Progress, Surah detail, and Recitation detail under `mobile/test/widget/progress/`
- [X] T034 [US1] Build the API client, controllers, and history and log tabs in `mobile/lib/features/progress/`
- [X] T035 [US2] Build the Quran Map and Surah detail in `mobile/lib/features/progress/`
- [X] T036 [US1] Add the profile and home entries and one shared notification destination resolver for `mobile/lib/main.dart` and `notification_history_screen.dart`

## Phase 4: US3 statistics and US4 staff view (P2)

**Independent test**: QS 4–9, 13, 41, 42, 44, 45, 47, 48, 56, 60, 62, 63.

- [X] T069 [US4] Before T038, merge the phase 4 contract into `docs/contracts/openapi.yaml`: `/progress/former-circles`, and under `/circles/{circleId}/progress/{userId}`: `sessions`, `stats`, `surahs/{surahId}`, and its `assessments`; run `make api-lint`. The assessment POST requires its key: use the canonical `RequiredIdempotencyKey`, because the canonical `IdempotencyKey` is optional
- [X] T037 [P] [US3] Write failing unit tests for rates, buckets, time zones, date ranges, and the support count in `backend/internal/progress/statistics_test.go`
  - The support count is now computed in SQL; its tests are `TestCircleProgress_Support*` in `backend/tests/integration/progress_access_matrix_test.go`.
- [X] T038 [P] [US4] Write failing role-by-endpoint integration tests in `backend/tests/integration/progress_access_matrix_test.go`
- [X] T039 [US3] Implement statistics in `backend/internal/progress/statistics.go` and its queries
- [X] T040 [US4] Implement circle summary, insights, student view, and former circles in `backend/internal/progress/`
- [X] T041 [US4] Implement assessments with idempotency and role checks in `backend/internal/progress/assessments.go`
- [X] T042 [P] [US3] Write failing Flutter tests for statistics and staff screens under `mobile/test/widget/progress/`
- [X] T043 [US3] Build the statistics tab in `mobile/lib/features/progress/`
- [X] T044 [US4] Build Circle progress, Student progress, assessments, and Former circles, with entries from circle detail and profile
- [X] T045 [US4] Run `EXPLAIN ANALYZE` with 500 recitations and with 200 students for a year; record the results
  - Local PostgreSQL 16 in Docker, 2026-12-19, `ANALYZE` run first. One student with 500 recitations; three circles of 200 students, each with 156 sessions over a year (31,356 attendance rows in the measured one). Times are for the resolver plus the reader in Go over 10 runs, without HTTP. Target: 500 ms.
  - Student with 500 recitations, mean / worst: map 32 / 52 ms, sessions 29 / 38 ms, Surah detail 19 / 22 ms, statistics 17 / 21 ms, assessment 12 / 19 ms.
  - Circle summary in two runs, mean / worst: teacher 320 / 497 and 298 / 372 ms; former staff 331 / 372 and 407 / 642 ms; a circle where nobody ever recited 167 / 369 and 141 / 153 ms. Surah insights: at most 209 / 254 ms. Former circles: at most 1 / 3 ms.
  - A third run on a busy machine exceeded the target: every query took about twice as long or more, with summary means of 588 ms for a teacher, 1,032 ms for former staff, and 396 ms without recitations. The summary has little headroom at this size, so measure it again on the target server.
  - `EXPLAIN ANALYZE` of the summary query in the first two runs: 430 and 238 ms for a teacher, 687 and 347 ms for former staff.
  - The support count is computed in SQL, and only the last 30 days are loaded. Before that, a circle without recitations loaded its whole history and took 627 ms on average in review.

## Phase 5: Attendance correction and excuses (XF-001 to XF-004)

**Independent test**: QS 14–20, 32–39, 46, 49, 61.

- [X] T070 [EXC] Before T046, merge the phase 5 contract into `docs/contracts/openapi.yaml`: excuse paths and schemas, attendance `display_name` and supervisor correction, the calendar fields, and the two notification types; run `make api-lint`
- [X] T046 [P] [EXC] Write failing tests for supervisor correction, self-correction, and names in `backend/internal/attendance/`
- [X] T047 [P] [EXC] Write failing tests for every excuse transition, target, race, and deadlock retry in `backend/internal/attendance/excuse_test.go` and `backend/tests/integration/`
- [X] T048 [EXC] Add `backend/migrations/000026_attendance_excuses.up.sql` and `.down.sql`, including the account-closure trigger and notification checks
- [X] T049 [EXC] Allow supervisors, forbid self-correction, and return `display_name` in `backend/internal/attendance/`
- [X] T050 [EXC] Implement submit, edit, list, read, and decide in `backend/internal/attendance/excuse_service.go`, its repository, queries, and handler
- [X] T051 [EXC] Apply earlier approvals on the first finalization only in `backend/internal/attendance/`
- [X] T052 [EXC] Add both notification types, eligibility checks, and transaction wrapping in `backend/internal/notifications/` and `backend/cmd/api/main.go`
- [X] T053 [EXC] Add the caller's role, schedule identity, and excuse status to calendar items in `backend/internal/scheduling/`
  - Evidence for T046–T053, local PostgreSQL 16, 2026-12-20: unit, contract, and integration suites pass; `make coverage` reports 81.76%. Migration `000026` goes up, down, and up on an empty schema and on one with data.
  - The excuse tests are in `backend/tests/integration/attendance_excuses_*_test.go`. Each key access, state, and lock rule was broken once, and a test failed each time.
  - Excuse writes lock the circle before the session, as ADR-011 now requires for session start.
- [X] Follow-up to T050: retry account closure once when a deadlock (`40P01`) with an excuse, correction, or session start cancels it. Member removal and role changes need no retry since PR 34 weakened their user lock; `TestExcuseRace_WritesDoNotWaitForMembershipUserLocks` covers it.
  - Evidence: `backend/tests/integration/account_closure_deadlock_test.go` fails with `40P01` without the retry. Today only manager closure, whose route is not registered, can meet this deadlock; student closure never locks a circle.
- [ ] Release rule for T048: run `000026` before deploying this backend, because ending a session reads the excuse tables
- [X] T054 [P] [EXC] Write failing Flutter tests for the excuse form, review screen, calendar action, and named attendance rows under `mobile/test/widget/`
- [X] T055 [EXC] Build the excuse form and review screens in `mobile/lib/features/attendance/`, with calendar, circle, and notification entries
- [X] T056 [EXC] Open attendance correction to supervisors and show names and session dates in `mobile/lib/features/attendance/` and `mobile/lib/features/circles/`
  - Evidence for T054–T056, 2026-12-20: the full `flutter test test` run passes (1,354 tests) and `flutter analyze` is clean. The excuse tests are in `mobile/test/widget/attendance/`, and the fake-backed journey is `mobile/integration_test/excuse_flow_test.dart`.
  - The server refuses a reason without a visible character, and the app applies the same rule in `mobile/lib/features/attendance/domain/excuse_reason.dart`.
  - Not run: checks on a device or emulator, and the journey against a real backend. They belong to T065 and T066.

## Phase 6: Quran divisions (FR-013)

**Independent test**: QS 54, 55, and the division data check. Merge after phase 5.

- [ ] T071 [DIV] Before T057, merge the phase 6 contract into `docs/contracts/openapi.yaml`: `/students/me/progress/divisions`, the circle `divisions` path, and `/quran/divisions`; run `make api-lint`
- [ ] T057 [P] [DIV] Write failing tests that segments cover 6,236 Ayahs once and contain 30 Juz, 60 Hizb, and 240 Rub' in `backend/tests/integration/quran_divisions_test.go`
- [ ] T058 [DIV] Generate the segments from Tanzil metadata, check samples against a printed Medina Mushaf, and get Karim's review of the 30 Juz names
- [ ] T059 [DIV] Add `backend/migrations/000027_quran_divisions.up.sql` and `.down.sql`
- [ ] T060 [DIV] Implement the division list and coverage endpoints in `backend/internal/progress/divisions.go`
- [ ] T061 [P] [DIV] Write failing Flutter tests for the map switch and range picker under `mobile/test/widget/`
- [ ] T062 [DIV] Add the Surah/Juz/Hizb/Rub' switch in `mobile/lib/features/progress/`
- [ ] T063 [DIV] Add the range picker, with manual fallback, to the round dialog in `mobile/lib/features/sessions/`

## Phase 7: Final verification

- [X] T064 Check logs, push text, and notification rows for names, grades, notes, and reasons
  - Evidence: no leak found. `backend/tests/integration/progress_private_text_test.go` also covers error bodies and live events. Metrics accept only fixed categories and numbers.
- [ ] T065 Run quickstart.md end to end, in Arabic and English, with large text and a screen reader
- [ ] T066 Run every gate in `AGENTS.md`, including the full mobile integration suite; record skipped checks
- [ ] T067 Attack review of the remaining phases; then Karim's deep review of access, excuse privacy, supervisor correction, and account closure
- [ ] T068 Update the status of F-007, close checklist items CHK009 and CHK014–CHK016, and write the validation report

## Dependencies

- Phase 1 needs only T001. It does not wait for PR 29.
- Phase 2 blocks phases 3–6. Phase 4 needs phase 3. Phase 6 merges after phase 5, because migration numbers must land in order.
- Within a phase: failing tests, then migration, backend, and mobile.

## Parallel work

Phase 1 backend (T002–T007) and mobile (T008–T013) touch different files after T001. In later phases, the `[P]` test tasks can be written together.

## Strategy

Deliver phase 1 alone as a privacy fix. Phases 2 and 3 are the first useful F-007 release. Phases 4, 5, and 6 each add value on their own.
