# Tasks: Authentication, Roles, and User Profile

**Input**: Design documents from `/specs/001-auth-roles-profile/`  
**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/auth-roles-profile.openapi.yaml, quickstart.md

**Tests**: Go unit/integration/contract tests and Flutter widget/integration tests are required.  
**Organization**: Tasks are grouped by user story priority (P1 → P2 → P3). MVP scope is **US1**.

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Initialize feature scaffolding and contract baseline.

- [X] T001 Create backend feature scaffolding in `backend/cmd/api/router.go` and `backend/internal/{auth,profile,rbac,middleware,platform}/`
- [X] T002 Create mobile feature scaffolding in `mobile/lib/features/{auth,profile,admin}/` and `mobile/test/widget/{auth,profile}/`
- [X] T003 [P] Add backend dependencies for Firebase auth verification and profile/rbac modules in `backend/go.mod`
- [X] T004 [P] Add Flutter dependencies for Firebase auth and feature flows in `mobile/pubspec.yaml`
- [X] T005 [P] Merge feature OpenAPI paths/schemas into `docs/contracts/openapi.yaml`
- [X] T006 [P] Add feature-focused test commands in `backend/Makefile` and `mobile/Makefile`

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Build constitution-aligned auth/session/rbac/rate-limit foundations.

- [X] T007 Create schema migration for users/profiles/user_sessions/circle_members in `backend/migrations/000010_auth_roles_profile.up.sql`
- [X] T008 Create rollback migration for users/profiles/user_sessions/circle_members in `backend/migrations/000010_auth_roles_profile.down.sql`
- [X] T009 [P] Define auth/session/rate-limit/timeout configuration in `backend/internal/platform/config/auth_config.go`
- [X] T010 Implement Firebase token verification service in `backend/internal/auth/firebase_verifier.go`
- [X] T011 Implement backend session inactivity enforcement service in `backend/internal/auth/session_service.go`
- [X] T012 Implement backend logout session invalidation repository in `backend/internal/auth/session_repository.go`
- [X] T013 [P] Implement bearer authentication middleware in `backend/internal/middleware/auth_middleware.go`
  - [X] **Correction**: Resolve PostgreSQL UUID from Firebase UID and set it in `AuthPrincipal` to fix the `session.UserID` (UUID) vs `decoded.UID` (Firebase UID) mismatch.
- [X] T014 [P] Implement per-circle role authorization middleware using `circle_members` in `backend/internal/middleware/role_middleware.go`
  - [X] **Correction**: Pass local database User UUID (from `principal.UserID`) to `RoleForUserInCircle` instead of the Firebase UID string. Also added `RoleForUserInCircle` to `SessionRepository` and `getCircleMemberRoleQuery` to `session_queries.go`.
- [X] T015 [P] Implement audit logger for auth/profile/role-change events in `backend/internal/platform/logging/audit_logger.go`
- [X] T016 [P] Implement REST rate limits per IP and per user in `backend/internal/middleware/rate_limit_middleware.go`
  - [X] **Correction**: Implement periodic eviction/expiration of rate limiter counters to fix the unbounded map memory leak.
- [X] T017 [P] Implement WebSocket limits (max 3 connections/user, max 30 messages/min/user/circle) in `backend/internal/middleware/ws_rate_limit_middleware.go`
  - [X] **Correction**: Exposed `OpenConnection`/`CloseConnection` public methods for WebSocket handler lifecycle. `LimitUpgrade` now only checks capacity; handler is responsible for tracking the live connection.
- [X] T018 Wire authentication, authorization, validation, timeout, and rate-limit middleware in `backend/cmd/api/router.go`
- [X] T019 Bootstrap database connection pool, load configuration, wire dependencies, and start HTTP server in `backend/cmd/api/main.go`
  - ✅ **Blocker resolved**: System Go version is `go1.26.5`; `go.mod` requires Go 1.22. Ran `go mod tidy` to populate dependencies, then `go build -o bin/api ./cmd/api` succeeded. All `-short` tests pass (no tests yet in affected packages).

---

## Phase 3: Alignment After Completed Foundation

**Purpose**: Align the already-completed Phase 1/2 foundation with the clarified plan before implementing user stories.

- [X] T020 [P] Add alignment migration `backend/migrations/000011_auth_roles_profile_alignment.up.sql` for opaque UUID session IDs, non-null expiry, indexes, and `circle_members.circle_id` foreign-key validation where the parent `circles` table exists.
- [X] T021 [P] Add rollback migration `backend/migrations/000011_auth_roles_profile_alignment.down.sql` that reverses only objects introduced by `000011`.
- [X] T022 [P] Add repository queries for idempotent user provisioning, backend session lookup by `X-Halaqaty-Session-ID`, revocation checks, expiry checks, user ownership match, and activity touch in `backend/internal/auth/session_queries.go`.
- [X] T023 Update auth middleware so only `/auth/register` and `/auth/sessions` are Firebase-bearer-only; all other protected routes require bearer plus `X-Halaqaty-Session-ID`.
- [X] T024 Add standard error-code constants and validation-field mapping for missing, revoked, expired, inactive, and mismatched backend sessions in `backend/internal/platform/httpconst/` and auth/profile handlers.
- [X] T025 [P] Add audit event constants and payload builders for registration, session creation, logout, profile update, circle creation, and role changes in `backend/internal/platform/logging/audit_logger.go`.
- [X] T026 [P] Add request timeout, retry/idempotency, and request-ID behavior for safe auth/profile requests in `backend/internal/platform/http/server.go` and middleware wiring.
- [X] T027 [P] Add contract tests proving protected requests reject missing, revoked, expired, and user-mismatched session IDs alongside Firebase token validation in `backend/tests/contract/auth_session_contract_test.go`.
- [X] T028 [P] Add migration test coverage for `000010 -> 000011` and `000011` rollback in `backend/tests/integration/auth_roles_migration_test.go`.
- [X] T029 Validate OpenAPI operation IDs, `$ref` targets, dual-credential security, profile fields, and circle role schemas across `docs/contracts/openapi.yaml` and `specs/001-auth-roles-profile/contracts/auth-roles-profile.openapi.yaml`.
- [X] T030 Run Spec-Kit cross-artifact analysis for `spec.md`, `plan.md`, `data-model.md`, contracts, and this task list; record findings in `specs/001-auth-roles-profile/validation-report.md`.
- [X] T031 Run OpenAPI lint when Spectral is available; otherwise record the environment blocker and the manual schema-reference validation result in `specs/001-auth-roles-profile/validation-report.md`.
- [X] T032 Confirm Phase 3 checkpoint: dual-credential auth, additive migration, error envelope, audit events, and role lifecycle are testable before US1 implementation continues.

**Checkpoint**: Completed Phase 1/2 foundations are aligned with the clarified Firebase/session and circle-role plan.

---

## Phase 4: User Story 1 - Secure Account Access (Priority: P1) 🎯 MVP

**Goal**: Deliver secure registration/login/logout with Firebase identity and backend session enforcement.

**Independent Test**: Register/sign in through Firebase, create a backend session, access a protected route with both credentials, logout, and verify protected-route rejection until re-authentication.

### Tests for User Story 1

- [X] T033 [P] [US1] Add contract tests for `POST /auth/register` Firebase-bearer-only provisioning, idempotent replay, and duplicate-email `409` response in `backend/tests/contract/auth_register_contract_test.go`
- [X] T034 [P] [US1] Add contract tests for `POST /auth/sessions` Firebase-bearer-only session creation, invalid-Firebase-token `401`, and backend session response shape in `backend/tests/contract/auth_session_contract_test.go`
- [X] T035 [P] [US1] Add contract tests for `POST /auth/logout` current-session invalidation, missing session header `401`, and session-expired `401` response in `backend/tests/contract/auth_logout_contract_test.go`
- [X] T036 [P] [US1] Add unit tests for Firebase token verification success/failure paths in `backend/internal/auth/firebase_verifier_test.go`
- [X] T037 [P] [US1] Add unit tests for session inactivity expiration and logout invalidation in `backend/internal/auth/session_service_test.go`
- [X] T038 [US1] Add integration test for Firebase registration/sign-in -> backend-session creation -> protected route with bearer plus session -> logout flow in `backend/tests/integration/auth_flow_test.go`
- [X] T039 [P] [US1] Add response-safety tests asserting no plaintext password in responses in `backend/tests/contract/auth_response_safety_contract_test.go`
- [X] T040 [P] [US1] Add Flutter widget tests for register/login validation in `mobile/test/widget/auth/auth_forms_test.dart`
- [X] T041 [US1] Add Flutter integration test for register/login/logout journey in `mobile/integration_test/auth_journey_test.dart`

### Implementation for User Story 1

- [X] T042 [P] [US1] Implement auth request/response models in `backend/internal/auth/models.go`
- [X] T043 [US1] Implement auth application service for Firebase-backed register/session/logout, idempotent provisioning, and current-device session recording in `backend/internal/auth/service.go`
- [X] T044 [US1] Implement auth HTTP handlers in `backend/internal/auth/handler.go`
- [X] T045 [US1] Wire auth routes and validators in `backend/cmd/api/router.go`
- [X] T046 [P] [US1] Implement Flutter auth API client in `mobile/lib/features/auth/data/auth_api_client.dart`
- [X] T047 [US1] Implement Flutter auth controller, Firebase ID-token refresh, secure backend session-ID persistence, and `401` session clearing in `mobile/lib/features/auth/application/auth_controller.dart`
- [X] T048 [US1] Implement Flutter register/login/logout screens that call Firebase first, then backend register/session endpoints in `mobile/lib/features/auth/presentation/auth_screens.dart`

**Checkpoint**: US1 is independently functional and is the MVP scope.

---

## Phase 5: User Story 2 - Complete Basic Profile (Priority: P2)

