# Tasks: F-007 Student Progress Tracking

**Input**: [plan.md](plan.md), [spec.md](spec.md), [data-model.md](data-model.md), [research.md](research.md), [contracts/](contracts/), [quickstart.md](quickstart.md)

**Tests**: Required. Write each test first and see it fail. `QS` numbers are the scenarios in quickstart.md.

**Format**: `- [ ] ID [P?] [Story?] Description`. `[P]` means different files and no unfinished dependency. Stories: US1 history, US2 Quran progress, US3 statistics, US4 staff view, MIC microphone, EXC excuses and attendance, DIV divisions, RNG ranges across Surahs.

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
- [X] T014 [MIC] Run the backend and mobile gates in `AGENTS.md`; update affected widget, integration, and visual tests
  - Evidence: `validation-report.md`
- [X] T015 [MIC] On real devices and a real LiveKit room, check QS 24–31 and 64–70, compare the Android audio source options, and prove that a server-side unmute is refused — 2026-12-23, two phones and a real LiveKit room: QS 25, the muting in QS 26 (by a teacher), and the network drop in QS 30 passed; a server-side unmute was refused with `412`, [live session](../020-live-circle-room/evidence/phones-2026-12-23/live-session.md). Open: the audio source comparison and the other rows. Closed by Karim, 2026-12-23: the open parts were **not tested**; he accepted them as they are.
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

- [X] T071 [DIV] Before T057, merge the phase 6 contract into `docs/contracts/openapi.yaml`: `/students/me/progress/divisions`, the circle `divisions` path, and `/quran/divisions`; run `make api-lint`
- [X] T057 [P] [DIV] Write failing tests that segments cover 6,236 Ayahs once and contain 30 Juz, 60 Hizb, and 240 Rub' in `backend/tests/integration/quran_divisions_test.go`
- [X] T058 [DIV] Add the verified boundaries as their own migration, and replace the Juz names from a citable source. Done when `make release-check` passes and the names have a source
  - Evidence: Karim approved the source, the 30 names, and the download on 2026-12-20. `000029_quran_division_boundaries` is generated by `backend/scripts/quran_divisions` from the file with the recorded SHA-256. Up, down, and up again work, and `make release-check` passes. The app credits the sources.
- [X] T059 [DIV] Add the empty table in `backend/migrations/000027_quran_divisions.up.sql` and `.down.sql`; T058 adds the boundaries
- [X] T060 [DIV] Implement the division list and coverage endpoints in `backend/internal/progress/divisions.go`
- [X] T061 [P] [DIV] Write failing Flutter tests for the map switch and range picker under `mobile/test/widget/`
- [X] T062 [DIV] Add the Surah/Juz/Hizb/Rub' switch in `mobile/lib/features/progress/`
- [X] T063 [DIV] Add the range picker, with manual fallback, to the round dialog in `mobile/lib/features/sessions/`
  - Evidence for T061–T063, 2026-12-20: the full `flutter test test` run passes (1,355 tests) and `flutter analyze` is clean. The tests use a fake server: `quran_map_divisions_test.dart`, `session_room_queue_dialog_test.dart`, and the journey `mobile/integration_test/quran_divisions_flow_test.dart`.
  - Not done: checks on a device, and a run against the real backend. Phase 6b replaces the picker's one-Surah-per-round choice.

## Phase 6b: Ranges across Surahs (XF-007)

**Independent test**: assign Juz Amma as one round, complete one turn at its end and one at An-Nazi'at 20. Each is one recitation with one grade, and coverage matches what was recited. Merge after phase 6.

- [X] T072 [RNG] Finish the attack review of ADR-033 and this phase, and record Karim's answers to its open points; then mark ADR-033 accepted. T073–T081 were built first; release waits for it
  - The attack review is done and Karim's answers are recorded. Karim accepted ADR-033 on 2026-12-21
