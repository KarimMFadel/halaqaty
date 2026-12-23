# Tasks: Real-time Chat

**Input**: Design documents from `specs/004-real-time-chat/`  
**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`, `contracts/`, `quickstart.md`  
**MVP scope**: All F-004 P1 and P2 stories in Phases 1–11. User Story 1 is the first independently demonstrable checkpoint, not a reduced product MVP.  
**Implementation gate**: ADR-021 is accepted. `/speckit.implement` MUST NOT create F-004 runtime code or migrations until the remediated `/speckit.analyze` has no critical blocker and T002–T004 pass.

## Phase 1: Governance and Contract-First Gate

**Purpose**: Freeze the approved architecture and prove the additive contracts before implementation.

- [x] T001 Record Karim's 2026-09-06 acceptance and Constitution 1.2.0 authorization in `docs/engineering/architecture/adr/ADR-021-chat-persistence-media-and-delivery.md` and `.specify/memory/constitution.md`
- [X] T002 [P] Add canonical-to-feature OpenAPI operation, schema, and response-code parity coverage including pinned retrieval, sender-only read receipts, active-circle read denial, `delivered/read`, and `415` in `backend/tests/contract/chat_openapi_contract_test.go`
- [x] T003 Run the OpenAPI/docs guard and resolve any contract mismatch in `docs/contracts/openapi.yaml`, `docs/contracts/ws_events.md`, `specs/004-real-time-chat/contracts/chat.openapi.yaml`, and `specs/004-real-time-chat/contracts/chat.ws_events.md`
- [X] T004 [P] Add dependency-boundary coverage proving F-004 consumes active F-001/F-002 memberships and F-005 realtime tickets without implementing ADR-010 invitations, LiveKit chat, or F-008 notifications in `backend/tests/contract/chat_dependency_boundaries_test.go`

**Gate**: T001–T004 are complete; the additive REST and WebSocket contracts are authoritative, dependency boundaries are proven, and docs are lint-clean.

---

## Phase 2: Foundational Chat Infrastructure

**Purpose**: Establish shared persistence, validation, media, observability, and realtime seams required by every story.

- [X] T005 Add fresh, upgrade, down, and reapply migration tests that preserve prior-feature data in `backend/tests/integration/real_time_chat_migration_test.go`
- [X] T006 Implement the five F-004 tables, constraints, Arabic normalization function, GIN/index support, and idempotency uniqueness in `backend/migrations/000018_real_time_chat.up.sql`
- [X] T007 Implement dependency-safe rollback of only F-004-owned objects in `backend/migrations/000018_real_time_chat.down.sql`
- [X] T008 [P] Add table-driven tests for exact-one-context, payload compatibility, text length, cursor, MIME, size, duration, and idempotency validation in `backend/internal/chat/validation_test.go`
- [X] T009 Define chat domain types, stable errors, state values, limits, and validation in `backend/internal/chat/models.go` and `backend/internal/chat/validation.go`
- [X] T010 Add repository integration tests for transactions, keyset ordering, current membership-period filtering, unordered DM pairs, and unique read/idempotency facts in `backend/internal/chat/repository_integration_test.go`
- [X] T011 Define all chat SQL as package-level constants, including authorization joins and `FOR UPDATE SKIP LOCKED` claims, in `backend/internal/chat/queries.go`
- [X] T012 Implement transaction-safe chat persistence and query methods in `backend/internal/chat/repository.go`
- [X] T013 [P] Add configuration/Compose tests for official-source MinIO `RELEASE.2025-10-15T17-29-55Z`, secret-free credentials, healthcheck, persistent volume, private chat bucket, required versioning, and bounded timeouts in `backend/internal/platform/config/chat_media_config_test.go` and `backend/tests/integration/chat_minio_compose_test.go`
- [X] T014 Build MinIO from its pinned official source tag in `docker/minio.Dockerfile`; add the service/volume/healthcheck to `docker-compose.yml`, secret-free variables to `.env.example`, chat media configuration to `backend/internal/platform/config/chat_media_config.go`, and approved `github.com/minio/minio-go/v7` dependency to `backend/go.mod` and `backend/go.sum`
- [X] T015 Add adapter tests for private object keys, sanitized metadata, versionless presigning, bucket-versioning enforcement, timeout propagation, 24-hour staged cleanup, and best-effort failed-finalization cleanup in `backend/internal/chat/media_store_test.go`
- [X] T016 Implement the narrow MinIO-backed media store, fail-fast versioned-bucket startup check, and 24-hour unattached cleanup in `backend/internal/chat/media_store.go` and `backend/internal/chat/media_cleanup.go`
- [X] T017 [P] Add tests that chat metrics and audit logs expose identifiers/outcomes but never bodies, filenames, keys, URLs, tokens, or session IDs in `backend/internal/platform/metrics/chat_metrics_test.go` and `backend/internal/platform/logging/chat_audit_test.go`
- [X] T018 Implement chat latency/outcome, denial, upload, outbox, reconnect, and search metrics plus redacted audit events in `backend/internal/platform/metrics/chat_metrics.go` and `backend/internal/platform/logging/chat_audit.go`
- [X] T019 [P] Add regression tests for per-client/session authorization immediately before write, circle-topic group delivery, direct authenticated-user DM delivery across different subscribed circles, revoked-session suppression, chat commands, and unchanged session-topic behavior in `backend/internal/realtime/hub_chat_test.go` and `backend/internal/realtime/types_test.go`
- [X] T020 Extend the generic hub with chat event constants, injectable per-write authorization, and direct eligible-user delivery seams without LiveKit or chat-domain imports in `backend/internal/realtime/types.go` and `backend/internal/realtime/hub.go`

**Gate**: Foundation tests pass; migration rollback is proven; no user story starts before this phase completes.

---

## Phase 3: User Story 1 — Participate in a Circle Group Chat (P1) — Core Checkpoint

**Goal**: Active members can load current-membership-period group history and exchange safe text messages without a live session.

**Independent test**: With no live session, load paginated history, send one valid text message, observe it once on another authorized client, and reject invalid or unauthorized requests without enumeration.

- [X] T021 [US1] Add service tests for active-circle membership-period history, deterministic `(sent_at,id)` pagination, plain-text validation, idempotent sends, and no-session independence in `backend/internal/chat/group_service_test.go`
- [X] T022 [US1] Implement group history and text-send authorization/business behavior in `backend/internal/chat/group_service.go`
- [X] T023 [P] [US1] Add REST contract tests for group list/send, required idempotency, `400/401/403/404/409/422/429` semantics, RBAC denial, rate limits, and response safety in `backend/tests/contract/chat_group_contract_test.go`
- [X] T024 [US1] Implement response-safe group list/send handlers using centralized HTTP constants in `backend/internal/chat/group_handler.go`
- [X] T025 [P] [US1] Add tests for atomic message/outbox insertion, five-attempt bounded delivery, audience rebuild plus per-client/session reauthorization, redacted projection, and parked-event replay in `backend/internal/chat/outbox_test.go`
- [X] T026 [US1] Implement chat outbox creation, claim, retry/backoff/jitter, parking, startup replay, and payload reload in `backend/internal/chat/outbox.go` and `backend/internal/chat/outbox_queries.go`
- [X] T027 [US1] Add effective-once `chat.message` projection tests for duplicate event IDs and currently authorized circle subscribers in `backend/internal/chat/realtime_projector_test.go`
- [X] T028 [US1] Implement group `chat.message` projection through the shared circle topic in `backend/internal/chat/realtime_projector.go`
- [X] T029 [US1] Define group route strings/wiring, dependencies, outbox lifecycle, and 30-per-minute user-and-circle limiter in `backend/internal/api/routes.go` and `backend/internal/api/router.go`; expose only composition-required aliases in `backend/cmd/api/routes.go` and wire them in `backend/cmd/api/main.go`
- [X] T030 [P] [US1] Add model/parser/API-client tests for safe text, cursor pagination, message-ID deduplication, and authenticated group list/send in `mobile/test/features/chat/data/chat_api_client_test.dart` and `mobile/test/features/chat/domain/chat_models_test.dart`
- [X] T031 [US1] Implement feature-local message models, protocol constants, and Dio group list/send calls in `mobile/lib/features/chat/domain/chat_models.dart`, `mobile/lib/features/chat/data/chat_protocol_constants.dart`, and `mobile/lib/features/chat/data/chat_api_client.dart`
- [X] T032 [US1] Add Riverpod controller tests for initial history, pagination, optimistic item replacement, duplicate realtime events, and safe unknown-event reconciliation in `mobile/test/features/chat/application/group_chat_controller_test.dart`
- [X] T033 [US1] Implement authoritative group history state, pagination, send confirmation, and message-ID deduplication in `mobile/lib/features/chat/application/group_chat_controller.dart` and `mobile/lib/features/chat/data/chat_realtime_client.dart`
- [X] T034 [US1] Add Arabic/English widget tests for escaped text, empty/overlong validation, deterministic message ordering, accessible error/status labels, and no-session operation in `mobile/test/widget/chat/group_chat_screen_test.dart`
- [X] T035 [US1] Implement the Arabic-first RTL-aware group thread, composer, message bubble, pagination, and circle navigation entry in `mobile/lib/features/chat/presentation/group_chat_screen.dart`, `mobile/lib/features/chat/presentation/chat_widgets.dart`, and `mobile/lib/features/circles/presentation/circle_detail_screen.dart`
- [X] T036 [US1] Add the no-live-session group history/send/realtime/deduplication acceptance flow in `mobile/integration_test/chat_group_flow_test.dart`

**Core checkpoint**: T001–T036 deliver the first independently usable slice. Continue through every remaining P1/P2 story for the approved F-004 MVP.

---

## Phase 4: User Story 2 — Send Reliably Across Connection Changes (P1)

**Goal**: Offline, retry, restart, reconnect, and redelivery paths converge on one durable message and one visible item.

**Independent test**: Queue while offline, restart/reconnect, repeat REST and WebSocket delivery, and verify the stable idempotency key yields one database row and one UI item.

- [X] T037 [P] [US2] Add encrypted pending-envelope storage tests for one-item keys, stable idempotency keys, restart reload, local attachment paths, edit, and discard in `mobile/test/features/chat/data/pending_message_store_test.dart`
- [X] T038 [US2] Implement pending-envelope persistence with the existing `flutter_secure_storage` dependency in `mobile/lib/features/chat/data/pending_message_store.dart`
- [X] T039 [US2] Add controller/realtime tests for pending→sent→delivered transitions, 1/2/4-second retry eligibility, terminal failures, reconnect history refresh, gaps, duplicates, and unknown events in `mobile/test/features/chat/application/chat_delivery_controller_test.dart` and `mobile/test/features/chat/data/chat_realtime_client_test.dart`
- [X] T040 [US2] Implement bounded retry, reconnect, authoritative reconciliation, and visible terminal-error edit/discard behavior in `mobile/lib/features/chat/application/chat_delivery_controller.dart` and `mobile/lib/features/chat/data/chat_realtime_client.dart`
- [X] T041 [P] [US2] Add backend integration coverage for concurrent same-key sends, materially different payload conflicts, accepted-retry rate accounting, outbox crash recovery, redelivery, and PostgreSQL failure rejection in `backend/tests/integration/chat_reliability_test.go`
- [X] T042 [US2] Add offline/restart/reconnect and duplicate REST/WebSocket acceptance coverage in `mobile/integration_test/chat_offline_recovery_test.dart`

---

## Phase 5: User Story 3 — Share Practice Media (P1)

**Goal**: Members can record and share authorized voice, JPEG/PNG, and PDF attachments through renewable private links.

**Independent test**: Record/preview/send/play a compliant voice note, send compliant image/PDF files, renew links, and reject every MIME, size, duration, ownership, context, and upload-rate violation.

- [X] T043 [P] [US3] Add upload-service tests for magic-byte MIME plus parse validation, voice 300s/20MB, image 5MB, PDF 10MB, 10 successfully staged uploads/hour/user across devices, uploader/context binding, 24-hour abandoned cleanup, reauthorization, and legacy-unbound-key rejection in `backend/internal/chat/upload_service_test.go`
- [X] T044 [US3] Implement staged upload, server validation, group/DM context binding, attach-once semantics, 24-hour inaccessible-stage cleanup, and seven-day renewal authorization in `backend/internal/chat/upload_service.go`
- [X] T045 [P] [US3] Add upload/media-renewal contract tests for auth/session/RBAC denials, route-specific 21 MB cap vs global 1 MiB cap, `413/415/422/429` failures, 60-second timeout, non-enumerating errors, sanitized filenames, and response safety in `backend/tests/contract/chat_media_contract_test.go`
- [X] T046 [US3] Implement additive voice/image/file upload and media-link renewal handlers with route-specific 21 MB body limits while preserving the global 1 MiB default in `backend/internal/chat/upload_handler.go`, `backend/internal/chat/media_handler.go`, and `backend/internal/api/router.go`
- [X] T047 [US3] Add real-MinIO integration tests for private objects, supported media, expired/renewed versionless URLs, unauthorized renewal, and failed database-finalization cleanup in `backend/tests/integration/chat_media_test.go`
- [X] T048 [P] [US3] Add mobile API/recorder tests for `record` permission/interruption/amplitude streams, `just_audio` preview/playback failures, native picker cancellation, codec-neutral supported formats, duration/size limits, upload progress, and renewal in `mobile/test/features/chat/data/chat_media_api_test.dart` and `mobile/test/features/chat/application/voice_note_controller_test.dart`
- [X] T049 [US3] Add `record ^7.1.1`, `just_audio ^0.10.6`, `image_picker ^1.2.3`, and `file_picker ^10.3.10` (approved compatibility deviation from planned ^12.2.0; ADR-022) to `mobile/pubspec.yaml`/`mobile/pubspec.lock`; implement media API calls and recording/playback state in `mobile/lib/features/chat/data/chat_media_api.dart` and `mobile/lib/features/chat/application/voice_note_controller.dart`
- [X] T050 [US3] Add Arabic/English accessible widget tests for recording duration/waveform, preview/discard/send, image preview, PDF action, upload errors, and non-color-only progress in `mobile/test/widget/chat/chat_media_widgets_test.dart`
- [X] T051 [US3] Implement voice recording with amplitude-drawn waveform, foreground preview/playback, native JPEG/PNG and PDF picking, playback/download, and renewable-link UI in `mobile/lib/features/chat/presentation/chat_media_widgets.dart`
- [X] T052 [US3] Add voice/image/PDF happy paths and all server-enforced limit/authorization boundaries in `mobile/integration_test/chat_media_flow_test.dart`

---

## Phase 6: User Story 8 — Preserve Access Boundaries Through Lifecycle Changes (P1)

**Goal**: Session revocation, removal, rejoin, and archival immediately change access while permitted retained history remains independent of live sessions.

**Independent test**: Revoke a device session, remove/rejoin a member, archive a circle, and verify retained reads/search/media plus denial of every archived mutation and all removed-member realtime access.

- [X] T053 [P] [US8] Add integration coverage for missing/invalid/revoked/mismatched sessions, removal, rejoin membership periods, archived retained history/search/play, explicit archived mark-read denial, all other archived mutations, per-write realtime cutoff, and non-enumerating denial responses in `backend/tests/integration/chat_lifecycle_security_test.go`
- [X] T054 [US8] Apply current-session, membership-period, removal, and archived read-only checks consistently across chat services and realtime projection in `backend/internal/chat/authorizer.go`, `backend/internal/chat/group_service.go`, `backend/internal/chat/upload_service.go`, and `backend/internal/chat/realtime_projector.go`
- [X] T055 [P] [US8] Add controller/widget tests for immediate access loss, new membership-period history, archived read/search/play, disabled mutations, and identical in/out-of-session behavior in `mobile/test/features/chat/application/chat_lifecycle_controller_test.dart` and `mobile/test/widget/chat/archived_chat_screen_test.dart`
- [X] T056 [US8] Implement lifecycle refresh, access-loss state, archived read-only controls, and session-shell-independent navigation in `mobile/lib/features/chat/application/group_chat_controller.dart`, `mobile/lib/features/chat/presentation/group_chat_screen.dart`, and `mobile/lib/features/sessions/presentation/session_room_screen.dart`
- [X] T057 [US8] Add end-to-end removal/rejoin/archive/revoked-session behavior with no F-003, F-006, or F-008 dependency in `mobile/integration_test/chat_lifecycle_flow_test.dart`

**P1 checkpoint**: T001–T057 complete all P1 stories.

---

## Phase 7: User Story 4 — Use an Authorized Direct Conversation (P2)

**Goal**: One unordered-pair DM is available only for current teacher–student or supervisor–student relationships in at least one shared active circle.

**Independent test**: Exercise both directions of allowed role pairs, all denied role/circle states, multi-circle media authorization, loss of the last qualifying relationship, and complete-history restoration.

- [X] T058 [P] [US4] Add repository/service tests for unordered-pair history, allowed role pairs in both directions, every denied pair, any-qualifying-circle media, direct authenticated-user realtime delivery when pair members subscribe to different qualifying circles, last-circle revocation, and full-history restoration in `backend/internal/chat/direct_service_integration_test.go` and `backend/internal/chat/realtime_projector_test.go`
- [X] T059 [US4] Implement current-role/shared-active-circle DM list/send/delete/read/upload/renew authorization and pair-history queries in `backend/internal/chat/direct_service.go`, `backend/internal/chat/repository.go`, and `backend/internal/chat/queries.go`
- [X] T060 [P] [US4] Add DM contract tests for list/send/own-delete/read/media operations, required idempotency, RBAC matrix denials, cross-circle non-enumeration, rate limits, and response safety in `backend/tests/contract/chat_direct_contract_test.go`
- [X] T061 [US4] Implement DM handlers, per-write-reauthorized direct-user realtime projection, pair rate-limit keys, and route strings/wiring in `backend/internal/chat/direct_handler.go`, `backend/internal/chat/realtime_projector.go`, `backend/internal/api/routes.go`, and `backend/internal/api/router.go`
- [X] T062 [P] [US4] Add mobile DM model/API/controller/widget tests for eligibility changes, pair-history restoration, media continuity across qualifying circles, and safe denial UI in `mobile/test/features/chat/application/direct_chat_controller_test.dart` and `mobile/test/widget/chat/direct_chat_screen_test.dart`
- [X] T063 [US4] Implement direct-chat entry from an eligible shared-circle member context, the direct controller, and Arabic-first thread—without an uncontracted inbox/list endpoint—in `mobile/lib/features/chat/application/direct_chat_controller.dart`, `mobile/lib/features/chat/presentation/direct_chat_screen.dart`, and `mobile/lib/features/circles/presentation/circle_members_screen.dart`
- [X] T064 [US4] Add both allowed role pairs, all prohibited pairs, cross-circle denial, last-circle loss, multi-circle media, and restored-history acceptance coverage in `mobile/integration_test/chat_direct_flow_test.dart`

---

## Phase 8: User Story 5 — Understand Delivery, Reading, and Typing (P2)

**Goal**: Users see truthful pending/sent/delivered/read state and ephemeral authorized typing indicators.

**Independent test**: Drive a message through all four states, record duplicate reads, and verify typing start/stop/expiry without durable history or unauthorized audience leakage.

- [X] T065 [P] [US5] Add service/repository tests for idempotent visible-message non-sender reads, sender-only currently authorized `read_receipts`, group headline state, sender-targeted events, pre-join/post-removal/archived denial, restored-DM facts, and non-persisted five-second typing in `backend/internal/chat/presence_service_test.go`
- [X] T066 [US5] Implement read transactions, headline/detail projections, and transient typing authorization in `backend/internal/chat/presence_service.go` and `backend/internal/chat/repository.go`
- [X] T067 [P] [US5] Add WebSocket/REST contract tests for sender-only `read_receipts`, group/direct mark-read, archived `409`, server-only `delivered/read`, `chat.message_read`, `cmd.chat.typing`, `chat.typing`, command rate limits, malformed context, RBAC denial, expiry, and response safety in `backend/tests/contract/chat_presence_contract_test.go`
- [X] T068 [US5] Implement read handlers, sender-targeted outbox delivery, and authorized typing command/broadcast handling in `backend/internal/chat/presence_handler.go`, `backend/internal/chat/realtime_projector.go`, and `backend/internal/realtime/hub.go`
- [X] T069 [P] [US5] Add mobile tests for all four delivery states, group read details, sender-own-read exclusion, duplicate facts, typing stop loss, and five-second expiry in `mobile/test/features/chat/application/chat_presence_controller_test.dart` and `mobile/test/widget/chat/chat_status_test.dart`
- [X] T070 [US5] Implement read submission/details and non-color-only status/typing projections in `mobile/lib/features/chat/application/chat_presence_controller.dart` and `mobile/lib/features/chat/presentation/chat_status_widgets.dart`
- [X] T071 [US5] Add pending→sent→delivered→read and typing start/stop/expiry acceptance coverage for group and DM in `mobile/integration_test/chat_presence_flow_test.dart`

---

## Phase 9: User Story 6 — Reply, Search, and Find Important Messages (P2)

**Goal**: Authorized users can reply safely, search retained group history, and manage a concurrency-safe five-message pinned bar.

**Independent test**: Reply within one conversation, search Arabic/Latin text, pin five messages, reject concurrent sixth pins and unauthorized actors, then verify deletion/archival projections.

- [X] T072 [P] [US6] Add repository/service tests for same-conversation replies, deleted/missing/cross-context rejection, safe previews, defined Arabic normalization/prefix ordering, membership-period search, pinned retrieval order, and concurrent pin/unpin/delete serialization on the circle row in `backend/internal/chat/discovery_service_test.go`
- [X] T073 [US6] Implement reply projection, defined PostgreSQL normalized full-text search, dedicated pinned retrieval, and circle-row-locked pin/unpin/delete behavior in `backend/internal/chat/discovery_service.go`, `backend/internal/chat/repository.go`, and `backend/internal/chat/queries.go`
- [X] T074 [P] [US6] Add search/pinned-list/pin contract tests for archived reads, DM exclusion, deleted content, five-item/order guarantees, sixth-pin conflict, student/non-member RBAC denial, and response safety in `backend/tests/contract/chat_discovery_contract_test.go`
- [X] T075 [US6] Implement search and pin/unpin handlers plus centralized routes in `backend/internal/chat/discovery_handler.go`, `backend/internal/api/routes.go`, and `backend/internal/api/router.go`
- [X] T076 [P] [US6] Add mobile controller/widget tests for reply previews, deleted-target redaction, Arabic/Latin search, pinned bar ordering, five-pin conflict, and archived search in `mobile/test/features/chat/application/chat_discovery_controller_test.dart` and `mobile/test/widget/chat/chat_discovery_widgets_test.dart`
- [X] T077 [US6] Implement reply composer/preview, search results, and pinned bar flows in `mobile/lib/features/chat/application/chat_discovery_controller.dart` and `mobile/lib/features/chat/presentation/chat_discovery_widgets.dart`
- [X] T078 [P] [US6] Add reproducible 10-circle/50-user/10,000-message-per-circle fixtures with 10% deletion, two membership periods, 100 warm-ups, 1,000 samples, and p95 ≤2-second history/search assertions in `backend/tests/performance/chat_fixture_test.go` and `backend/tests/performance/chat_history_search_performance_test.go`
- [X] T079 [US6] Add reply/search/pin/unpin/deletion/archive acceptance coverage in `mobile/integration_test/chat_discovery_flow_test.dart`

---

## Phase 10: User Story 7 — Moderate Messages Safely (P2)

**Goal**: Senders and teachers can soft-delete within their authority while deleted content and media are revoked everywhere and teacher actions remain durably auditable.

**Independent test**: Exercise timely/late/concurrent self-delete and teacher delete, then prove absence from every projection, immediate versionless media revocation, safe crash reconciliation, and exactly-once effective teacher audit.

- [X] T080 [P] [US7] Add service/repository tests for authoritative 10-minute self-delete, late conflict, current-teacher group deletion, DM own-delete, idempotent races, and effective teacher audit facts in `backend/internal/chat/moderation_service_test.go`
- [X] T081 [US7] Implement soft-delete transactions, server-time enforcement, teacher authorization, and append-only moderation audit persistence in `backend/internal/chat/moderation_service.go`, `backend/internal/chat/repository.go`, and `backend/internal/chat/queries.go`
- [X] T082 [P] [US7] Add real-MinIO integration tests for immediate versionless revocation, retained prior bytes, marker failure rejection, active-message restoration by removing only the latest internal marker after marker-before-commit crash, deleted-message marker repair, and unauthorized renewal denial in `backend/tests/integration/chat_media_revocation_test.go`
- [X] T083 [US7] Implement fail-closed marker-before-database ordering and reconciliation that removes only the latest matching internal marker for active messages or creates a missing marker for deleted messages in `backend/internal/chat/media_store.go` and `backend/internal/chat/media_reconciler.go`
- [X] T084 [P] [US7] Add group/DM delete contract tests for sender/teacher RBAC, non-teacher and non-member denial, deadline conflict, idempotency, audit response safety, and hidden content/key/URL fields in `backend/tests/contract/chat_moderation_contract_test.go`
- [X] T085 [US7] Implement delete handlers, routes, `chat.message_deleted` outbox events, and deleted-content filtering across history/search/pins/replies/media in `backend/internal/chat/moderation_handler.go`, `backend/internal/chat/realtime_projector.go`, `backend/internal/api/routes.go`, and `backend/internal/api/router.go`
- [X] T086 [P] [US7] Add mobile controller/widget tests for delete authority/deadline, conflict recovery, duplicate deletion events, media removal, pin removal, and reply-preview redaction in `mobile/test/features/chat/application/chat_moderation_controller_test.dart` and `mobile/test/widget/chat/chat_moderation_test.dart`
- [X] T087 [US7] Implement delete actions and deletion-event projection cleanup in `mobile/lib/features/chat/application/chat_moderation_controller.dart` and `mobile/lib/features/chat/presentation/chat_widgets.dart`
- [X] T088 [US7] Add sender/teacher deletion, race, audit, projection redaction, and media-revocation acceptance coverage in `mobile/integration_test/chat_moderation_flow_test.dart`

**P2 checkpoint**: T058–T088 complete all P2 stories. There are no P3 stories in F-004.

---

## Phase 11: Polish, Cross-Cutting Verification, and Review

**Purpose**: Prove complete security, reliability, performance, compatibility, and release readiness without expanding MVP scope.

- [X] T089 [P] Add an architecture-boundary contract test proving no chat LiveKit/Firebase Messaging imports, no notification triggers, no global roles, and no second socket transport in `backend/tests/contract/chat_architecture_boundary_test.go` and `mobile/test/features/chat/chat_architecture_boundary_test.dart`
- [X] T090 [P] Add integration coverage for redacted audit/metrics, upload/outbox/search failure attribution, backlog/parking, and reconnect recovery counters in `backend/tests/integration/chat_observability_test.go`
- [X] T091 [P] Add the shared fixed fixture's 1,000-sample p95 ≤2-second commit-to-client delivery test plus intentional realtime-suppression REST recovery run in `backend/tests/performance/chat_delivery_performance_test.go`
- [X] T092 Run focused Go race, security, contract, integration, migration, and fixed-fixture performance suites from `backend/`; resolve scoped defects in `backend/` and keep immutable commands in `specs/004-real-time-chat/quickstart.md`
- [X] T093 Run `$docs-guard`, Spectral, canonical/feature parity, link checks, and secret scanning; resolve documentation-only defects in `docs/contracts/openapi.yaml`, `docs/contracts/ws_events.md`, `docs/engineering/architecture/ARCHITECTURE.md`, and `specs/004-real-time-chat/`
- [X] T094 Run full Go unit, contract, integration, coverage, lint, format, and race gates from `backend/` and resolve scoped failures in `backend/`
- [X] T095 Run Flutter unit/widget, per-file Linux integration, analyze, and format gates from `mobile/`; verify Arabic/RTL and LTR accessibility and resolve scoped failures in `mobile/`
- [X] T096 Complete Tech Lead review plus Karim's mandatory manual deep review of Firebase authentication, RBAC, deletion, MinIO/upload, response safety, and rollback boundaries for `backend/internal/chat/`, `backend/internal/realtime/`, `backend/internal/api/`, `backend/migrations/000018_real_time_chat.up.sql`, and `backend/migrations/000018_real_time_chat.down.sql`; record approval in the GitHub PR review, not `specs/004-real-time-chat/checklists/requirements.md`

---

## Acceptance-Criteria Traceability

| Acceptance criterion | Implementation tasks | Test tasks |
|---|---|---|
| US1-AC1 membership-period history | T022, T033 | T021, T030, T032, T036 |
| US1-AC2 safe text stored once | T022, T024, T029, T031 | T021, T023, T030, T036 |
| US1-AC3 effective-once online event | T026, T028, T033 | T025, T027, T032, T036 |
| US1-AC4 no live-session dependency | T020, T022, T035 | T004, T021, T034, T036 |
| US2-AC1 offline pending with stable key | T038, T040 | T037, T039, T042 |
| US2-AC2 reconnect retry with same key | T038, T040 | T039, T041, T042 |
| US2-AC3 repeated requests return one message | T012, T022, T026 | T010, T021, T041, T042 |
| US2-AC4 reconnect/unknown/duplicate reconciliation | T040 | T039, T041, T042 |
| US3-AC1 record/waveform/preview/discard/send | T049, T051 | T048, T050, T052 |
| US3-AC2 300s/20MB voice and renewable playback | T044, T046, T049, T051 | T043, T045, T047, T048, T052 |
| US3-AC3 JPEG/PNG up to 5MB | T044, T046, T049, T051 | T043, T045, T047, T052 |
| US3-AC4 PDF up to 10MB | T044, T046, T049, T051 | T043, T045, T047, T052 |
| US3-AC5 invalid/oversized/unauthorized rejection | T044, T046 | T043, T045, T047, T052 |
| US8-AC1 identity/session denials | T054 | T053, T057 |
| US8-AC2 removal revokes group/DM/realtime | T054, T056 | T053, T055, T057 |
| US8-AC3 archived retained reads/search/play | T054, T056 | T053, T055, T057 |
| US8-AC4 archived mutations denied | T054, T056 | T053, T055, T057 |
| US8-AC5 session-shell independence | T056 | T004, T053, T055, T057 |
| US4-AC1 teacher–student both directions | T059, T061, T063 | T058, T060, T062, T064 |
| US4-AC2 supervisor–student both directions | T059, T061, T063 | T058, T060, T062, T064 |
| US4-AC3 disallowed role pairs | T059, T061 | T058, T060, T064 |
| US4-AC4 no qualifying shared circle | T059, T061 | T058, T060, T064 |
| US4-AC5 last qualifying relationship lost | T059, T061, T063 | T058, T060, T062, T064 |
| US4-AC6 complete pair history restored | T059, T063 | T058, T062, T064 |
| US5-AC1 pending state | T038, T040, T070 | T037, T039, T069, T071 |
| US5-AC2 sent state | T040, T070 | T039, T069, T071 |
| US5-AC3 delivered state | T040, T070 | T039, T069, T071 |
| US5-AC4 DM read update | T066, T068, T070 | T065, T067, T069, T071 |
| US5-AC5 group read headline/detail/idempotency | T066, T068, T070 | T065, T067, T069, T071 |
| US5-AC6 typing audience/expiry/non-persistence | T066, T068, T070 | T065, T067, T069, T071 |
| US6-AC1 safe same-conversation reply | T073, T075, T077 | T072, T074, T076, T079 |
| US6-AC2 retained-circle search boundaries | T073, T075, T077 | T072, T074, T076, T078, T079 |
| US6-AC3 authorized pin below limit | T073, T075, T077 | T072, T074, T076, T079 |
| US6-AC4 reject sixth pin then allow replacement | T073, T075, T077 | T072, T074, T076, T079 |
| US6-AC5 student/non-member pin denial | T073, T075 | T072, T074, T079 |
| US7-AC1 timely sender soft-delete | T081, T085, T087 | T080, T084, T086, T088 |
| US7-AC2 late self-delete conflict | T081, T085, T087 | T080, T084, T086, T088 |
| US7-AC3 teacher delete with durable audit | T081, T085 | T080, T084, T088 |
| US7-AC4 total projection/media revocation | T083, T085, T087 | T082, T084, T086, T088 |

## Success-Criteria Traceability

| Success criterion | Primary proof tasks |
|---|---|
| SC-001 complete requirement/acceptance mapping | T002–T004, T021–T096, this traceability table |
| SC-002 exactly one durable/visible message | T021, T025, T027, T032, T039, T041, T042 |
| SC-003 authorization denial matrix | T023, T045, T053, T058, T060, T067, T074, T084 |
| SC-004 validation and limit rejection | T008, T023, T043, T045, T072, T074, T080, T084 |
| SC-005 history/search performance | T078, T094 |
| SC-006 online delivery and recovery performance | T091, T094, T095 |
| SC-007 deletion exclusion and revocation | T080–T088 |
| SC-008 independent complete group workflow | T004, T036, T052, T057, T089 |
| SC-009 Arabic/LTR usability and safe rendering | T034, T050, T055, T062, T069, T076, T086, T095 |
| SC-010 no unresolved/global-role/duplicate-transport coupling | T004, T089, T093, T096 |

## Dependencies and Critical Chain

- Governance gate: T001 → T002 → T003.
- Shared foundation: T003 → T005 → T006/T007 → T010 → T011 → T012; T008 → T009; T013 → T014 → T015 → T016; T017 → T018; T019 → T020.
- Core-slice chain: governance → foundation → T021 → T022 → T024 → T029 → T031 → T033 → T035 → T036.
- Remaining P1 order: US1 → US2; US1 + media foundation → US3; US1 + authorization foundation → US8. US2, US3, and US8 may proceed in parallel after US1 if shared-file ownership is scheduled.
- P2 order: US8 → US4; US2 → US5; US3 + US4 + US5 → US6; US3 + US4 + US6 → US7.
- Release chain: all story checkpoints → T089–T091 → T092–T095 → T096.
- External dependency: F-001, F-002, F-003, and F-005 are declared complete, but T004 verifies the consumed behavior. ADR-010 invitation-role implementation remains F-002-owned and outside F-004; invite code/link generation and sharing remain intact.

## Parallel Execution Examples

- After T003: run T005, T008, T013, T017, and T019 concurrently because they touch distinct migration/domain/config/observability/realtime test files.
- After Phase 2: start T021/T023/T025 and T030 concurrently; implementations follow their respective failing tests.
- After US1: US2 mobile persistence, US3 backend media validation, and US8 lifecycle tests can proceed concurrently when shared chat files have one scheduled owner.
- In each P2 story: backend service tests, contract tests, and mobile tests marked `[P]` can start together; shared repository/router/controller implementation remains sequential.
- Before release: T089–T091 can run concurrently; T092–T096 remain ordered verification/review gates.

## Implementation Strategy

1. Complete Phase 1 and stop if ADR-021 is not accepted or contracts diverge.
2. Complete Phase 2 once; do not duplicate auth, membership, realtime, rate-limit, media, or observability infrastructure inside stories.
3. Deliver and review the core US1/T036 checkpoint without treating it as the full product MVP.
4. Complete every remaining P1 story, then every P2 story; together they are the approved F-004 MVP. No P3 work exists.
5. Use `/speckit.analyze` before implementation, then `/speckit.implement` with test-first execution and task checkboxes updated only after fresh evidence.

## Follow-up: no live chat after archiving (identified 2026-12-19)

Karim decided on 2026-12-19 that an archived circle gets no live updates and no push except the archive notice. This replaces the earlier choice to keep delivering committed messages live to members of an archived circle.

- [X] T097 (senior-golang-developer) Recheck the archive state before every live write of a group `chat.message`, `chat.message_deleted` or `chat.message_read` (`authorizeCircleDelivery` in `backend/internal/chat/realtime_projector.go`). Write a red test first. Verify: nothing reaches an open socket after archiving, including an event whose first delivery failed; a failed lookup is still retried; direct messages and REST reads are unchanged.

**2026-12-19 evidence for T097 and F-008 T069:** The archived-circle cases and the eight newly covered push types failed before the change and pass after it; the hand-command wiring test fails when the recipient check is replaced by allow-all. On a disposable PostgreSQL 16 migrated through `000024`, the Go unit, contract and integration suites passed (packages run serially), aggregate coverage is 81.3%, SC-006 p95 is 16 ms and SC-008 p95 is 32 ms with one client. `golangci-lint`, gofmt and gitleaks are clean. The contract suite also passed in a Linux container, as the new CI step runs it. Not run: 10 chat-media cases skipped for missing prerequisites, the race detector, many-client load, Flutter and Spectral (no mobile or OpenAPI change). The independent review is recorded with F-002 T091–T092.

## Follow-up: plan-vs-code gaps (audit 2026-12-22)

- [X] T098 (senior-golang-developer) Send `media_type` and `media_size` on every message with an attachment, as `docs/contracts/openapi.yaml` documents (`backend/internal/chat/`). Check `deleted_at` the same way: send it on a deleted message or remove it from the contract. Write the failing contract test first. No mobile change. (audit G-25)
- [X] T099 (senior-golang-developer, senior-flutter-mobile-engineer) Built by the live-room session after F-020 merges, one PR per feature; skip a task F-020 already delivered and record that as its evidence. Send `sender_name` on every group message and on the reply preview, as `docs/contracts/openapi.yaml` documents (`backend/internal/chat/group_handler.go`), and show it instead of the "member" fallback in `chat_widgets.dart`. Erased people keep the existing erased-name rule. Contract test first. (FR-005; audit G-05) Evidence (2026-12-22, branch `004-chat-completion`): every message and reply preview carries `sender_name` from `historysql.PersonName` (null for an erased person whose name was not kept, "Member" without a name), and OpenAPI marks it nullable. Live chat events stay name-free (SR-006); the app borrows a name history already gave. A reply bubble quotes its target with the target sender's name. Tests: `TestChatGroupSenderNameContract`, `TestGroupService_NamesSendersOnHistoryAndReplies`, `chat_message_bubble_test.dart` (T099, RTL and LTR), `group_chat_controller_test.dart` (live message name).
- [X] T100 (senior-flutter-mobile-engineer) Built by the live-room session after F-020 merges, one PR per feature; skip a task F-020 already delivered and record that as its evidence. Give direct chat the same composer as group chat: voice, image, PDF and reply (`ChatMediaComposerBar`). The backend already supports them. Widget tests in Arabic and English, and update the integration and visual tests for the screen. (FR-017, FR-023, FR-025; audit G-06) Evidence (2026-12-22, branch `004-chat-completion`): `ChatMediaComposerBar.direct` with peer-keyed voice and attachment providers; long press chooses a reply target, which can be cancelled, and a text send becomes a reply. The media bar stays mounted while typing, and a live message keeps the name, reply and media history gave it. Media replies stay unsupported, as in group chat. Tests: `direct_chat_screen_test.dart` (T100, RTL and LTR), `direct_chat_controller_test.dart` (T100: reply, live echo keeps name and reply, deleted target redacted), `integration_test/chat_presence_flow_test.dart`, and `tool/chat_visual_journey_test.dart` (`direct_chat_reply_*`).
- [X] T101 (senior-flutter-mobile-engineer) Built by the live-room session after F-020 merges, one PR per feature; skip a task F-020 already delivered and record that as its evidence. Show the sender of a group message who read it and when, from the read data `chat_presence_controller.dart` already collects. Only the sender sees it (Karim, 2026-12-20). Widget tests in Arabic and English. (FR-014; audit G-19) Evidence (2026-12-22, branch `004-chat-completion`): on the sender's own group message the "Read" mark opens a small menu of who read it and when, from history receipts merged with live read events; names come from the circle members, and anyone else is "Member". Tests: `chat_message_bubble_test.dart` (T101, RTL and LTR, nobody else sees it), `group_chat_screen_test.dart` (T101, RTL and LTR), `chat_presence_controller_test.dart` (T101 merge).

## Follow-up: report and block before store submission (Karim, 2026-12-22)

- [X] T102 (senior-golang-developer, senior-flutter-mobile-engineer) Let a person report a group or direct message, or a person, with a long press and a short reason; store the report for staff review (no new public endpoint for reading reports; an audited server command or log is enough for the pilot). Let a person block someone: the blocker stops seeing that person's messages in group chat, and direct messages between them stop in both directions. Unblock from the same place. Teachers and supervisors keep removing members. Needs an ADR for the new tables. Arabic-first, RTL. Unit, contract, integration and widget tests; attack review with store-compliance. Release gate before store submission (OQ-072, SP-012; Apple 1.2, Google Play UGC). Evidence (2026-12-23, branch `004-chat-report-block`): tables `user_blocks` and `chat_reports` (migration 000039, ADR-042); `POST /reports`, `GET /users/me/blocks`, `PUT`/`DELETE /users/me/blocks/{userId}` in openapi.yaml. A block hides the blocked person's group messages from the blocker in history, search, pins, reply quotes, live events, typing, notices and media renewal; direct history, send, reply, delete, read receipts, uploads and media stop both ways through the one pair check. Unblock restores all; erasure removes both tables' rows. App: a long press on someone else's message opens a small menu (reply, report the message, report the person, block); the direct chat bar offers report and block; the group chat bar lists blocked people to unblock. Tests: `internal/chat/safety_integration_test.go`, `realtime_projector_test.go`, `upload_service_test.go`, `tests/contract/chat_safety_contract_test.go`, `internal/auth/erasure_inventory_integration_test.go`, `mobile/test/widget/chat/chat_report_block_test.dart` (RTL and LTR), `mobile/test/contract/openapi_requests_test.dart`. Gates green locally: Go unit, contract, integration (throwaway database), golangci-lint 2.12.2, gofmt, Spectral, gitleaks, `flutter analyze`, `flutter test test`, Dart format. Attack review: backend security and Flutter/UX found no Must fix; store compliance lists release items (response time, terms, contact, child safety, reports outside chat), recorded under SP-012. No device run in this task.

## Follow-up: store-submission gates for reports (Karim, 2026-12-23)

- [X] T103 (senior-golang-developer) Alert staff when a chat report has waited 24 hours unreviewed, so every report is handled within 48 hours (OQ-073). Follow the erasure alert pattern: a gauge on `/metrics` and a documented alert in DEPLOYMENT.md 7.4, with the 48-hour commitment in 7.7. No column changes.
  - Evidence 2026-12-23: `chat.ReportWatch` (`backend/internal/chat/report_watch.go`) counts open reports at startup and every 15 minutes from the partial index on open reports; `metrics.ReportMetrics` holds `OverdueReports`, `OldestOpenSeconds` and `LastMeasuredUnix`, served under `reports` on `/metrics` (`internal/api/router.go`, wired in `cmd/api/main.go`). Tests: `TestSafety_ReportWatchMeasuresOverdueReports` (integration: fresh, reviewed and 30-hour reports), `TestReportMetrics_*` (unit), `TestRouter_MetricsHandler_RequiresBearerToken` (reports summary). DEPLOYMENT.md 7.4 alerts on `reports.OverdueReports` above 0 and on a stale `reports.LastMeasuredUnix`.
- [X] T104 (senior-flutter-mobile-engineer) Let a person report or block someone from the circle member list and from the live room's people list, with the same sheet and routes as chat (OQ-075). No API change.
  - Evidence 2026-12-23: `ChatPersonSafetyMenu` (`mobile/lib/features/chat/presentation/chat_safety_widgets.dart`) offers report, and block or unblock; it reads the block list only when opened, so screens that show it do not need the chat controller. `CircleMembersScreen` shows it beside every other member; the live room shows it beside every other person for students, and adds report and block to the teacher's participant menu (`room_views.dart`). Widget tests in Arabic and English: `test/widget/chat/person_safety_menu_test.dart`, `circle_members_screen_test.dart` (T104 cases), `session_room_moderation_test.dart` (T104 cases). No device run; the visual suites were not run (no emulator in this session).
  - Review fixes 2026-12-23 (attack review): the teacher's participant menu offers unblock for a person already blocked, and report and block stay usable while the room reconnects (only ask-to-speak, remove and mute wait for it). Test: `session_room_moderation_test.dart` 'T104: a teacher is offered unblock for a person they blocked'. The reconnect change has no test of its own.
- [X] T105 (senior-golang-developer) Keep a report for staff when the person who made it is erased, without their ID and note; still delete reports about an erased person (OQ-077). Check every earlier erasure and retention decision first (Karim's condition), amend ADR-042, and update the erasure inventory.
  - Evidence 2026-12-23: no conflict with OQ-056, OQ-069, OQ-071, OQ-072, ADR-024, ADR-035 or ADR-042 (recorded in the ADR-042 amendment). Migration `000041_keep_reports_after_reporter_erasure` makes `chat_reports.reporter_user_id` nullable with a check that an anonymous report has no note; its down migration refuses while such reports exist. Up, down 1, up: clean. `EraseMessagesAndUploads` deletes reports about the person and clears `reporter_user_id` and `note` on theirs. Tests: `TestSafety_ErasureRemovesBlocksAndReportsAndKeepsTheirReportsAnonymous`, `TestErasureInventory_CoversEveryColumn` (integration).
  - Review fixes 2026-12-23 (attack review): the account deletion screen lists, under what is kept, reports the person made, without their name or note (`account_closure_confirm_screen.dart`, test 'says that reports the person made are kept without them' in `account_closure_test.dart`). ADR-042 and DEPLOYMENT.md 7.7 now say the `chat.report` audit line links a report to its reporter until logs are deleted after 90 days, how staff hide a reported direct message, and that open reports about a closed account are handled before its erasure date.