**Goal**: Allow authenticated users to create/read/update profile with first-completion validation.

**Independent Test**: Login, read profile via `/auth/me`, update profile, and verify required fields (`full_name`, `country`) are enforced for first completion.

### Tests for User Story 2

- [X] T049 [P] [US2] Add contract tests for `GET /auth/me` and `PUT /auth/me` requiring bearer plus backend session in `backend/tests/contract/profile_me_contract_test.go`
- [X] T050 [P] [US2] Add contract tests for profile validation error envelope, field map, and error codes in `backend/tests/contract/profile_validation_contract_test.go`
- [X] T051 [P] [US2] Add unit tests for first-completion required `full_name` and ISO `country` rules in `backend/internal/profile/service_test.go`
- [X] T052 [US2] Add integration test for profile create/read/update flow in `backend/tests/integration/profile_flow_test.go`
- [X] T053 [P] [US2] Add Flutter widget tests for required profile fields and server error mapping in `mobile/test/widget/profile/profile_form_test.dart`
- [X] T054 [US2] Add Flutter integration test for login→profile view/edit flow in `mobile/integration_test/profile_flow_test.dart`

### Implementation for User Story 2

- [X] T055 [P] [US2] Implement profile repository and persistence mapping in `backend/internal/profile/repository.go`
- [X] T056 [US2] Implement profile service with completion validation for `full_name`/`country` and error-code mapping in `backend/internal/profile/service.go`
- [X] T057 [US2] Implement profile handlers for `GET /auth/me` and `PUT /auth/me` in `backend/internal/profile/handler.go`
- [X] T058 [US2] Wire authenticated profile routes in `backend/cmd/api/router.go`
- [X] T059 [P] [US2] Implement Flutter profile API client in `mobile/lib/features/profile/data/profile_api_client.dart`
- [X] T060 [US2] Implement Flutter profile controller in `mobile/lib/features/profile/application/profile_controller.dart`
- [X] T061 [US2] Implement Flutter profile screen for view/edit in `mobile/lib/features/profile/presentation/profile_screen.dart`

**Checkpoint**: US2 is independently functional and testable on top of auth.

---

## Phase 6: User Story 3 - Enforce Circle Role-Based Access (Priority: P3)

**Goal**: Enforce per-circle RBAC using `circle_members` for restricted actions.

**Independent Test**: Call circle role-management endpoint with supervisor/teacher/student/non-member users and verify authorized managers can update another member while self-changes and final-teacher removal fail.

### Tests for User Story 3

- [X] T062 [P] [US3] Add contract tests for `POST /circles` covering multiple teachers, optional backup supervisor, duplicate/unknown assignees, and creator-teacher fallback in `backend/tests/contract/circle_create_contract_test.go`
- [X] T063 [P] [US3] Add contract tests for `PUT /circles/{circleId}/members/{userId}/role`, including teacher/supervisor access, self-change rejection, cross-circle rejection, and final-teacher protection, in `backend/tests/contract/circle_assign_role_contract_test.go`
- [X] T064 [P] [US3] Add unit tests for per-circle role guard and final-teacher transactional policy in `backend/internal/rbac/service_test.go`
- [X] T065 [US3] Add integration test for circle creation roles, invitee student membership, supervisor/teacher/student/non-member access outcomes, and concurrent final-teacher protection in `backend/tests/integration/circle_role_access_test.go`
- [X] T066 [P] [US3] Add Flutter integration test for role-restricted UX behavior and manager-only role controls in `mobile/integration_test/role_access_test.dart`

### Implementation for User Story 3

- [X] T067 [P] [US3] Implement transactional circle creation service using `circle_members` for selected teachers, optional backup supervisor, creator fallback, and invitee-student membership in `backend/internal/rbac/service.go`
- [X] T068 [P] [US3] Implement circle role-assignment service using row locks, actor/target validation, self-change rejection, and final-teacher protection in `backend/internal/rbac/service.go`
- [X] T069 [US3] Implement circle creation and role-assignment handlers in `backend/internal/rbac/handler.go`
- [X] T070 [US3] Enforce supervisor/teacher route policy and session-aware protected routes in `backend/cmd/api/router.go`
- [X] T071 [US3] Implement Flutter role-gated navigation guard in `mobile/lib/features/auth/presentation/role_guard.dart`
- [X] T072 [US3] Implement Flutter circle creation and role-management API clients in `mobile/lib/features/admin/data/`

**Checkpoint**: US3 is independently functional with per-circle RBAC.

---

## Phase 7: Polish & Cross-Cutting Concerns

**Purpose**: Final hardening, observability, and measurable acceptance gates.

- [X] T073 [P] Align final API docs, error envelopes, explicit error codes, and security requirements in `docs/contracts/openapi.yaml` and `docs/contracts/README.md`
- [X] T074 [P] Add auth latency/rejection/session-expiry metrics instrumentation in `backend/internal/platform/metrics/auth_metrics.go`
- [X] T075 Add explicit login/session performance benchmark or load-test gate for SC-001 in `backend/tests/performance/auth_login_performance_test.go`
- [X] T076 Add explicit rate-limit integration tests for IP/user REST caps and WebSocket connection/message caps in `backend/tests/integration/rate_limit_policy_test.go`
- [X] T077 Harden idempotency/retry/timeout handling for auth/profile routes in `backend/internal/platform/http/server.go`
- [X] T078 Execute quickstart validation and record evidence in `specs/001-auth-roles-profile/validation-report.md`
- [X] T079 Add persistence-safety test asserting Go never receives, logs, stores, or returns plaintext passwords in `backend/tests/integration/password_storage_safety_test.go`
- [X] T080 Add coverage gate task for `backend/internal/` >=80% and record output in `specs/001-auth-roles-profile/validation-report.md` Evidence (2026-12-22): the gate is `make coverage` (`backend/Makefile`), which combines unit, contract and integration over `./internal/...` and fails below 80%; `validation-report.md` records 81.1% at the 2026-09-27 checkpoint.

---

## Dependencies & Execution Order

### Phase Dependencies

- Phase 1 (Setup) → required before Phase 2
- Phase 2 (Foundational) → required before Phase 3
- Phase 3 (Alignment) → blocks all user-story implementation
- Phase 4 (US1/P1) → MVP delivery target
- Phase 5 (US2/P2) → depends on Phase 3 and reuses US1 auth behavior
- Phase 6 (US3/P3) → depends on Phase 3 and reuses auth + per-circle role middleware
- Phase 7 (Polish) → after selected stories are complete

### User Story Dependencies

- **US1 (P1)**: starts after Phase 3; no dependency on US2/US3
- **US2 (P2)**: requires authenticated session behavior from US1
- **US3 (P3)**: requires authentication/token validation from US1 and per-circle middleware from Phase 3

### Critical Dependency Chain

`T007 -> T010 -> T013 -> T018 -> T023 -> T043 -> T044 -> T057 -> T058 -> T070 -> T075`

---

## Parallel Execution Examples

### US1 Parallel Block

Run in parallel: `T033`, `T034`, `T035`, `T036`, `T037`, `T039`, `T040`, `T042`, `T046`

### US2 Parallel Block

Run in parallel: `T049`, `T050`, `T051`, `T053`, `T055`, `T059`

### US3 Parallel Block

Run in parallel: `T062`, `T063`, `T064`, `T066`, `T067`, `T068`

---

## Implementation Strategy

### MVP First (US1 only)

1. Complete Phase 1 and Phase 2.
2. Complete Phase 3 alignment tasks and checkpoint.
3. Complete US1 tests and implementation tasks (T033–T048).
4. Validate US1 independent test and ship MVP.

### Incremental Delivery

1. Deliver US1 (MVP), then US2, then US3 in priority order.
2. After each story, run its contract/integration/mobile tests before proceeding.
3. Finish with Phase 7 hardening plus performance and rate-limit validation gates.

---

## Phase 8: Account-deletion amendment (student-only)

**Purpose**: Implement the approved US4/FR-014–FR-021 slice. Teacher/supervisor account closure remains blocked pending a later F-008-dependent amendment.

