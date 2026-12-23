# Tasks: Circle Management

## 2026-11-22 Teacher-consent security remediation

These new tasks are separate from the completed historical F-002 tasks below.
Reconciled 2026-12-19 against `main`: PR 26 (`182a289`) implemented the
remediation, and direct teacher assignment is no longer permitted. T080-T084 are
complete. T079 and T085 were finished on 2026-12-22 (see the evidence below). Still open:
none. T086 closed on 2026-12-23 (see below).

- [X] T079 [US0] Amend ADR-010 and `docs/engineering/architecture/ARCHITECTURE.md` with the durable named-invitation schema, lifecycle and transaction constraints; align feature and canonical OpenAPI through the Spec-Kit workflow.
- [X] T080 [US0] Add paired migration and integration tests for pending uniqueness, replacement, rollback and existing-data preservation.
- [X] T081 [US1] Remove direct teacher assignment at creation; create the creator as teacher and test compatibility/error behavior.
- [X] T082 [US4] Implement recipient-bound send, pending list, replacement, manager revocation and single-use acceptance with atomic authority, archive, capacity and membership rechecks; cover authorization and concurrency races.
- [X] T083 [US4] Require accepted invitation for promotion to teacher; preserve self-change and final-teacher safeguards and test creator handoff by another manager.
- [X] T084 [US4] Connect the approved F-008 invitation notification handoff at the committed send transition, preserving rollback and replacement semantics.
- [X] T085 [US1] Implement accessible Arabic-first and RTL-aware invitation, acceptance, revocation, role and creation flows with Flutter unit, widget and integration tests.
- [X] T086 [US0] Complete contract, fresh/upgrade/rollback migration, Go and Flutter gates, project guards, Spec-Kit cross-artifact analysis and Karim's manual RBAC/security review.

**2026-12-23 evidence for T086:** Gates for T079 and T085 were recorded with PR 61 (`a68a6d5`): Go unit, contract and integration, lint, gofmt, Spectral, gitleaks and 1890 Flutter tests with analyze and format clean. A cross-artifact analysis of T079–T085 (spec, plan, data model, both OpenAPI files, ADR-010, ARCHITECTURE, migration `000022`, handlers and the app) found no critical or high issues and 100% requirement and task coverage. Its four document findings are fixed in this change: the stale data-model and plan wording, the missing 403 `ERR_FORBIDDEN` case for accepting in both OpenAPI files, and "Revoke" in ARCHITECTURE. Spectral reports 0 errors on both files, and the Go contract suite passes. Karim's review is replaced by the independent agent reviews (Karim, 2026-12-22 and 2026-12-23; PR 61 attack review by three reviewers, no Must-fix). Not run: the invitation journey on an emulator or Linux xvfb (CI runs the Linux suite). Left as a follow-up: the inbox shows one generic message for every failed accept (`circle_invitation_inbox_screen.dart:120-127`).

**Input**: Design documents from `/specs/002-circle-management/`  
**Prerequisites**: `spec.md`, `checklists/requirements.md`, `plan.md`, `research.md`, `data-model.md`, `contracts/circle-management.openapi.yaml`, `quickstart.md`  
**Branch**: `002-circle-management`

**Tests**: Go unit, contract, integration, migration, security/response-safety, rate-limit tests, and Flutter widget/integration tests are required.  
**MVP scope**: **US1–US5**. F-002 is approved P0; all five stories are required for the MVP feature. No P3 stories are defined.  
**Execution rule**: `[P]` means the task has no incomplete dependency and no shared-file conflict with another task in its phase.

## Phase 0: Canonical Alignment Gate

**Purpose**: Resolve the checklist findings before implementation.

- [X] T001 [US0] Amend F-002 retirement wording and prohibit hard deletion in `docs/management/product/FEATURES.md`.
- [X] T002 [US0] Amend T-05 public/private circle behavior and invite-link wording in `docs/management/product/JOURNEY.md`.
- [X] T003 [US0] Record the circle-retirement decision and required amendment in `docs/engineering/architecture/adr/ADR-011-circle-retirement.md` and `docs/management/product/MVP_DECISION_REGISTER.md`.
- [X] T004 [US0] Align circle gender values `male|female|mixed|unspecified` with default `unspecified` across `docs/management/product/FEATURES.md`, `docs/engineering/architecture/ARCHITECTURE.md`, `docs/contracts/openapi.yaml`, and `specs/002-circle-management/contracts/circle-management.openapi.yaml`, without coupling them to teacher gender.
- [X] T005 [US0] Merge public discovery/direct join, redacted public summaries, invite refresh, 8-character invite-code validation, and archive-only deletion semantics into `docs/contracts/openapi.yaml`.
- [X] T006 [US0] Create and accept the audit persistence decision in `docs/engineering/architecture/adr/ADR-012-audit-logging-persistence.md`, then run the documentation checklist and OpenAPI lint for all Phase 0 files.