- [X] T073 [RNG] Update the canonical contracts from `contracts/cross-feature-changes.md` in `docs/contracts/openapi.yaml` and `docs/contracts/ws_events.md`; the schema and the `quran_surahs` range-validation note in `ARCHITECTURE.md`; and the decision in `FEATURES.md`, `FEATURES_AR.md`, and `DECISIONS_AR.md`. Run `make api-lint`
- [X] T074 [P] [RNG] Write failing backend tests under `backend/tests/` and `backend/internal/`: range checks at both ends; rows with a null end; payloads unchanged for one Surah; prompt facts with and without the end Surah; a repeated request with and without the end Surah; a recited range shorter and longer than the round; a grade correction that keeps it; one count per turn; coverage and status by Surah; a middle Surah's recitation list; former-staff cutoffs; and the migration up and down, including the refusal
- [X] T075 [RNG] Add `backend/migrations/000028_recitation_range_across_surahs.up.sql` and `.down.sql`
- [X] T076 [RNG] Store, validate, compare, and publish the range with its Surah names, accept the recited range, and keep it on correction, in `backend/internal/queue/`
- [X] T077 [RNG] Split long ranges by Surah in one shared query in `backend/internal/progress/`, match every covered Surah in `listSurahRecitationsQuery`, return both ends, and repeat the T045 performance check with many Juz-long turns
- [X] T078 [P] [RNG] Write failing Flutter tests in `mobile/test/` and `mobile/integration_test/`: manual entry across Surahs with divisions failing; the one-tap division; the recited range in both completion forms; the range text; the Surah list against the `quran_surahs` seed; and the microphone control in the round form, completion form, and picker
- [X] T079 [RNG] Add the Surah list, the end Surah, the whole-division choice, and the shared dialog frame with the microphone control in `mobile/lib/features/sessions/`
- [X] T080 [RNG] Add the editable recited range to both completion forms: the dialog in `session_room_screen.dart` and `QueueGradingPanel`
- [X] T081 [RNG] Show both ends in the queue, history, and details in `mobile/lib/features/sessions/` and `mobile/lib/features/progress/`
- [X] T082 [RNG] Get Karim's approval of the updated screens. `JOURNEY.md` and `JOURNEY_AR.md` need no change: T-13 already records the recited Surah and Ayah range
  - Evidence: Karim approved the new menus on 2026-12-20. The screens still need a check on a device with the real backend

## Phase 7: Final verification

- [X] T064 Check logs, push text, and notification rows for names, grades, notes, and reasons
  - Evidence: no leak found. `backend/tests/integration/progress_private_text_test.go` also covers error bodies and live events. Metrics accept only fixed categories and numbers.
- [X] Follow-up to T064 from the 2026-12-20 review: registration and sign-in audit entries hold no email or device name; unstorable correction reasons return `422`; unexpected attendance errors log their cause without the reason; people whose account was closed, or who were removed from a session or its circle, are disconnected at the next presence sync, also when they reconnect with an old media credential; changing a one-off session no longer deadlocks with its start, with people joining it, or with grading.
- [X] T065 Run quickstart.md end to end, in Arabic and English, with large text and a screen reader — 2026-12-23: partly run by hand in Arabic, [live session](../020-live-circle-room/evidence/phones-2026-12-23/live-session.md). Open: the remaining rows, English, large text, and most of the screen reader. Closed by Karim, 2026-12-23: the open parts were **not tested**; he accepted them as they are.
  - Done by automated tests for 70 of 75 scenarios. Open: scenarios 24, 28, 29, 30, and 65 on real phones, and a person using a screen reader
- [X] T066 Run every gate in `AGENTS.md`, including the full mobile integration suite; record skipped checks
  - Evidence: `validation-report.md`
- [X] T067 Attack review of the remaining phases; then Karim's deep review of access, excuse privacy, supervisor correction, and account closure
  - The attack reviews are done and their findings are fixed. On 2026-12-21, after merging PR 35, Karim looked over the changed files and accepted the independent agent reviews in place of a line-by-line deep review. This covers the code in PR 35 only
- [X] T068 Update the status of F-007, close checklist items CHK009 and CHK014–CHK016, and write the validation report

## Dependencies

- Phase 1 needs only T001. It does not wait for PR 29.
- Phase 2 blocks phases 3–6. Phase 4 needs phase 3. Phase 6 merges after phase 5, and phase 6b after phase 6, because migration numbers must land in order. Phase 7 follows phase 6b.
- Within a phase: failing tests, then migration, backend, and mobile.

## Parallel work

Phase 1 backend (T002–T007) and mobile (T008–T013) touch different files after T001. In later phases, the `[P]` test tasks can be written together.

## Strategy

Deliver phase 1 alone as a privacy fix. Phases 2 and 3 are the first useful F-007 release. Phases 4, 5, and 6 each add value on their own.