- [X] T081 [US4] Add paired `backend/migrations/000019_account_deletion_tombstone.up.sql` and `backend/migrations/000019_account_deletion_tombstone.down.sql` for `users.deleted_at`, `users.deleted_firebase_uid_hash`, and nullable Firebase UID/email; make down migration fail when tombstones exist; test a fresh-schema up/down cycle and preserve history foreign keys. Dep: none. Verify: migration tests prove active uniqueness, tombstone rollback refusal, and no historical-row cascade. Evidence (2026-09-26): `go test -tags=integration ./... -count=1` passed against PostgreSQL after adding the unique SHA-256 tombstone marker; the migration test verifies tombstone rollback refusal and retained-history foreign keys.
- [X] T082 [US4] Implement transactional student closure in `backend/internal/auth/` and serialize room admission in `backend/internal/sessions/session_repository.go`: reject active manager membership/owned circles or active participant records; tombstone the user, clear email, erase non-retained profile/device/session data, preserve display name/history. Dep: T081. Evidence (2026-09-26): `go test -tags=integration ./... -count=1` passed, including scrub rollback, active manager/current media rejection, departed-session eligibility, concurrent registration/session creation versus closure, post-cleanup re-registration denial, retained-history FKs, and tombstoned media admission rejection.
- [X] T083 [US4] Preserve verified Firebase `auth_time` in `backend/internal/auth/firebase_verifier.go` and enforce the five-minute non-future window in `backend/internal/auth/handler.go`; use Firebase Admin deletion only after closure commits and treat user-not-found as success. Dep: T082. Evidence (2026-09-26): unit tests cover exact five-minute boundary, stale/future/missing auth time, provider failure after committed closure, and completion only after Firebase removal; verifier test confirms Firebase revocation-aware SDK path.
- [X] T084 [US4] Add bounded retry of tombstones whose Firebase UID remains set in the existing backend worker lifecycle (`backend/cmd/api/main.go`); clear the UID only after confirmed Admin deletion and use revocation-aware Firebase verification for registration/session provisioning after UID scrubbing. Dep: T083. Evidence (2026-09-27): outage retries preserve the tombstone; concurrent reconciliation retries are safe; Firebase SDK `USER_NOT_FOUND` response clears the UID; registration/session creation fail closed on revocation-check outage; PostgreSQL integration coverage rejects deleted-account reprovision before and after Firebase UID cleanup. Retry scans use a bounded advancing cursor so later tombstones are not starved; pending transitions and retry failures log stage and failure class without identity or provider-error contents. Verified by `go test ./internal/auth ./internal/middleware -count=1`, `go test -tags=integration ./...`, `make coverage` (81.1% aggregate), and `go test ./internal/auth -run 'TestAccountDeletionService(RetainsTombstoneDuringRetryOutage|ConcurrentReconciliationIsIdempotent)' -count=100`.
- [X] T085 [US4] Reject tombstoned users in `backend/internal/middleware/`, `backend/internal/auth/`, `backend/internal/profile/`, and `backend/internal/rbac/`; prevent user-search/history projections from falling back to erased email/full name/Firebase UID. Dep: T082. Evidence (2026-09-26): active-user filters cover local identity/profile/registration, session creation and media admission; focused profile and RBAC integrations prove tombstones are absent from profile reads and user search; retained display name remains on history rows.
- [X] T086 [US4] Implement `DELETE /auth/me` in `backend/internal/auth/handler.go` and route it in `backend/internal/api/router.go` with 204 complete, 202 pending identity cleanup, 400 confirmation, 401 reauthentication, 409 ineligible manager/active-session, and 503 pre-closure failure outcomes; keep both OpenAPI contracts synchronized. Dep: T083. Evidence (2026-09-27): handler tests cover confirm/re-auth/success, tombstone replay maps to 401, and pre-closure failure maps to a stable 503; route wiring requires a valid backend session and revocation-aware Firebase token, with per-user rate limiting. Go contract suite and `make api-lint` pass.
- [X] T087 [US4] Add the mobile deletion flow in `mobile/lib/features/profile/presentation/profile_screen.dart`, `profile_controller.dart`, and `profile_api_client.dart` with Firebase reauthentication immediately before explicit confirmation, a truthful pending/completed outcome, and local credential clearing after closure. Dep: T086. Verify: widget tests in `mobile/test/widget/profile/` cover cancel, stale reauth, pending, complete, conflicts, and credential clearing in Arabic RTL and LTR. Evidence (2026-09-27): full `flutter test test` passed 538 tests; `flutter analyze` and `dart format --set-exit-if-changed .` passed. Focused deletion widget coverage verifies cancel, stale reauth, Arabic pending, English completed/LTR, conflicts, destructive styling, and a real-router outcome visible through logout navigation. The API sends the backend session ID; missing token/session shows an error, and the controller returns the committed outcome before UI-triggered logout.
- [X] T088 [US4] Add backend integration coverage for deletion persistence, historical access, auth races, active-session blocking, and Firebase cleanup failure/retry. Dep: T081–T086. Evidence (2026-09-26): migration, auth/session, profile, RBAC integration packages and full Go contract suite passed with PostgreSQL; Firebase outage and retry behavior covered by service unit tests.
- [X] T089 [US4] Add the mobile end-to-end deletion journey using a configured Firebase/backend fixture and run required Flutter gates on Android. Dep: T087. Verify: device result includes the eligibility and pending-cleanup outcomes; missing live credentials/device leaves the task open. Evidence (2026-09-27): a disposable Firebase/backend student completed the 204 deletion journey on `emulator-5554`, including visible completion and local sign-out. The full Android suite passed 36 tests with 5 fixture-dependent skips; the live pending-cleanup outcome remains unverified on device. Done 2026-12-23: since the 2026-12-20 closure amendment, `DELETE /auth/me` has one success outcome, 202 with an erase date, so the 204/202 split above no longer exists. On both phones (A52 Android 14, J7 Pro Android 9), `account_deletion_live_test` closed a new disposable Firebase student through a real backend, showed the date, signed out, and restored the account; `account_deletion_visual_test` (14 screens, including the refused close) also passed on both. The test removes its synthetic identity itself.
- [ ] T090 [US4] Run F-001 Go, database, OpenAPI, Flutter, security, and manual deletion-review gates; record exact results and limitations in `specs/001-auth-roles-profile/validation-report.md`. Dep: T081–T089. Verify: every applicable gate has fresh green evidence; Karim's required auth/deletion review is recorded before commit. Evidence (2026-09-27): Karim explicitly approved the security review and requested the commit; T089's live 202 pending-cleanup device outcome remains open.

---

# Account-closure amendment (2026-12-20)

**Input**: US4–US8, FR-014–FR-059, the 2026-12-20 sections of `plan.md`, `data-model.md`, and `quickstart.md`, and `contracts/account-closure.openapi.yaml`.

**Rules**

- Write each test task first and see it fail for the expected reason.
- Phases 9–13 ship in one release. Between phases the schema and the closure code do not match, so deploy nothing.
- Owner and staff closure stays refused with `409` until T140.
- "Contract" means both `docs/contracts/openapi.yaml` and `contracts/auth-roles-profile.openapi.yaml`.

## Phase 9: Approval and foundation

**Checkpoint**: The schema is upgraded, and no worker can erase a deactivated account.

- [X] T091 Get Karim's acceptance of ADR-035 and its constitution change. Then set ADR-035 to Accepted and amend the frozen rule in `.specify/memory/constitution.md`. **Blocks every task below.** Evidence (2026-12-20): Karim accepted both; constitution 1.5.0.
- [X] T092 Write UX and UI briefs for the closure, settle, restore, and transfer-request screens, the name question, the sign-up notice, and the "deleted user" label, in Arabic and English, and get Karim's approval. Save them in `specs/001-auth-roles-profile/evidence/`. Blocks T106, T111, T121, T122, T141, T143, T144. Written 2026-12-20: [brief](evidence/account-closure-ux-ui-brief.md) and [sample](evidence/account-closure-screens.html). Evidence (2026-12-20): Karim approved the screens.
- [X] T093 Write migration tests in `backend/migrations/`: fresh schema, upgrade with old closed accounts, the four allowed states, the excuse trigger, message, note, reason, and transfer constraints, the dropped digest, and refusal of the down migration (CQ23). Evidence (2026-12-20): eight `TestAccountClosureMigration*` tests in `backend/tests/integration/account_closure_migration_test.go`, beside the other migration tests, pass on PostgreSQL.
- [X] T094 Add the next free migration pair in `backend/migrations/` as specified in `data-model.md`. Do not edit `000026_attendance_excuses.up.sql`. Dep: T091, T093. Evidence (2026-12-20): migration `000030`; `migrate` ran all migrations up, `000030` down, and up again on an empty database.
- [X] T095 [P] Update the schema in `docs/engineering/architecture/ARCHITECTURE.md`. Dep: T094. Evidence (2026-12-20): diagram, `users` table, closure section, and excuse trigger updated; unbuilt behavior is marked.
- [X] T096 Test that the worker never selects a deactivated or waiting account. Then change `listPendingFirebaseDeletionsQuery` in `backend/internal/auth/session_queries.go` to use `erased_at`, and remove `deleted_firebase_uid_hash` from the registration and closure queries. Dep: T094. (FR-048, FR-058) The UID is now cleared only when Firebase answers "not found". Evidence (2026-12-20): `TestSessionRepository_FirebaseCleanupTouchesOnlyErasedAccounts` and the service tests failed before the change and pass after it. Unit, contract, integration, and performance suites pass; coverage 82.34%. Karim's review is still needed.
- [X] T097 [P] Add the new error codes and messages to `backend/internal/platform/httpconst/`. Evidence (2026-12-20): three codes and messages added; build and lint pass.

## Phase 10: US4 and US5 — Delete or deactivate (P1, P2)

**Independent test**: CQ1–CQ5 pass for a student.