**Checkpoint**: T001–T006 must pass before implementation tasks begin.

---

## Phase 1: Shared Foundation and Database

**Purpose**: Add the smallest shared circle foundation required by all MVP stories.

- [X] T007 [P] [US0] Add the next paired PostgreSQL migration for F-002 circle fields, defaults, constraints, and indexes in `backend/migrations/000015_circle_management.up.sql` and `backend/migrations/000015_circle_management.down.sql`.
- [X] T008 [P] [US0] Add migration integration coverage for fresh apply, upgrade from `000014`, rollback, rerun safety, preserved rows, and no hard-delete objects in `backend/tests/integration/circle_management_migration_test.go`.
- [X] T009 [P] [US0] Define circle domain models and API DTOs in `backend/internal/rbac/models.go` (existing circle ownership package).
- [X] T010 [P] [US0] Define circle error codes and validation mappings using centralized constants in `backend/internal/platform/httpconst/error_codes.go` and `error_messages.go`.
- [X] T011 [US0] Define package-level SQL statements for circles, memberships, discovery, joins, invite refresh, roles, members, and archive in the existing circle ownership package `backend/internal/rbac/queries.go`.
- [X] T012 [US0] Implement circle repository methods using the SQL statements in the existing circle ownership package `backend/internal/rbac/repository.go`.
- [X] T013 [US0] Implement transactional circle policies, row locking, membership limits, capacity checks, final-teacher protection, and archive guards in the existing circle ownership package `backend/internal/rbac/service.go`.
- [X] T014 [P] [US0] Add circle audit-event names and payload builders in `backend/internal/platform/logging/audit_logger.go`.
- [X] T015 [P] [US0] Add shared circle response-safety tests proving private/member data and invite codes are omitted from public discovery in `backend/tests/contract/circle_response_safety_contract_test.go`.

---

## Phase 2: User Story 1 — Create a Circle (Priority: P1) 🎯 MVP

**Goal**: Create a circle with settings, initial memberships, and an 8-character invite link.

**Independent test**: An authenticated user creates valid and invalid circles; verify atomic persistence, role fallback/assignment, validation, code format, and response safety.

### Tests for User Story 1

- [X] T016 [P] [US1] Add contract tests for valid circle creation, response shape, 100/500/1000-character limits, capacity 2..200/default 50, privacy, language, all four circle-gender values, omitted-gender default `unspecified`, invalid-value rejection, and invite link in `backend/tests/contract/circle_create_contract_test.go` and `backend/tests/contract/circle_create_extended_contract_test.go`.
- [X] T017 [P] [US1] Add contract tests for teacher assignment, optional backup supervisor, creator-teacher fallback, duplicate/unknown/overlapping assignees, and standard validation errors in `backend/tests/contract/circle_create_contract_test.go`.
- [X] T018 [P] [US1] Add unit tests for invite-code generation, exact 8-character format, successful uniqueness retry, and collision exhaustion in `backend/internal/rbac/service_test.go` and `backend/internal/rbac/invite_test.go`.
- [X] T019 [P] [US1] Add integration tests for atomic circle creation and initial membership persistence in `backend/tests/integration/circle_creation_test.go`.
- [X] T020 [P] [US1] Add security tests for unauthenticated creation, invalid Firebase/session credentials, and rate-limited repeated creation in `backend/tests/contract/circle_create_security_contract_test.go`.
- [X] T021 [P] [US1] Add Flutter widget tests for create-circle validation, Arabic RTL rendering, localized gender/settings fields, user selection, stale-success clearing, and server field-error mapping in `mobile/test/widget/circles/create_circle_screen_test.dart`.

### Implementation for User Story 1

- [X] T022 [US1] Implement create-circle repository transaction and initial membership assignment in `backend/internal/rbac/repository.go`.
- [X] T023 [US1] Implement create-circle service validation, OQ-036 role fallback, capacity defaults, invite generation, and audit event in `backend/internal/rbac/service.go`.
- [X] T024 [US1] Implement create-circle and authenticated registered-user-search handlers with standard error responses in `backend/internal/rbac/handler.go`.
- [X] T025 [US1] Add `POST /api/v1/circles` and `GET /api/v1/users/search` route constants and wire auth/session/rate-limit middleware, validation, handlers, and services in `backend/cmd/api/routes.go` and `backend/cmd/api/router.go`.
- [X] T026 [US1] Implement circle API client and request/response models in `mobile/lib/features/circles/data/circle_api_client.dart`.
- [X] T027 [US1] Implement Riverpod create-circle controller/provider in `mobile/lib/features/circles/application/create_circle_controller.dart`.
- [X] T028 [US1] Implement Arabic-first RTL create-circle screen and accessible validation states in `mobile/lib/features/circles/presentation/create_circle_screen.dart`.

**Checkpoint**: US1 creates a usable circle and is independently testable.

---

## Phase 3: User Story 2 — Discover and Join a Circle (Priority: P1) 🎯 MVP

**Goal**: Support public discovery/join and invite-link joining with capacity and membership safeguards.

**Independent test**: Discover/join a public circle and join a public/private circle by invite; verify all invalid and limit cases.

### Tests for User Story 2

- [X] T029 [P] [US2] Add contract tests for public discovery pagination/filtering and redacted public summaries in `backend/tests/contract/circle_discovery_contract_test.go`.
- [X] T030 [P] [US2] Add contract tests for public direct join and invite-code join in `backend/tests/contract/circle_join_contract_test.go`.
- [X] T031 [P] [US2] Add integration tests for duplicate membership, full circle, archived circle, sixth-circle limit, public/private behavior, and atomic join under concurrent requests in `backend/tests/integration/circle_join_test.go`.
- [X] T032 [P] [US2] Add security/rate-limit tests for unauthenticated discovery/join, invalid credentials, repeated join attempts, and response-safety of public results in `backend/tests/contract/circle_join_security_contract_test.go`.
- [X] T033 [P] [US2] Add Flutter widget tests for discovery cards, public/private visibility, join confirmation, invite-link errors, full/archive states, and RTL layouts in `mobile/test/widget/circles/discover_join_screen_test.dart`.
- [X] T034 [US2] Add Flutter integration test for public discovery, public join, private invite join, duplicate join, and sixth-circle rejection in `mobile/integration_test/circle_join_flow_test.dart`.

### Implementation for User Story 2

- [X] T035 [US2] Implement public discovery and authorized public-summary queries in `backend/internal/rbac/queries.go` and `backend/internal/rbac/repository.go`.
- [X] T036 [US2] Implement public direct join and invite-code join transactions, capacity checks, five-circle limit, archived checks, and audit events in `backend/internal/rbac/service.go`.
- [X] T037 [US2] Add discovery/join handlers and standard `400/401/404/409` responses in `backend/internal/rbac/handler.go`.
- [X] T038 [US2] Add discovery/direct-join/invite-join route constants and router wiring in `backend/cmd/api/routes.go` and `backend/cmd/api/router.go`.
- [X] T039 [US2] Implement Riverpod circle-list/discovery/join providers in `mobile/lib/features/circles/application/circle_discovery_controller.dart`.
- [X] T040 [US2] Implement public discovery, join confirmation, invite-link entry, and error/read-only states in `mobile/lib/features/circles/presentation/circle_discovery_screen.dart` and `mobile/lib/features/circles/presentation/circle_join_screen.dart`.

**Checkpoint**: US2 is independently testable with public and invite-based joining.

---

## Phase 4: User Story 3 — View Circle and Members (Priority: P1) 🎯 MVP

**Goal**: Let active members read circle details and member roles while protecting private data.

**Independent test**: Read active, private, public, and archived circles as member/non-member/unauthenticated callers.

### Tests for User Story 3