- [X] T098 [P] [US4] [US5] Write contract tests for `DELETE /auth/me`, `POST /auth/me/deactivation`, and `GET /auth/me/closure` in `backend/tests/contract/account_closure_contract_test.go` (CQ1, CQ2, CQ24). Evidence (2026-12-20): `tests/contract/account_closure_contract_test.go` passes.
- [X] T099 [P] [US4] [US5] Write integration tests in `backend/internal/auth/`: access ends, data is unchanged, the date is exact, a repeat does not move it, and live presence blocks closure (CQ1, CQ3). Evidence (2026-12-20): `internal/auth/account_closure_integration_test.go` passes on PostgreSQL.
- [X] T100 [P] [US4] Write visibility tests for member lists, search, rosters, queues, reminders, notifications, private messages, and capacity in `backend/tests/integration/closed_account_visibility_test.go` (CQ4). Evidence (2026-12-20): `closed_account_visibility_test.go`, plus tests beside the chat, queue, and reminder code.
- [X] T101 [US4] [US5] Replace `CloseStudentAccount` with the closing transaction in `backend/internal/auth/session_repository.go`, for accounts with no staff role or owned circle. Dep: T096, T099. (FR-014–FR-019, FR-021, FR-023) Evidence (2026-12-20): `CloseAccount` in `internal/auth/account_closure.go`. Karim's review is still needed.
- [X] T102 [US4] [US5] Add the handlers in `backend/internal/auth/handler.go` and routes in `backend/internal/api/routes.go`. Merge these paths into the contract and run `make api-lint`. Dep: T097, T098, T101. Evidence (2026-12-20): three routes added, contract merged, Spectral reports no errors.
- [X] T103 [US4] Exclude closed accounts in `listCircleMembersQuery` (`backend/internal/rbac/queries.go`), the count in `backend/internal/rbac/service.go`, `snapshotStartRosterQuery` (`backend/internal/attendance/attendance_queries.go`), and any other gap T100 finds. Dep: T100. (FR-025–FR-027) Evidence (2026-12-20): member list, capacity, private messages, waiting turns, and queue, grade, and private-message notices. `snapshotStartRosterQuery` already left out closed accounts.
- [X] T104 [US4] [US5] Add account audit events in `backend/internal/platform/logging/audit_logger.go`, emitted after commit, with tests. Dep: T101. (FR-043) Evidence (2026-12-20): two events, emitted once after commit, with the user ID only.
- [X] T105 [P] [US4] [US5] Write widget tests in `mobile/test/widget/profile/`: separate choices, what is erased and kept, exact date, cancel, wrong password, each conflict, and wording that never claims early deletion. Evidence (2026-12-20): `mobile/test/widget/profile/account_closure_test.dart`, including 200% text at 320dp, Arabic and English, light and dark.
- [X] T106 [US4] [US5] Build the closure flow in `mobile/lib/features/profile/`, replacing the current deletion dialog. Dep: T092, T102, T105. (FR-020, FR-022, FR-024) Evidence (2026-12-20): choice, confirmation, and result screens. On `emulator-5554` (2026-12-20), the Arabic screenshots `account-closure-{entry,choice,delete,question}-rtl.png` were captured and reviewed, and `account_deletion_live_test.dart` deleted a new disposable Firebase student through a real backend: the account was closed with an erasure date and no sessions left, and the test removed the identity afterwards. Not yet checked: English, dark mode, and a real screen reader (T135).
- [X] T141 [US4] Write tests, then add the name question: detection and validation in `backend/internal/auth/`, and the screen in `mobile/lib/features/profile/` with no preselected answer (CQ28). Dep: T101, T102, T106. (FR-054) Evidence (2026-12-20): the server refuses a missing answer, and the screen selects none. The "Later" sentence waits for the support contact (T139).
- [X] T144 [US4] Write widget tests, then add the notice to registration in `mobile/lib/features/auth/presentation/auth_screens.dart` (CQ32). Dep: T092. (FR-059) Evidence (2026-12-20): shown above the Register button, with tests in Arabic and English.

**Phase 10 checks (2026-12-20)**: the tests were written after the code, so thirteen deliberate breakages were tried, and the tests caught each one. Two independent reviews found faults in the lost-connection messages, live chat delivery, waiting turns, and late notices; they were fixed and tested. Unit, contract, integration, and performance suites pass, coverage is 82.67%, and 1470 Flutter tests pass. Lint, format, and secret checks pass. Two device runs passed, listed under T106. The full device suite was not run.

## Phase 11: US6 — Return (P1)

**Independent test**: CQ6–CQ10 pass.

- [X] T107 [P] [US5] [US6] Write contract and integration tests for session creation and registration with each account state and token age (CQ6–CQ8, CQ10). Evidence (2026-12-20): `TestAccountReturnContract_*` in `backend/tests/contract/account_return_contract_test.go` and `TestStartSession_*`, `TestClosedAccountAnswer` in `backend/internal/auth/account_return_integration_test.go` (open, deactivated, waiting, date passed, erased, unknown; sign-ins before and after the closure). Written first; they failed before T109 and pass after it.
- [X] T108 [P] [US6] Write restore tests in `backend/internal/auth/` that compare every FR-032 item before and after, at day 29 and at the exact date (CQ9, CQ10). Evidence (2026-12-20): `TestCancelDeletion_OnDay29RestoresTheAccount` compares profile, messages, settings, excuse reasons, and memberships, and checks that a left circle, an archived circle, old sessions, and device tokens do not return; `TestCancelDeletion_Refusals` covers the exact date, after it, erased, old sign-in, open, and deactivated accounts, with nothing changed.
- [X] T109 [US5] [US6] Implement restore in `backend/internal/auth/session_repository.go` under one user-row lock. Dep: T101, T107, T108. (FR-028–FR-032) Evidence (2026-12-20): `StartSession` in `backend/internal/auth/account_return.go` (beside the repository) restores and inserts the session in one transaction under the Firebase UID lock and the user row lock; the restore clears `keep_name`. T107 and T108 pass on PostgreSQL.
- [X] T110 [US5] [US6] Change `POST /auth/sessions` and `POST /auth/register`, add `POST /auth/reactivation` with the sign-in rate limit, and wire them with the revocation-checked verifier in `backend/internal/api/router.go`. Merge these paths into the contract. Dep: T109. (FR-033) Evidence (2026-12-20): both routes use `RequireVerifiedFirebase` behind the per-IP limit; `TestAccountReturnContract_NeedsARevocationCheck` passes. `account.restore` is audited. Paths merged into `docs/contracts/openapi.yaml` and the feature contract; Spectral reports no errors.
- [X] T111 [US6] Write widget tests, then add the restore screen and the `403` handling in `mobile/lib/features/auth/`. Dep: T092, T110. Evidence (2026-12-20): controller tests (`account return` group in `test/features/auth/application/auth_controller_test.dart`), widget tests (`test/widget/auth/account_return_test.dart`), app routing tests in `test/widget_test.dart`, and an integration flow in `integration_test/auth_journey_test.dart` were written first and pass. On `emulator-5554`, `account_deletion_live_test.dart` deleted a new disposable Firebase account, signed in again, got the date, restored, and continued (server afterwards: one open account, one session; the account was removed). Screenshot: [account-return-rtl.png](evidence/screenshots/account-return-rtl.png). Offline is shown after a failed attempt; the app has no connectivity check before it.

## Phase 12: US7 — Settle circles (P1)

**Independent test**: CQ11–CQ18 pass with the owner route wired only in tests.

- [X] T112 [P] [US7] Write transfer contract and integration tests in `backend/tests/contract/ownership_transfer_contract_test.go` and `backend/internal/rbac/` (CQ11–CQ14). Evidence (2026-12-21): `TestOwnershipTransferContract_*` and `TestOwnershipTransfer_*` were written first, failed on the undefined types, and pass. They cover CQ11–CQ14.
- [X] T113 [US7] Extend `backend/tests/integration/account_closure_deadlock_test.go`. First reproduce today's deadlock between manager closure and session start. Then cover 100 runs each of closure against session start, membership change, acceptance, and a second owner (CQ18). (SC-010) Evidence (2026-12-21): on the old code the closure ran twice against a session start, an excuse decision, and an attendance correction, which is the deadlock. Now `TestAccountClosure_OwnerWaitsWithoutADeadlock` needs one attempt, and `TestAccountClosure_RacesLeaveNoMixedState` runs each of the four races 100 times without a hang or a mixed state. Two owners who are in each other's circles can still meet one deadlock, and the single retry resolves it. The restore and worker races of CQ18 belong to T125.
- [X] T114 [P] [US7] Write owner-closure tests in `backend/internal/auth/`: mixed transfer and archive, active session led by someone else, stale list, rollback at each step, and one notice per member (CQ15–CQ17). Evidence (2026-12-21): `TestOwnerClosure_*` and `TestClosureStatus_ShowsEachCircleWithItsRequest` in `owner_closure_integration_test.go` failed first, and pass. They cover CQ15–CQ17; `account_closure_contract_test.go` covers the missing archive list.
- [X] T115 [US7] Implement transfer requests in `backend/internal/rbac/`, with SQL in the package query file and an audit event for each ownership change. Dep: T094, T112. (FR-034–FR-038, FR-043) Evidence (2026-12-21): `ownership_transfer.go`, `ownership_transfer_repository.go`, and `queries.go` in `backend/internal/rbac/`. Every ownership change writes `circle.ownership_change`, also when an owner is demoted or removed.
- [X] T116 [US7] Add the transfer handlers and routes, and merge these paths into the contract. Dep: T115. Evidence (2026-12-21): `ownership_transfer_handler.go` and `backend/internal/api/routes.go`. The paths are in both OpenAPI files, and Spectral reports no error.
- [X] T117 [US7] Add both notification types in `backend/internal/notifications/` and `backend/internal/rbac/notification_projection.go`, with tests for generic text, quiet hours, and no opt-out. List them in `docs/contracts/ws_events.md` if it names notification types. Dep: T115. (FR-039) Evidence (2026-12-21): the notification type tests, `TestOwnershipTransfer_NoticesAreGeneric`, `TestOwnershipTransfer_NoticesRespectQuietHours` (both types), and `TestOwnershipTransfer_PushOnlyWhileTheRequestIsValid` pass, and `preferences_handler_test.go` refuses an opt-out. `ws_events.md` names no notification types, so it did not change.
- [X] T118 [US7] Extend the closing transaction to owners and staff, in the lock order of `plan.md`: archive advisory locks in circle ID order before user locks, active-session check, notices, archive, and one `circle.archive` audit event per circle. Dep: T101, T113, T114, T115. (FR-018, FR-040–FR-043) Evidence (2026-12-21): `CloseAccount` in `backend/internal/auth/session_repository.go`. The tests wire it with `EnableStaffClosure`; `main.go` does not call it, so owners and staff still get `409` until T140.
- [X] T119 [US7] Remove `CloseManagerAccount`, `supervisor_handoffs`, the `NOWAIT` recipient lock, and `ErrManagerClosureBusy`. Update the tests that used them. Dep: T118. Evidence (2026-12-21): removed with `DeleteManager` and their tests. The request field `supervisor_handoffs` is refused as unknown (`account_closure_contract_test.go`).
- [X] T120 [P] [US7] Write widget tests for the settle screen and the recipient's request screen in `mobile/test/widget/circles/`. Evidence (2026-12-21): `settle_circles_test.dart` and `ownership_request_test.dart` failed first because the screens did not exist, and pass, also at 320 dp with large text in both directions.
- [X] T121 [US7] Build the settle screen and connect it to the closure flow in `mobile/lib/features/circles/` and `mobile/lib/features/profile/`. Dep: T092, T106, T116, T120. (SC-011) Evidence (2026-12-21): `settle_circles_screen.dart` and `account_closure_routes.dart`. `integration_test/circle_transfer_flow_test.dart` passes on Linux. On `emulator-5554` (2026-12-21), `account_deletion_visual_test.dart` captured the settle, refused-close, and request screens in Arabic and English, light and dark: `evidence/screenshots/transfer-*.png`.
- [X] T122 [US7] Show transfer requests in `circle_invitation_inbox_screen.dart` and open them from `notification_destination.dart`, stating both effects before acceptance. Dep: T092, T116, T117, T120. (FR-037) Evidence (2026-12-21): `ownership_request_screen.dart`, the inbox cards, and both push destinations, with tests in `ownership_request_test.dart` and `test/widget_test.dart`. A tapped notice reloads the requests or the closure status, and the request reloads the person's role (`ownership_request_test.dart`, `settle_circles_test.dart`).