- [X] T041 [P] [US3] Add contract tests for circle details, member list, archived read-only responses, and standard `401/403/404` responses in `backend/tests/contract/circle_read_members_contract_test.go`.
- [X] T042 [P] [US3] Add integration tests for member visibility, non-member denial, public-summary redaction, archived history retention, and no mutation after archive in `backend/tests/integration/circle_read_archive_test.go`.
- [X] T043 [P] [US3] Add response-safety tests for private member data, invite code exposure, and archived-history visibility in `backend/tests/contract/circle_read_response_safety_test.go`.
- [X] T044 [P] [US3] Add Flutter widget tests for member list roles, loading/error states, archived read-only controls, and RTL accessibility in `mobile/test/widget/circles/circle_members_screen_test.dart`.

### Implementation for User Story 3

- [X] T045 [US3] Implement authorized circle-detail and member-list repository queries in `backend/internal/rbac/queries.go` and `backend/internal/rbac/repository.go`.
- [X] T046 [US3] Implement read authorization and archived read-only service behavior in `backend/internal/rbac/service.go`.
- [X] T047 [US3] Implement circle-detail/member handlers and route wiring in `backend/internal/rbac/handler.go` and `backend/cmd/api/router.go`.
- [X] T048 [US3] Implement Riverpod circle-detail/member providers in `mobile/lib/features/circles/application/circle_detail_controller.dart`.
- [X] T049 [US3] Implement circle detail/member screens with role labels, safe public fields, archived history, and RTL support in `mobile/lib/features/circles/presentation/circle_detail_screen.dart` and `mobile/lib/features/circles/presentation/circle_members_screen.dart`.

**Checkpoint**: US3 provides the authenticated member read experience and closes the read/data-exposure boundary.

---

## Phase 5: User Story 4 — Manage Circle Roles and Invite Access (Priority: P2) 🎯 MVP

**Goal**: Provide safe manager role changes, member removal, invite sharing, and invite rotation.

**Independent test**: Exercise teacher/supervisor/student/non-member/self/final-teacher actions and concurrent invite refresh.

### Tests for User Story 4

- [X] T050 [P] [US4] Add contract tests for teacher/supervisor role changes, student/non-member denial, self-change denial, cross-circle denial, and final-teacher protection in `backend/tests/contract/circle_role_management_contract_test.go`.
- [X] T051 [P] [US4] Add contract tests for teacher-only member removal, supervisor/student/non-member denial, self/final-teacher protection, retained history, invite refresh, old-code invalidation, new-code response, and archived-circle denial in `backend/tests/contract/circle_invite_role_contract_test.go`.
- [X] T052 [P] [US4] Add integration race tests for concurrent role changes, concurrent invite refresh, final-teacher protection, and duplicate audit events in `backend/tests/integration/circle_role_invite_race_test.go`.
- [X] T053 [P] [US4] Add RBAC, response-safety, and rate-limit tests for role/invite mutation endpoints in `backend/tests/contract/circle_role_invite_security_contract_test.go`.
- [X] T054 [P] [US4] Add Flutter widget tests for manager-only controls, role confirmation, invite display/share/refresh, and denial states in `mobile/test/widget/circles/circle_management_controls_test.dart`.
- [X] T055 [US4] Add Flutter integration test for role management, invite sharing/refresh, and old-link rejection in `mobile/integration_test/circle_role_invite_flow_test.dart`.

### Implementation for User Story 4

- [X] T056 [US4] Implement transactional role-change/member-removal service and audit events in `backend/internal/rbac/service.go`.
- [X] T057 [US4] Implement transactional invite refresh and invite-link response mapping in `backend/internal/rbac/service.go` and `backend/internal/rbac/repository.go`.
- [X] T058 [US4] Implement role/member/invite handlers with RBAC and standard error responses in `backend/internal/rbac/handler.go`.
- [X] T059 [US4] Add role/member/invite route constants and middleware wiring in `backend/cmd/api/routes.go` and `backend/cmd/api/router.go`.
- [X] T060 [US4] Implement Riverpod role/member/invite controllers in `mobile/lib/features/circles/application/circle_management_controller.dart`.
- [X] T061 [US4] Implement role-management controls, invite sharing/refresh, and accessible confirmation/error UI in `mobile/lib/features/circles/presentation/circle_management_screen.dart`.

**Checkpoint**: US4 preserves the per-circle role invariants and invite integrity under concurrent mutation.

---

## Phase 6: User Story 5 — Retire a Circle (Priority: P2) 🎯 MVP

**Goal**: Retire circles through archive/soft state only; preserve all history and prohibit hard deletion.