## Phase 13: US8 — Erase after 30 days (P1)

**Independent test**: CQ5 and CQ19–CQ23 pass.

- [X] T123 [P] [US8] Write database-erasure tests in `backend/internal/auth/`: every FR-045 item with and without a kept name, kept history, notes written about others, idempotence, and old closed accounts (CQ19, CQ23, CQ29, CQ30). Evidence (2026-12-21): `TestEraseAccount_LeavesNoTextAboutThePerson` searches every column of every table, with and without a kept name and for an old closed account. Removing any single erasure statement makes a test fail.
- [X] T124 [P] [US8] Write failure tests: Firebase down, storage down, crash after each step, one account always failing, old token, a token checked just before removal, and new registration with the same email (CQ20–CQ22, CQ31). Evidence (2026-12-21): `TestErasureWorker_*` passed with a fake Firebase server and fake storage: each service down, a crash after each step, one stuck account in every step among ten, the old identity before and after removal, and a new registration with the same email.
- [X] T125 [P] [US8] Write 100-run tests of restore against erasure, and a one-year deactivation test (CQ5, CQ18). (FR-048, FR-049) Evidence (2026-12-21): `TestEraseAccount_RacesWithRestore` ran 100 times with both outcomes and no mixed state, and `TestErasureWorker_LeavesADeactivatedAccountForAYear` made no call to Firebase or storage.
- [X] T126 [US8] Write a test that lists every table column linked to a user and fails when a new one has no recorded "erase" or "keep" rule. Check `message_reads`, moderation audits, idempotency rows, other people's notifications, and log fields for personal text, and correct `data-model.md` if needed. (SC-009) Evidence (2026-12-21): `TestErasureInventory_CoversEveryColumn` passed over all tables of the migrated schema; `data-model.md` records the checks.
- [X] T127 [US8] Add an operation that deletes every version of an object to the storage boundary in `backend/internal/chat/media_store.go` and `backend/internal/chat/minio/adapter.go`, with tests against a versioned bucket. (FR-046) Evidence (2026-12-21): `TestChatMediaPurge_RemovesEveryStoredVersion` passed on a throwaway versioned MinIO bucket, and unit tests cover an incomplete purge. The 24-hour cleanup of unsent uploads uses the same operation, because it deletes the row that erasure would need to find the file.
- [X] T128 [US8] Add the chat erasure function in `backend/internal/chat/` for messages, uploads, and pins. It runs in the caller's transaction. Test history, search, and reply previews. Dep: T094. (FR-045, FR-046) Evidence (2026-12-21): `EraseMessagesAndUploads` and `UploadPurger` passed their tests for group and direct history, search, reply previews, pins, rollback, a failing file, and missing storage. The marker sweep now skips purged files.
- [X] T129 [US8] Implement the database erasure step in `backend/internal/auth/`. It includes staff notes, correction reasons, and the name choice. Dep: T109, T123, T125, T126, T128. (FR-045, FR-047–FR-049, FR-051, FR-052, FR-055, FR-057) Evidence (2026-12-21): `EraseAccount` passed the tests of T123, the 100-run restore race of T125, a failure in the middle, and a missing chat erasure.
- [X] T130 [US8] Add the file and Firebase steps and wire all three into the hourly worker in `backend/cmd/api/main.go`, with bounded, fair pages. Clear the UID only after Firebase answers "not found". Dep: T124, T127, T129. (FR-047, FR-058) Evidence (2026-12-21): all T124 tests passed through `ReconcilePending`, which now runs the three steps from the hourly worker, each with its own page.
- [X] T131 [US8] Add the overdue count, oldest age, and failures by step in `backend/internal/platform/metrics/`, with an alert rule in the operations docs. Dep: T130. (FR-050, SC-008) Evidence (2026-12-21): `ErasureMetrics` is on `/metrics` under `erasure`, its worker and route tests passed, and the alert rules are in section 7 of `docs/engineering/deployment/DEPLOYMENT.md`.

- [X] T142 [US8] Write contract tests, then return null for the ID and name of a nameless erased person in sessions, queue, attendance, progress, and chat responses, and leave them out of staff lists and per-student pages. Update the contract and `docs/contracts/ws_events.md`. Dep: T129. (FR-056) Evidence (2026-12-21): `historysql.PersonShown` is the one rule; `TestDepartedPerson_InHistory`, `TestErasedPerson_IsLeftOutOfStaffListsAndStudentPages`, the erased-person contract and realtime tests, all contract tests, and every integration package passed.
- [X] T143 [US8] Write widget tests, then show "Deleted user" or «مستخدم محذوف» in every history screen in `mobile/lib/features/`, with no link to a profile or student page (CQ30). Dep: T092, T142. (FR-056) Done 2026-12-22 on branch `020-live-circle-room`: attendance, progress, and chat in 1b399ba, eabeea7, and fa04535 (`flutter test test` 1,665 passed); the live room in b15496d (1,688 passed).

## Phase 14: Release gates

- [X] T132 Add the erased-account list to the backup step and the repeat-erasure step to the restore runbook in `docs/engineering/deployment/DEPLOYMENT.md`. Rehearse one restore (CQ27). Dep: T130. (FR-053) Evidence (2026-12-21): in throwaway databases, a dump taken before two erasures (one keeping the name) was restored with the newer list; with no user traffic, the first worker run erased both again, with the same name answer, and purged a file brought back from storage, all within 2 seconds. A second restore showed that a dump already marked purged gets its file purged again. The Firebase step was not rehearsed (no Firebase).
- [X] T133 Write the rollout runbook: stop the old backend, migrate, start the new one, and fix forward only. Rehearse it on an upgraded copy. Dep: T130. Evidence (2026-12-21): a throwaway database at migration 000024 (`main` before PR 35) with open accounts and one closed under the old rule ran the `main` backend, which was stopped; 000025–000030 applied in 2 seconds, `make release-check` passed, the real-data check printed `240|6236`, and the new backend started healthy and erased the old closed account in its first run, leaving open accounts untouched. The down migration refused and left `29 (dirty)`, fixed by `force 30`. The Firebase project check was run only on fake values.
- [X] T134 Check logs, metrics, audit events, and push text for personal data in every case (CQ25). Evidence (2026-12-21): every backend log call, error string, audit constructor, metric, push title and body, request path, LiveKit grant, and mobile `debugPrint` holds only IDs, codes, counts, or fixed text. The audit, push, erasure, dispatcher, and erased-person unit, integration, and contract tests passed. One leak was outside the code: by default PostgreSQL logs the whole failing row (seen with a message text) and slow-query parameters. Three settings, each tested on the local server, are now in the production compose in `DEPLOYMENT.md`. Panic values are still logged as they are.
- [X] T135 Run the full mobile journey on a device in Arabic and English, with large text and a screen reader (CQ26). Update the three Flutter test layers for changed screens. Dep: T106, T111, T121, T122, T141, T143, T144. Phones 2026-12-23: the device suite passed on Android 14 and Android 9 in Arabic (see F-020 T009); English is covered by the picture suites and `account_deletion_live_test`. At 200% text on Android 9, after test-only fixes for buttons below the screen, the keyboard and notices, every journey passes file by file; product findings at large text are listed for a fix session. Still open: the functional journeys in English, and a screen reader walk-through with Karim. Screen reader 2026-12-23: only the live room, as the teacher, in Arabic: [live session](../020-live-circle-room/evidence/phones-2026-12-23/live-session.md). Open: sign-in, home, account closure and progress. Closed by Karim, 2026-12-23: the open parts were **not tested**; he accepted them as they are. Includes the functional journeys in English.
- [ ] T136 Run every quality gate in `AGENTS.md` unfiltered, and record results and skipped checks in `validation-report.md`. Dep: T091–T135, T141–T144.
- [ ] T137 Get a new independent security review of the scope listed in `plan.md`, saved in `docs/engineering/security/`. Fix its findings and repeat T136. The 2026-12-03 review does not count. Dep: T136. (FR-044)
- [ ] T138 Update `FEATURES.md`, `MVP_DECISION_REGISTER.md`, `JOURNEY.md`, ADR-024, ADR-027, and the Arabic copies from "not implemented" to the verified state. Dep: T137.
- [ ] T139 Give Karim the open release conditions RC-001–RC-005 with a decision needed for backup and archived-log retention, the contact for removing a kept name, and the published reason for what is kept. Dep: T137.
- [ ] T140 Wire owner and staff closure in `backend/cmd/api/main.go` and rerun CQ15–CQ18 and CQ24 against the wired server. Dep: T137, F-008 running in the target environment, and **Karim's explicit approval**. (FR-044)

## Order and parallel work

`T091 → T094 → T096 → T101 → T109 → T129 → T130 → T136 → T137 → T140`

- US7 backend work (T112, T115–T117) can run beside US6 after T094.
- US8 tests and T126–T128 can run beside US7.
- T141–T144 were added later, so their numbers do not follow the order. Follow the phase and the dependencies.
- One writer at a time for `backend/internal/auth/session_repository.go` (T101, T109, T118, T129) and for the contract (T102, T110, T116).

## Coverage

| Requirements | Tasks |
|---|---|
| FR-014–FR-024 | T098, T099, T101, T102, T105, T106, T118 |
| FR-025–FR-027 | T100, T103 |
| FR-028–FR-033 | T107–T111 |
| FR-034–FR-039 | T112, T115–T117, T120–T122 |
| FR-040–FR-044 | T104, T113, T114, T115, T118, T119, T137, T140 |
| FR-045–FR-053 | T093, T096, T123–T133 |
| FR-054–FR-059 | T096, T123, T124, T129, T130, T141–T144 |
| SC-005, SC-006 | T099, T107, T114 |
| SC-007 | T108 |
| SC-008, SC-009 | T123, T126, T130, T131 |
| SC-010 | T113, T125 |
| SC-011 | T120, T121, T135 |

## Follow-up: language alone and time zone by city (phone test, 2026-12-21)

- [X] T145 (senior-golang-developer) Accept a `preferred_language`-only update before the profile is complete, without completing it (`backend/internal/profile/service.go`). Verify in `service_test.go`; any other field still needs `full_name` and `country`.
- [X] T146 (senior-flutter-mobile-engineer) Save the language when it is chosen and keep unsaved edits (`mobile/lib/features/profile/presentation/profile_screen.dart`). Verify success and failure in `mobile/test/widget/profile/profile_form_test.dart`.

## Follow-up: release decisions on personal data (Karim, 2026-12-22)

Decisions in OQ-069, OQ-071 and `docs/engineering/compliance/STORE_POLICY_REVIEW.md`. None of these is built.

- [X] T147 (devops-automator) Apply the SP-001 retention in the backup step: daily dumps 7 days, weekly 4 weeks, no monthly, in object storage as well as locally; archived logs deleted after 90 days; prune the erased list as DEPLOYMENT.md section 8 describes.
  - Evidence 2026-12-22: `backup.sh` in DEPLOYMENT.md section 8 (weekly Sunday dump, date-based pruning of `/backups` and the bucket separately, erased list limited to 35 days, `rclone delete --min-age 90d` on the log archive); pruning rehearsed over 70 simulated days with local directories (7 daily + 4 weekly left in both). Not run on a real server: none exists yet.
- [X] T148 (senior-golang-developer) Let the hourly erasure worker write the erased and pending-deletion list (account ID, erasure date, `keep_name`) only when it changed since the last export, and update restore step 4 to re-apply both with their original dates (SP-002, SP-003); the architect and SRE choose a destination that survives losing the server. Store it off the server with the backup copies (Karim, 2026-12-22).
  - Evidence 2026-12-23: at the end of every run, even one stopped by the Firebase check, the worker reads the list (people waiting for erasure and people erased in the last 35 days; ID, `erase_after`, `keep_name`) and writes it only when its checksum differs from the last one written, as a new object `erased-hourly/halaqaty_erased_<UTC time>.csv` in the off-server backup bucket (`ERASED_LIST_EXPORT_*`; `backend/internal/auth/erased_list_export.go`, `backend/internal/chat/minio/erased_list_bucket.go`). A failed or missing destination raises `erasure.ExportFailures` and logs `account_erasure_list_export_failed` with no account ID. The daily list in `backup.sh` has the same columns, and `backup.sh` deletes worker lists after 35 days. Restore step 4 is now the `reapply-erased-list` command of the API binary (`backend/cmd/api/reapply_erased_list.go`): it reads both lists, keeps the latest date for an ID listed twice, and re-applies everyone with that date in one transaction (DEPLOYMENT.md section 8). Tests: `internal/auth/erased_list_export_test.go`, `erased_list_restore_test.go`, `erased_list_export_integration_test.go`, `erased_list_restore_integration_test.go`, `internal/platform/config/erased_list_export_config_test.go`, `internal/chat/minio/erased_list_bucket_test.go`, `cmd/api/reapply_erased_list_test.go`. Destination chosen by Karim (with the backup copies); not run against a real bucket, since no server exists yet.