**Independent test**: Teacher archives a circle, reads retained history, verifies new activity is blocked, and verifies no hard-delete route/query exists.

### Tests for User Story 5

- [X] T062 [P] [US5] Add contract tests for teacher-only archive, non-teacher denial, idempotent archive, archived reads, and archive-only `DELETE /circles/{circleId}` in `backend/tests/contract/circle_retirement_contract_test.go`.
- [X] T063 [P] [US5] Add integration tests for history retention, blocked joins/settings/member changes after archive, and archive audit events in `backend/tests/integration/circle_retirement_test.go`.
- [X] T064 [P] [US5] Add archive response-safety and database-retention tests verifying `DELETE /circles/{circleId}` returns an empty `204`, retains the circle and memberships, and PostgreSQL rejects physical deletion through the `circle_members` foreign key in `backend/tests/contract/circle_retirement_contract_test.go` and `backend/tests/integration/circle_management_migration_test.go`.
- [X] T065 [P] [US5] Add Flutter widget/integration tests for archive confirmation, archived read-only state, and hidden mutation controls in `mobile/test/widget/circles/circle_retirement_test.dart` and `mobile/integration_test/circle_retirement_flow_test.dart`.

### Implementation for User Story 5

- [X] T066 [US5] Implement archive/retirement transaction, idempotency, audit event, and mutation guards in `backend/internal/rbac/service.go` and `backend/internal/rbac/repository.go`.
- [X] T067 [US5] Implement archive handler and archive-only route semantics in `backend/internal/rbac/handler.go` and `backend/cmd/api/router.go`.
- [X] T068 [US5] Implement Riverpod retirement state and archive confirmation/read-only controls in `mobile/lib/features/circles/application/circle_retirement_controller.dart` and `mobile/lib/features/circles/presentation/circle_retirement_screen.dart`.

**Checkpoint**: US5 retires circles safely with no hard-delete path and preserved reporting history.

---

## Phase 7: Cross-Cutting Hardening and Verification

**Purpose**: Verify the full MVP feature and enforce project quality gates.

- [X] T069 [P] [US0] Add focused REST rate-limit and timeout integration coverage for circle reads/discovery and mutation endpoints in `backend/tests/integration/circle_rate_limit_policy_test.go`.
- [X] T070 [P] [US0] Add audit-log coverage for create, join, role change, member removal, invite refresh, and archive in `backend/tests/integration/circle_audit_test.go`.
- [X] T071 [P] [US0] Add contract coverage for backward-compatible existing circle operations and all standard error envelopes in `backend/tests/contract/circle_backward_compatibility_test.go`.
- [X] T072 [P] [US0] Add OpenAPI reference/operation/security validation for `docs/contracts/openapi.yaml` and `specs/002-circle-management/contracts/circle-management.openapi.yaml` in `backend/tests/contract/circle_openapi_contract_test.go`.
- [X] T073 [P] [US0] Add observability assertions for request IDs, structured circle mutation logs, latency, and rejection metrics in `backend/tests/integration/circle_observability_test.go`.
- [X] T074 [US0] Run `$clean-code-guard` on `backend/internal/rbac/` and `mobile/lib/features/circles/`; record findings in `specs/002-circle-management/validation-report.md`.
- [X] T075 [US0] Run `$test-guard` on changed Go/Dart tests; record findings in `specs/002-circle-management/validation-report.md`.
- [X] T076 [US0] Run `$docs-guard` on changed product, ADR, architecture, OpenAPI, and feature-contract files; record findings in `specs/002-circle-management/validation-report.md`.
- [X] T077 [US0] Run focused Go/Flutter suites and full applicable gates (`go test -short ./...`, `flutter test test`, formatters, analyzers, lint, Spectral, and gitleaks); record current output in `specs/002-circle-management/validation-report.md`.
- [X] T078 [US0] Send the completed MVP batch to Tech Lead review and preserve Karim's manual RBAC/data-retention review evidence in `specs/002-circle-management/validation-report.md`.

---

## Follow-up: no archive during an active session (identified 2026-12-19)

Karim approved on 2026-12-19 that a circle cannot be archived while it has an active session (register row "Archived circle behavior", rule 1). Refusing queue and grade changes after archiving is F-003 T112–T113. No schema change. Not in scope: manager account deletion, which archives owned circles through its own flow.

- [X] T087 [US5] (senior-golang-developer) Add red tests: archiving a circle with an active session returns 409 `ERR_CIRCLE_SESSION_ACTIVE` and changes nothing, while another circle, a repeated archive, and the 403/404 answers keep their behavior (`backend/tests/contract/circle_retirement_contract_test.go`, `backend/internal/rbac/service_test.go`, `backend/tests/integration/circle_archive_session_guard_test.go`); both orders of the archive/start race never leave an archived circle with an active session (same integration file). Verify: the refusal and race cases fail on the current code.
- [X] T088 [US5] (senior-golang-developer) Check for an active session in `ArchiveCircle` under the circle lock, and take the same lock first in session start (`backend/internal/rbac`, `backend/internal/sessions/session_repository.go`). Dep: T087. Verify: T087 green; session end is unchanged.
- [X] T089 [US5] (senior-flutter-mobile-engineer) Show "end the session first" in Arabic and English on the retirement screen for that code only, with a button to the active session, widget tests and `mobile/integration_test/circle_retirement_flow_test.dart`; update both OpenAPI files, `spec.md`, `data-model.md`, ADR-011 and the error table in `docs/contracts/README.md`. Dep: T088. Verify: Flutter tests, analyze and format pass; Spectral passes.
- [X] T090 (tech-lead) Run one independent attack review, with a percentage, of T087–T089 and F-003 T112–T113, then hand it to Karim for the mandatory RBAC review. Dep: T089. Verify: findings closed or reported and applicable gates recorded, with skipped environment-dependent runs named.

**2026-12-19 evidence for T087–T089 and F-003 T112–T113:** The refusal, replay and race cases failed before the change and pass after it. On commit `30827c1` with a disposable PostgreSQL 16 migrated through `000024`, the unfiltered Go unit, contract and integration suites passed (packages run serially), aggregate coverage is 81.3%, and `golangci-lint`, gofmt, Spectral (canonical file) and gitleaks are clean. All 952 Flutter unit and widget tests, analyze and format pass, and `circle_retirement_flow_test.dart` passes on the Linux runner. Not run: that flow on the Android emulator (Gradle could not open a loopback connection on this machine), the other Flutter integration files, and Go cases that skip without their chat-media prerequisites. One independent reviewer first returned NOT READY, 86%: queue changes holding the circle row deadlocked with role changes and session joins. The archive advisory lock (ADR-011) fixed it, and the re-review returned READY, 100% (7 of 7 requirements). T090 stays open for Karim's RBAC review.

Found in review and not changed here:
- Manager account deletion (route not registered) can archive a circle while someone else leads its session, and does not take the archive lock. It can also deadlock with a session start (review of 2026-12-19: 25 of 25 forced rounds, 24 of 25 before T091).

**2026-12-23 review substitution (T078, T090):** Karim accepted the independent agent reviews in place of his manual RBAC review for F-002 (2026-12-22: "مراجعة الإيجنتس تكفي بدل مراجعتي"; confirmed 2026-12-23: "اقفلهم بمراجعة الإيجنتس"). T078 rests on the second-pass Tech Lead review (approve-with-comments; RBAC, archive/data-retention and audit paths PASS, `validation-report.md`). T090 rests on the attack review of T087–T089 and F-003 T112–T113 (READY, 100% after the advisory-lock fix) and the follow-up review (READY, 93%). The substitution covers the review gate only; release and operational gates are unchanged.

## Follow-up: session start deadlock and archive role check (identified 2026-12-19)

- [X] T091 [US4] [US5] (senior-golang-developer) Stop session start (manual, scheduled, recurring) from deadlocking with membership and role changes by weakening the two user locks instead of retrying (`lockUserQuery` in `backend/internal/rbac/queries.go`, `lockActiveParticipantAccountQuery` in `backend/internal/sessions/session_queries.go`, ADR-011). Red tests first (`backend/tests/integration/session_start_membership_lock_test.go`, `backend/internal/scheduling/occurrence_start_integration_test.go`). Verify: start does not wait for a membership user lock, and admission still waits for account closure and refuses the closed account.
- [X] T092 [US5] (senior-golang-developer) Check the caller's role in `ArchiveCircle` before the archive lock and again under it (`backend/internal/rbac/service.go`). Verify: a refused caller takes no archive lock; 403 and 404 still come before 409.