- [X] T149 (architect) Archive circles still owned by an erased person in restore step 4, and add the capability for a current teacher or supervisor to accept responsibility for an archived circle and reopen it (SP-004; F-001/F-002); needs a spec decision first on who may take over. Who may take over: only a teacher or supervisor who was a member of that circle; the first to accept, the others notified (Karim, 2026-12-22).
  - Evidence 2026-12-23 (decision OQ-071, Karim "موافق على التلاتة", ADR-041): restore step 4 (`api reapply-erased-list`, `backend/internal/auth/erased_list_restore.go`) archives circles still owned by a listed person with the audit event and archive notices, and sends `circle_takeover_available` to their current teachers and supervisors. `POST /circles/{circleId}/takeover` (`backend/internal/rbac/circle_takeover.go`) lets a current teacher or supervisor with an open account take over an archived circle whose owner is erased; the first wins (409 `ERR_CIRCLE_TAKEOVER_UNAVAILABLE` after), the circle limit applies, and every other member gets `circle_reopened` (migration `000040`). App: button, confirm dialog and route `/circles/:id/details` from the notices (`circle_detail_screen.dart`, `circle_takeover_controller.dart`). Tests: `circle_takeover_integration_test.go` (race, student, outsider, closed, former teacher, owner not erased, limit), `erased_list_restore_integration_test.go`, `circle_takeover_contract_test.go`, `circle_takeover_test.dart` (Arabic and English). Gates green 2026-12-23 on a throwaway database; reviewed by independent backend-security, Flutter/UX and store-compliance agents, no Must-fix.
  - Follow-up 2026-12-23 (Karim's answers to the attack review, OQ-071): the circle limit no longer stops a takeover (`TestTakeOverCircle_MayGoPastTheCircleLimit`); erasing the owner of archived circles tells every current member, staff that they may take it over (`ProjectCircleOwnerErased`, `TestEraseAccount_TellsMembersOfTheOwnersArchivedCircles`); each list starts with `# written <time>` and restore step 4 reopens people who cancelled after the dump (`TestParseErasedListsFindsWhoCancelledAfterTheDump`, `TestReapplyErasedList_ReopensWhoCancelledAfterTheDump`); the invite link stays.
- [X] T150 (senior-golang-developer, senior-flutter-mobile-engineer) Ask for and store the birth year at sign-up and refuse under 13 with a gentle message (OQ-069): F-001 spec change, ADR for the new column, migration, API (`docs/contracts/openapi.yaml`), app.
  - Backend part done 2026-12-22, app part open: FR-012/FR-045 amended, ADR-040, migration `000035`, `birth_year` on `PUT /auth/me` (required at first completion; `422 ERR_BELOW_MINIMUM_AGE` under 13), returned only to the owner, erased with the profile; unit, contract and full integration suites pass, Spectral clean. No flow for accounts without a birth year (Karim: existing test accounts get it by a one-off data update). Leave unticked until the app sends the year at sign-up.
  - Changed 2026-12-22 (Karim: "أكيد باليوم", "أيوه، طريقة أ"): the request carries `birth_date` (`YYYY-MM-DD`) instead of `birth_year`; the server checks 13 years to the day in UTC (29 February counts from 1 March), stores only the year and never keeps the date (ADR-040). The app asks day, month and year in three small fields (`BirthDateField`, Arabic digits accepted), applies the same day rule before sending, and lets a saved account leave the date empty to keep its year. Tests: `internal/profile/service_birth_date_test.go`, profile contract tests, `test/features/profile/application/profile_birth_date_test.dart`, `test/widget/profile/profile_form_test.dart`.
  - Evidence 2026-12-22 (app, first version, replaced by the line above): the profile form, whose first save completes sign-up, asks the year of birth (`BirthYearField`: four digits, Arabic digits accepted, 1900 to this year) and sends `birth_year`; `422 ERR_BELOW_MINIMUM_AGE` shows the gentle message and the save stays refused; the owner edits the year in the same form. Tests: `test/features/profile/application/profile_birth_year_test.dart`, `test/widget/profile/profile_form_test.dart` (Arabic and English); `flutter test test`, `flutter analyze` and Dart format clean. Integration and visual suites updated, not run (no emulator).
  - Gate added 2026-12-22 (PR 51 security review M1): the age check ran only if the person opened the profile form. Now the app leads every authenticated route to `/complete-profile` (the profile form in completion mode, with closing the account and signing out) until `birth_year` is set, and the server refuses `createCircle`, `joinCircle`, `joinPublicCircle` and `acceptCircleInvitation` with `403 ERR_PROFILE_INCOMPLETE` until `completed_at` and `birth_year` are set (ADR-040 decision 7). Tests: `internal/rbac/profile_gate_test.go`, `tests/contract/circle_profile_gate_contract_test.go`, `tests/integration/profile_gate_test.go`, the `profile completion gate` group in `test/widget_test.dart`, `test/features/auth/application/auth_controller_test.dart`; integration_test fixtures complete the profile (`integration_test/helpers/complete_profile.dart`) and `profile_flow_test.dart` covers the new flow, not run (no emulator).
- [X] T151 (senior-golang-developer) Before the first erasure run, confirm a known account exists in the configured Firebase project; if not, stop erasure and raise an alert (SP-005).
  - Evidence 2026-12-22: `ERASURE_KNOWN_FIREBASE_UID` + `SetFirebaseProjectCheck` (`backend/internal/auth/account_erasure_worker.go`); unit `account_erasure_project_check_test.go`, integration `TestErasureWorker_StopsWhenTheFirebaseProjectIsNotConfirmed` pass; DEPLOYMENT.md step 2 updated.
- [X] T152 (ux-designer) Word the kept-name choice on the deletion screen and in the privacy policy, with how to ask for removal after erasure, and write the short note for Apple App Review (SP-009).
  - Evidence 2026-12-22: the name question on the deletion screen (`account_closure_confirm_screen.dart`, key `closureNameLater`) says the person can ask to remove a kept name later, even after erasure, by email or through the web deletion page, with no address shown; widget test `account_closure_test.dart` (Arabic and English) passes. App Review note and the privacy-policy paragraph (Arabic and English) in `docs/engineering/compliance/APP_REVIEW_NOTE_KEPT_NAME.md`; the paragraph goes into the policy with T155, and the email and page placeholders are filled with the app name and domain.
- [ ] T153 (devops-automator) Build the web deletion page (SP-006). Page built 2026-12-24, not published. Open until it is online and staff can carry out a confirmed request: see `web/account-deletion/README.md`. Before store submission.
- [ ] T154 (architect, senior-golang-developer) Send one short email after erasure through a free provider, then erase the address in the same run (SP-007). Deferred, with T153; needs an ADR first.
- [ ] T155 (team-leader) Write the privacy policy (SP-008, RC-003) from OQ-056, OQ-069 and OQ-071, and get Karim's legal review and contact. Drafts of the policy and the full terms were written on 2026-12-24 in `docs/management/legal/`, with the lawyer's questions in its README; the legal review and the contact are still open. Controller: Karim Fadel for now; contact: placeholder until the app email exists (public repo, no personal email committed) (Karim, 2026-12-22).

## Follow-up: first letter instead of a picture URL (Karim, 2026-12-22)

- [X] T156 (senior-golang-developer) Stop accepting `avatar_url` on profile update: reject a non-empty value with a validation error and clear stored values in a migration (`backend/internal/profile/service.go`). Update `docs/contracts/openapi.yaml` and the contract tests. (plan-vs-code audit E-04)
  - Evidence 2026-12-22: a non-empty `avatar_url` is `400 ERR_VALIDATION_FAILED` with `fields.avatar_url`, an empty one is ignored, and the update query no longer writes the column; migration `000036` clears stored links (the column stays so erasure still clears it; inventory unchanged). Unit `service_validation_test.go`, contract `TestProfileMeContract_RejectsAvatarURL`, integration (profile, auth, tests/integration) on a throwaway database pass; full contract suite, `go test -short ./...`, golangci-lint 2.12.2 (0 issues) and Spectral (no errors) clean.
- [X] T157 (senior-flutter-mobile-engineer) Remove the picture URL field from the profile screen and show the first letter of the display name wherever a profile picture would appear (`mobile/lib/features/profile/presentation/profile_screen.dart`). Verify in Arabic and English with widget tests. Dep: T156.
  - Evidence 2026-12-22: picture-link field removed from the profile screen and from the app models; `PersonInitial` (`mobile/lib/core/person_initial.dart`) shows the first letter of the display name on the profile summary and the home profile action, and a plain person icon for an erased name. Tests: `test/widget/core/person_initial_test.dart` (Arabic and English), `test/widget/profile/profile_form_test.dart`; `flutter test test` passes.

## Follow-up: birth date and country from lists (Karim, 2026-12-24)

- [X] T166 (senior-flutter-mobile-engineer) Replace the typed birth date and two-letter country on the profile form (completion and edit) with lists: day, month and year, and a searchable list of country names in the app's language (FR-012 amendment). Write the failing tests first. No backend or contract change.
  - Evidence 2026-12-24: `BirthDateField` and `CountryField` (`mobile/lib/features/profile/presentation/`) use the app's floating menu (`FloatingMenuField`). Names are the 249 ISO 3166-1 codes with unedited Unicode CLDR 47 names (`mobile/lib/core/country_names.dart`), credited on the data sources screen; no new package. The three date lists always share one row (Karim, 2026-12-24): closed fields shrink to fit, open lists do not. Tests: `birth_date_field_test.dart`, `country_field_test.dart`, `profile_form_test.dart`, `profile_birth_date_test.dart`, the completion gate in `widget_test.dart`; `integration_test/profile_flow_test.dart` updated. `flutter test test` passes (2155, with PR 98 merged in). Not tried on a phone.

## Follow-up: plan-vs-code gaps (audit 2026-12-22)

- [X] T158 (senior-golang-developer) Write a profile-update audit event after every successful profile update, with the changed field names only and no values, using the existing `ProfileUpdateEvent` (`backend/internal/profile/service.go`, `backend/internal/platform/logging/audit_logger.go`). Write the failing test first. (T025, `research.md`; audit G-21)
  - Evidence 2026-12-22: `Service.UpdateMe` logs `logging.ProfileUpdateEvent` after the store write succeeds, with `changed_fields` naming only the fields whose stored value changed (sorted; `birth_date` when the stored year changes) and no values; a failed or refused update logs nothing. Wired in `cmd/api/main.go` through `SetAuditLogger`. Tests: `backend/internal/profile/service_audit_test.go` (failed first, then passed; asserts the name, country and birth date never appear in the event).
- [X] T159 (senior-golang-developer) Make the realtime hub read its connection and message limits from `AUTH_WS_MAX_CONNECTIONS_PER_USER` and `AUTH_WS_MAX_MESSAGES_PER_MIN` (already parsed in `platform/config/auth_config.go`) instead of the constants in `backend/internal/realtime/hub.go`. Delete the unused `ws_rate_limit_middleware.go` and its test, and point the T076 integration cases in `tests/integration/rate_limit_policy_test.go` at the hub. Defaults stay 3 and 30. (T017, T076; audit E-01)
  - Evidence 2026-12-22: `realtime.Hub.SetLimits` takes `cfg.WSMaxConnectionsPerUsr` and `cfg.WSMaxMessagesPerMin` in `cmd/api/main.go`; defaults stay 3 and 30, and a value of zero or less keeps them. `ws_rate_limit_middleware.go` and its test deleted. The T076 WebSocket cases in `tests/integration/rate_limit_policy_test.go` now set `AUTH_WS_MAX_*`, load the config and dial the hub (connection limit, limit from env, slot freed on close, message limit, defaults). Unit tests: `backend/internal/realtime/hub_limits_test.go` (failed first). `AUTH_WS_MAX_*` added to the compose environment in `DEPLOYMENT.md`; ARCHITECTURE rate-limiting line updated.
- [X] T160 (senior-flutter-mobile-engineer) Delete the unused `RoleGuard` (`mobile/lib/features/auth/presentation/role_guard.dart`) and its tests. Role checks stay in the screens and the backend, which already enforce them. (T071; audit E-02)
  - Evidence 2026-12-22: `role_guard.dart` and its only test, `integration_test/role_access_test.dart`, deleted, with their entries in `fake_backed_journeys.dart` and `mobile/Makefile`. CIRC-09 in `MOBILE_TEST_SCENARIOS.md` now cites `test/widget/circles/circle_detail_screen_test.dart`, which checks a student sees no progress or excuses entry. `flutter analyze` clean, `flutter test test` passes; integration suites not run.

## Follow-up: terms of use before store submission (Karim, 2026-12-23)

- [X] T161 (senior-golang-developer, senior-flutter-mobile-engineer) Ask every person to accept short terms of use (no abuse, no inappropriate content) at sign-up, in Arabic and English, and ask existing accounts once (OQ-078). Store the accepted version and time on the account (new columns: ADR and migration), erase them with the account, and update the OpenAPI contract.
  - Evidence 2026-12-23: [ADR-043](../../docs/engineering/architecture/adr/ADR-043-terms-of-use-acceptance.md); migration `000042_terms_acceptance` (up, down 1, up: clean) adds `users.terms_version` and `terms_accepted_at`. `PUT /auth/me/terms` (`backend/internal/profile/terms.go`) accepts only `CurrentTermsVersion`, answers `204`, `422 ERR_TERMS_VERSION_UNKNOWN` or `401`, keeps the first time on a repeat and audits a change by field name; `GET /auth/me` and session responses return `terms_version`; erasure clears both columns. Tests: `TestServiceAcceptTerms_*`, `TestHandler_AcceptTerms` (unit), `TestRepository_AcceptTerms_StoresVersionAndTimeOnce`, `TestEraseAccount_LeavesNoTextAboutThePerson`, `TestErasureInventory_CoversEveryColumn` (integration). App: `TermsOfUseScreen` (`mobile/lib/features/auth/presentation/terms_of_use_screen.dart`) comes before the profile form and holds every location until accepted, with sign out and account closure still reachable; `AuthController.acceptTerms`. Tests: `terms of use gate (OQ-078)` in `test/widget_test.dart` (Arabic, English, agree, sign-up order, failure, sign out) and `terms of use (OQ-078)` in `auth_controller_test.dart`. `make api-lint`: no errors. No device run; the integration and visual suites were not run here (no emulator), their fakes now report the accepted version.
  - Review fixes 2026-12-23 (attack review): the terms screen also opens account closure (`termsCloseAccount`), says there is no tolerance for objectionable content or abusive users and that such content is removed, labels the button "I agree to the terms", marks the intro as a heading and names the saving spinner. ADR-043 now says to deploy the server before the app when the terms change. Tests: `widget_test.dart` 'the terms say abuse is not tolerated' (Arabic and English) and 'the terms screen still opens closing the account'. Not done: a way to read the terms again after agreeing, a clearer message for an outdated app, and a server-side gate (ADR-043).

## Follow-up: full terms and privacy policy (Karim, 2026-12-24)

OQ-078 amended 2026-12-24, FR-070–FR-078, ADR-043 amendment, plan.md "Full terms and privacy policy amendment". Write the failing tests first.

- [X] T170 (senior-flutter-mobile-engineer) Move the four texts to `mobile/assets/legal/` as the only copy, and build the reader page with a table of contents: `/legal/terms` and `/legal/privacy`, open while signed out and signed in, and without a connection. (FR-070) Evidence (2026-12-24): `legal_text_screen.dart`; `legal_text_screen_test.dart` checks every line of the four texts at 320 dp and 200% text.
- [X] T171 (senior-flutter-mobile-engineer, senior-golang-developer) Replace the agreement screen with the approved sample: six points, two links, the required data tick, agree, sign out, account closure. Set the new version in the app and in `backend/internal/profile/terms.go` together, and update the description in `docs/contracts/openapi.yaml`. Add the email line and both links to the registration screen. Update the widget, integration and visual suites named in plan.md. Dep: T170. (FR-071–FR-073) Evidence (2026-12-24): `terms_of_use_screen.dart`, version `2026-12-24` on both sides; the OQ-078 group in `widget_test.dart`. The line and links on the registration screen sit under the button, so that it stays in view.
- [X] T172 (senior-flutter-mobile-engineer) Show "Update the app to continue" when the server answers `ERR_TERMS_VERSION_UNKNOWN`, with try again, sign out and account closure. Dep: T171. (FR-074) Evidence (2026-12-24): `TermsAcceptance.outdatedApp`; tests in `auth_controller_test.dart` and `widget_test.dart`.
- [X] T173 (senior-flutter-mobile-engineer) Replace the "Privacy & security" notice in the profile with the "Terms and privacy" page. "Contact us" is added when the app email exists (T176). Dep: T170. (FR-075) Evidence (2026-12-24): `legal_hub_screen.dart` and its tests.
- [X] T174 (senior-flutter-mobile-engineer, store-compliance) Show the microphone notice before the first microphone use in a live room, also once to people who already gave the permission (SP-013). (FR-076) Evidence (2026-12-24): `microphone_disclosure.dart`, `microphone_disclosure_dialog.dart`; every way to open the microphone passes `openMicrophone`, which asks first; `microphone_disclosure_test.dart`.
- [ ] T175 (team-leader, store-compliance) Write the staff procedures in DEPLOYMENT.md 7.7: objections within 30 days, requests for a copy or correction, a guardian's request, and child-abuse evidence and who it is reported to. Link the staff account block once it is built. Dep: the staff account block decision; the lawyer for evidence. (FR-078) Written 2026-12-24 in DEPLOYMENT.md 7.7 and 7.8, except child-abuse evidence and reporting, which waits for the lawyer.
- [ ] T176 (team-leader) Fill every placeholder, add the contact and the store link in the app, publish both texts on a public page, and set the final version. Add a release check that fails while a text in `mobile/assets/legal/` holds a placeholder. Dep: T155, T171–T175, app name and email, server choice. (FR-077)
- [X] T177 (tech-lead, store-compliance) Independent review of T170–T174 and of every promise in the texts against the code, with the app screens compared with the sample on the emulator in Arabic and English. Dep: T170–T174. Evidence: reviews of PR 114 (88/100) and PR 116 (88/100) with no must-fix finding; the texts against the code on 2026-12-26 (82/100), and its five findings were corrected in version `2026-12-26`; on `emulator-5554` on 2026-12-24 the agreement, terms, privacy, menu and microphone screens matched the sample in Arabic light and English dark, and Android's own microphone request came only after agreeing. The room and its audio were simulated, and the corrections were not reviewed again.
- [ ] T178 (team-leader) Before anyone of 13 to 17 joins: get the lawyer's answer on a guardian's consent, and give Karim the smallest way to take and record it. Deferred: the closed trial is 18 and over (OQ-069).

## Follow-up: password reset by email (Karim, 2026-12-23)

- [X] T162 (senior-flutter-mobile-engineer) Add "Forgot password?" to the sign-in screen: carry the typed email over, ask Firebase for the reset email in the app's language, give one answer whether or not the email has an account, and explain a bad email, no internet and too many requests, in Arabic and English (OQ-079, FR-060–FR-062). Write the failing tests first. No backend change.
  - Evidence 2026-12-23: `password_reset_controller.dart`, `password_reset_screen.dart` (`mobile/lib/features/auth/`), route `/password-reset`. Tests: `password_reset_controller_test.dart`, `test/widget/auth/password_reset_test.dart` (Arabic and English, 320 dp at 200% text), `widget_test.dart` 'after a password reset, a closed account still reaches Restore', and a journey in `integration_test/auth_journey_test.dart`. `flutter analyze` clean and `flutter test test` passes (2073 tests). Not run: any phone or emulator, and a real email.
- [X] T163 (team-leader) Try the password reset on an Android phone with test accounts, after the Firebase settings in `docs/engineering/guides/firebase-livekit-testing-setup.md` are checked: the email arrives in the app's language, the new password signs in, and the old one does not. Repeat it with an account waiting for deletion: a real sign-in with the new password must open the restore screen, and restoring must work. Dep: T162.
  - Partial evidence 2026-12-24: Karim reset a password on a Galaxy J7 through a real email and signed in with the new one. With a synthetic account on the live test project, the old password was refused, and an account waiting for deletion got `403 ERR_ACCOUNT_PENDING_DELETION` after a reset and was then restored through the API. Still open: the restore screen on a phone after a reset, and the language and spam placement of the email.
  - Evidence 2027-01-01: on an A52 (Android 14), Karim reset a password by email, signed in with the new one, got the restore screen, restored the account, and then met the terms page. The email was in Arabic, like the app. It arrived in spam and shows the test project's name and a `firebaseapp.com` link, to fix with the release's Firebase project. The waiting-for-deletion state was set in the test database. See `docs/engineering/development/phone-tests-2027-01-01/README.md`.
- [X] T164 (tech-lead) Independent security review of T162.
  - Evidence 2026-12-23: verdict accept for PR 98, nothing blocks the merge. Its follow-ups are recorded: the limits and the proposal under FR-062, RC-006, T163 and T165. Karim accepted this independent review in place of his own on 2026-12-24, for PR 98 only.
- [ ] T165 (senior-flutter-mobile-engineer) Show one clear sign-in error in Arabic and English for a wrong email, a wrong password and a disabled account, instead of Firebase's own message (`AuthController._signIn`, `mobile/lib/features/auth/application/auth_controller.dart`). Keep separate messages for no internet and too many requests. Write the failing tests first.
  - Partial, checked on 2026-12-24 at `a33885e3`: PR 105 (`mobile/lib/core/error_text.dart`) shows one message in Arabic and English for an unknown email and a wrong password, and separate ones for no internet and too many requests. Still missing: a disabled account has its own message ("This account is disabled.") instead of the same one; no sign-in test covers a disabled account, no internet, or too many requests; and the sign-in screen test checks the wrong password message in English only.
- [X] T166 (senior-golang-developer) Sign out the older devices at the first sign-in, restore or repeated registration after a password reset, and stop their push notifications (Karim, 2026-12-24; FR-063 to FR-065). Write the failing tests first. No migration, table or endpoint.
  - Evidence 2026-12-24: `FirebaseVerifier.VerifyAndCheckRevoked` reads `tokensValidAfter` and refuses if the read fails; `SessionRepository.StartSession` revokes the older sessions and deletes the push tokens under the account lock; `upsertDeviceTokenQuery` locks and rechecks the session. Registration now opens its session through `StartSession` too, and `CreateSession` is removed. Tests: `password_reset_devices_integration_test.go` (reset, no reset, two devices, restore, refused sign-in, registration race), `backend/tests/integration/password_reset_devices_test.go` (over HTTP, with a failed Firebase read), `TestNotificationDelivery_SignInAfterPasswordResetSilencesTheOldSocket`, `TestFirebaseVerifier_VerifyAndCheckRevoked_ReadsTheRevocationTime`. Go unit, contract, integration and golangci-lint 2.12.2 pass; combined coverage 83.09% (3990 tests and subtests passed, 9 media cases skipped on this computer). Not tried with the live Firebase project or on phones.
- [X] T168 (senior-golang-developer) Fix the two findings of the first T167 review (2026-12-24). Write the failing tests first. No migration.
  - High: an older device could register a push token after the reset and log out, so the next sign-in did not remove it. `POST /auth/fcm-token` now checks revocation with Firebase (`revocationCheckedRoute`). Test: `TestPasswordReset_OlderDeviceCannotLeaveAPushTokenBehind`, over HTTP.
  - Medium: the reset time was compared with the database clock. `user_sessions.created_at` now holds the token's `auth_time`, and a new push token takes the `created_at` of its session. Tests: `TestStartSession_DatabaseClockBehindFirebase_KeepsTheNewDevice`, `TestStartSession_OldPasswordSignInInFlightAtTheReset`, `TestStartSession_MissingAuthTimeCountsFromNow`.
  - Verification 2026-12-24: unit, contract and integration suites pass (combined run in three parts: 4087 tests and subtests passed, 0 failed, 9 media cases skipped on this computer); coverage 83.26%; golangci-lint, gofmt and gitleaks clean. Not tried on the live Firebase project or on phones.
- [X] T167 (tech-lead) Independent security review of T166 and T168. Dep: T166.
  - Evidence 2026-12-24: the independent review accepts the change (below). Karim accepted it in place of his own on 2026-12-24, for PR 102 only, and approved the merge (`a33885e3`).
  - First review, at `3832de94`: one high and one medium finding (see T168).
  - Second review, 2026-12-24, at `f8718aac`: accept. Both findings are fixed and nothing new blocks the merge. The reviewer's three attack tests pass, and removing each new protection makes a test fail.
  - The reviewer did not run: the full test suites, coverage, lint, the Flutter tests, the live Firebase project, or a phone.
  - Follow-ups, not fixed: hand commands sent on a WebSocket that was open before the revocation; a realtime ticket taken just before the revocation can, for up to 60 seconds, still open a socket and read a room snapshot; and a possible deadlock while push tokens are deleted.