**2026-12-19 evidence for T091–T092:** Start against role change failed with a deadlock in 74 of 80 forced rounds before the change and 0 of 80 after it. On a disposable PostgreSQL 16 migrated through `000024`, the Go unit, contract and integration suites passed on `8956dd2`: every package in one serial run except `cmd/api`, which did not compile after a merge and passed in a separate run once fixed. Aggregate coverage is 81.1%. `golangci-lint`, gofmt and gitleaks are clean, and the contract suite also passed on Linux. One independent attack review of the whole follow-up (with F-004 T097 and F-008 T069) returned READY, 93%. Not run: 10 chat-media cases without their prerequisites, the race detector, Flutter and Spectral. Karim's manual RBAC review is still open.

## Follow-up: plan-vs-code gaps and decisions (audit 2026-12-22)

- [X] T093 (senior-golang-developer) Raise the membership limit from 5 to 10 (`backend/internal/rbac/service.go`, the three `>= 5` checks) through one named constant. Write the tests first. (FR-008; Q-1)
- [X] T094 (senior-golang-developer) Set the default and maximum capacity to 30 (`backend/internal/rbac/service.go`), add a migration that lowers `max_capacity` above 30 to 30 without removing members, and update `docs/contracts/openapi.yaml`, `ARCHITECTURE.md` and the mobile capacity field. Write the tests first. (FR-002; Q-2)
- [X] T095 (senior-golang-developer, senior-flutter-mobile-engineer) Let every member leave a circle: add `POST /circles/{circleId}/leave` with the route in `routes.go`, keep recitation and attendance history, and refuse the circle's owner until the circle is transferred (accepted) or archived (OQ-006, Karim 2026-12-22); offer "archive the circle" in that case. Add the leave action in the circle screen with a confirmation. Update the contract and the three Flutter test layers. (OQ-067; Q-3; audit `ARCHITECTURE.md:1467`)
- [X] T096 (senior-flutter-mobile-engineer) Add an edit screen for circle details through the existing `PUT /circles/{id}` for active teachers and supervisors (`mobile/lib/features/circles/`). Verify in Arabic and English with widget tests. (Plan phase 3; audit G-15)
- [X] T097 (senior-flutter-mobile-engineer) Show "Share circle link" to every active member, not only teachers and supervisors. (OQ-070; FR-006)
- [X] T098 (architect) Write the ADR for join requests: the circle's open or approval setting, the request table, who accepts or declines, how the requester learns the result, and how requests end when the circle is archived or full. Get Karim's approval. (OQ-070)
- [X] T099 (senior-golang-developer, senior-flutter-mobile-engineer) Build join requests from the approved ADR: the circle setting in create and edit, the request on join from discovery or the link, the accept or decline list for teachers and supervisors, and the notification to the requester. Update the contracts and the three Flutter test layers. Dep: T098, T096. (OQ-070)
- [X] T100 (senior-golang-developer) When a member leaves a circle or is removed from it, disconnect them from any active session in that circle after the commit, as `disconnectDeparted` in `backend/internal/sessions/presence.go` does: clear their presence and end their media access instead of letting the token run up to an hour. rbac calls a small interface that sessions implements; rbac does not import sessions. Their queue entry stays (spec 003 CHK002). Found by the PR 41 security review (A3), 2026-12-22; needs a session touching `internal/sessions`.

**2026-12-22 evidence for T093–T097** (branch `002-circle-limits-leave-edit-share`): T093 `maxActiveMemberships = 10` covers join by code, public join, student add and invitation acceptance; T094 `defaultCircleCapacity = 30` with migration `000034_circle_capacity_thirty` (lowers larger capacities to 30, keeps every member, up-down-up tested); T095 `POST /circles/{circleId}/leave` keeps attendance, recitation and staff-period history; the owner gets `ERR_CIRCLE_OWNER_LEAVE` (409) and leaving never transfers ownership (OQ-006, Karim 2026-12-22; the app explains and offers archiving), and a non-owner teacher who would leave no active teacher gets `ERR_CIRCLE_LAST_TEACHER` (409); T096 `EditCircleScreen` for teachers through `PUT /circles/{id}`, checked in Arabic and English; T097 "Share circle link" for every active member. Passed: Go unit (`go test -short ./...`), the full contract suite, integration for `internal/rbac`, `internal/api`, `cmd/api` and `tests/integration` on a throwaway database, golangci-lint 2.12.2 (0 issues), gofmt, Spectral (no errors), gitleaks; Flutter `flutter test test` (1682 passed), `flutter analyze`, `dart format`. The new fake-backed journey `circle_membership_flow_test.dart` passed on the host only; the Linux xvfb run is left to CI and the `wave1_circles_visual_test.dart` `edit_form` capture was not run (needs the emulator). T096 says "teachers and supervisors", but `PUT /circles/{id}` and ROLES.md allow teachers only, so the screen is teacher-only. T098: ADR-039 accepted by Karim on 2026-12-22 (supervisors may switch the setting, a push per request, asking again after 24 hours); T099 builds it in a later PR.

**2026-12-22 evidence for T079, T085, T099, T100** (branch `002-join-approval`): T099 migration `000038_circle_join_requests` (up, down, up on a throwaway database), join requests in `backend/internal/rbac/join_request*.go`, `202` on both joins, staff list/accept/decline, the requester's list and withdraw, `ERR_JOIN_REQUEST_TOO_SOON`, supervisors may send only `join_policy` in `PUT /circles/{id}`, cancel on archive and account closure, erasure; app: approval switch on create, edit and the request list, "Ask to join", the waiting request under My circles, `CircleJoinRequestsScreen`, notice copy and destinations; widget tests, the approval journey in `circle_join_flow_test.dart`. T100 `sessions.Service.MemberDeparted` through `rbac.DepartureObserver`, after the commit of leave and remove. T079 invitation and join-request operations in `contracts/circle-management.openapi.yaml`, checked by the circle OpenAPI parity contract test. T085 `integration_test/circle_named_invitation_flow_test.dart` (send, revoke, accept). Passed: Go unit, the full contract suite, the full integration suite on a throwaway database (`internal/...`, `cmd/...`, `tests/integration`, `tests/performance`), golangci-lint 2.12.2 (0 issues), gofmt on staged files, Spectral (0 errors), gitleaks; Flutter `flutter test test` (1890 passed), `flutter analyze`, `dart format`. The fake-backed journeys ran on the host only (no emulator run; Linux xvfb left to CI); `wave1_circles_visual_test.dart` was not run. Attack review (backend/RBAC, Flutter/UX, store compliance): no Must-fix left open; Karim's documented substitute for the manual RBAC review.

Not in these tasks:
- The circle link opening the app (audit G-14) waits for the app name and the domain; see the register, 2026-12-22.
- The student membership record (audit G-17) waits until after the pilot; see `docs/management/product/AFTER_PILOT.md`.

## Dependencies and Execution Order

### Phase dependencies

- Phase 0 (T001–T006) blocks all implementation.
- Phase 1 (T007–T015) depends on Phase 0 and blocks all user stories.
- US1 (T016–T028) is the first P1 slice and provides circle creation/client foundations.
- US2 (T029–T040) depends on shared foundation and US1 API/client models.
- US3 (T041–T049) depends on shared foundation and authenticated circle data from US1/US2.
- US4 (T050–T061) depends on US1 role assignments, US2 memberships, and US3 member reads.
- US5 (T062–T068) depends on US3 reads and shared archive guards; it must complete before final MVP verification.
- Phase 7 (T069–T078) follows all MVP stories.

### Critical dependency chain

`T001–T006 → T007–T015 → T016–T028 → T029–T040 → T041–T049 → T050–T061 → T062–T068 → T069–T078`

### Parallel execution examples

- After Phase 0: T007, T008, T009, T010, T014, and T015 may run in parallel because they have disjoint files.
- Within US1 tests: T016–T021 may run in parallel; implementation starts after the relevant red tests exist.
- Within US2 tests: T029–T034 may run in parallel; backend implementation remains sequential where it shares `service.go` and `handler.go`.
- Within US4 tests: T050–T055 may run in parallel; role and invite implementation remains sequential in shared circle files.
- Within Phase 7: T069–T073 may run in parallel; guard execution and final verification remain sequential.

### MVP delivery strategy

1. Complete Phase 0 alignment and Phase 1 foundation.
2. Deliver P1 stories US1, US2, and US3 in order with their independent tests and checkpoints.
3. Deliver P2 governance US4 and P2 retirement US5; both remain in MVP scope because F-002 is P0 approved.
4. Complete Phase 7 hardening, Tech Lead review, and Karim's manual RBAC/data-retention review before implementation completion.
