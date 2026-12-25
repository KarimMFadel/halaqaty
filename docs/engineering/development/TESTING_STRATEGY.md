# Testing Strategy

Halaqaty testing strategy for a solo developer with AI agent assistance. Optimizes for confidence in the paths that matter most (auth, queue, payments) while keeping the total test maintenance burden manageable.

## Testing Pyramid

```mermaid
graph TD
    E2E["🔺 E2E Tests\n~5% of total\nCritical user journeys only\n(auth · queue · session flow)\nSlow · brittle · high value"]
    INT["🔷 Integration Tests\n~35% of total\nDB + HTTP + WebSocket\nEvery API endpoint\nEvery WS event handler"]
    UNIT["🔵 Unit Tests\n~60% of total\nPure business logic\nNo DB · No HTTP\nFast · reliable · cheap"]

    E2E --> INT --> UNIT

    style E2E fill:#ffebee,stroke:#f44336,stroke-width:2px
    style INT fill:#fff3e0,stroke:#FF9800,stroke-width:2px
    style UNIT fill:#e8f5e9,stroke:#4CAF50,stroke-width:2px
```

**Ratio target:** ~60% unit · ~35% integration · ~5% E2E

---

## Go Backend Tests

### Unit Tests

**Coverage target:** ≥80% for business logic packages

Packages to unit-test thoroughly:

| Package | What to Test |
|---------|-------------|
| `backend/internal/queue` | Queue ordering, round management, grade submission, idempotency |
| `backend/internal/auth` | JWT validation, role extraction, permission checks |
| `backend/internal/schedule` | Timezone conversion, recurrence calculation, next-occurrence logic |
| `backend/internal/notifications` | FCM payload construction, device token selection |

**Rules:**
- No database in unit tests — mock the repository interface
- No HTTP in unit tests — test service layer directly
- Table-driven tests are the default pattern

```go
func TestQueueService_AddStudent(t *testing.T) {
    cases := []struct {
        name    string
        given   QueueState
        student StudentID
        want    []QueueEntry
        wantErr error
    }{
        // ...
    }
    for _, tc := range cases {
        t.Run(tc.name, func(t *testing.T) { ... })
    }
}
```

---

### Integration Tests

**Tool:** Go tests with `-tags=integration` against the PostgreSQL 16 in `DATABASE_URL`. Without it they skip.

**Coverage target:** All HTTP handlers + all WebSocket event handlers

**What to test:**

- Full request → handler → service → DB → response cycle
- All error codes and HTTP status codes documented in `openapi.yaml`
- WebSocket event delivery after state-changing REST calls
- Database constraint violations (duplicate invite codes, FK violations, etc.)
- Migration up/down cycle: `migrate up` from zero should produce the expected schema

**Test database setup:** most tests create their own schema, apply the migrations they need from `backend/migrations/`, and drop the schema at the end. The notification tests need a database that is already migrated, as in CI.

---

### Contract Tests

The `openapi.yaml` spec is the contract. After any handler change:

1. Run `npx @redocly/cli lint docs/contracts/openapi.yaml` — zero errors required
2. Run integration tests with request/response validation against the OpenAPI spec

**Tool:** `kin-openapi` or `go-openapi-validator` to validate test request/response pairs match the spec.

---

## Flutter (Mobile) Tests

The scenarios, the test that covers each one, the known gaps, and the device
matrix are in [MOBILE_TEST_SCENARIOS.md](MOBILE_TEST_SCENARIOS.md).

### Unit Tests (Dart)

**Tool:** `flutter test`

**Target:** All Riverpod providers, state notifiers, and domain model classes

```
test/
  unit/
    providers/
      queue_provider_test.dart
      session_provider_test.dart
      auth_provider_test.dart
    models/
      queue_entry_test.dart
      circle_test.dart
```

---

### Widget Tests

**Tool:** `flutter test` with `WidgetTester`

**What to test:** UI components that contain business logic (queue list ordering, grade selection, session controls)

**What NOT to test with widget tests:** Simple display-only widgets — use screenshot tests instead.

---

### Integration Tests (Flutter)

**Tool:** `flutter_test` + `integration_test` package

Run against a local dev backend (not production). Key journeys:

| Journey | Steps |
|---------|-------|
| Teacher creates session | Login → navigate to circle → start session → verify LiveKit connection |
| Student joins queue | Login → join session → tap "Join Queue" → verify position shown |
| Full recitation turn | Teacher starts round → student sees "Your turn" → teacher grades → verify queue advances |

---

## WebSocket Contract Tests

The `ws_events.md` document defines the event schema. Validated by:

1. Go integration tests: verify each WS event matches the JSON schema in `ws_events.md`
2. A shared JSON schema file (generated from `ws_events.md`) used by both Go and Flutter tests

---

## Security Tests (Manual — Each Release)

Performed by Karim before every milestone release:

| Check | Description |
|-------|-------------|
| Auth bypass | Attempt to access protected endpoints without a valid JWT |
| IDOR | Attempt to access another user's circle/session/messages by ID |
| Privilege escalation | Student calling teacher-only endpoints |
| Input validation | Send oversized inputs, SQL injection strings, invalid Ayah ranges |
| FCM token hijack | Attempt to register another user's device token |

---

## Regression

A regression is something that worked and a later change broke. It is not a separate suite here: every
test that runs again on each pull request is a regression test, and a fixed bug keeps the test that
failed because of it. What follows is what that leaves open.

### What protects each journey

One or two of the strongest tests, not all of them. Go files are in `backend/`, Dart files in `mobile/`.
Phone checks and screen scenarios are in [MOBILE_TEST_SCENARIOS.md](MOBILE_TEST_SCENARIOS.md).

| Journey | Server | App |
|---|---|---|
| Sign-up and sign-in | `auth_flow_test.go`, `account_return_integration_test.go` | `auth_journey_test.dart` |
| Joining a circle | `circle_join_test.go`, `join_request_integration_test.go` | `circle_join_flow_test.dart` |
| Scheduling | `occurrence_start_integration_test.go`, `schedule_handler_contract_test.go` | `schedule_editor_test.dart` |
| Live session and queue | `live_sessions_start_join_test.go`, `session_end_queue_convergence_test.go` | `queue_flow_test.dart` |
| Grading | `recitation_queue_grading_contract_test.go`, `recitation_queue_completion_test.go` | `queue_grading_panel_test.dart` |
| Attendance | `attendance_repository_integration_test.go`, `attendance_excuses_test.go` | `excuse_flow_test.dart` |
| Progress | `progress_access_matrix_test.go`, `progress_student_history_test.go` | `my_progress_screen_test.dart` |
| Chat | `chat_lifecycle_security_test.go`, `safety_integration_test.go` | `chat_group_flow_test.dart` |
| Notifications | `dispatcher_integration_test.go` | `notification_history_flow_test.dart` |
| Moderation | `moderation_integration_test.go` | `report_screen_test.dart` |
| Account deletion | `account_erasure_integration_test.go`, `erasure_inventory_integration_test.go` | `account_closure_test.dart` |

### Gaps, by harm to people

| # | Gap | What a person would see | Cost to close | When |
|---|---|---|---|---|
| 1 | Nothing tries an older app against a newer server. The app throws on a role, status, or type it does not know, and one such item fails the whole list. Unknown extra fields are fine | After a server update, everyone who has not updated the app sees an error instead of their circles or chat | Small: one app change to accept unknown values, with a test per list | Before public launch. In the trial everyone gets the same build |
| 2 | Two pull requests can pass alone and break `main` together, as [PR 102](https://github.com/KarimMFadel/halaqaty/pull/102) and [PR 105](https://github.com/KarimMFadel/halaqaty/pull/105) did on 2026-12-24. CI finds it only after the merge | Nothing, unless a release is built from a red `main` | No code. A GitHub rule that a branch must be up to date and green before merging (the rule set `main` exists but is disabled and lacks this rule. Do not just switch it on: it also demands CodeQL results, which no workflow here produces); about 10 more minutes of CI for a pull request that fell behind | Before the trial |
| 3 | Chat file tests skip in CI, which has no file storage (`chat_media_test.go`) | A photo or voice message that cannot be sent or opened | Small: add MinIO, `ffprobe`, and `qpdf` to the CI job | Before public launch |
| 4 | Approving and refusing a join request, and deciding a report, are tested in the service but not through HTTP beyond "not signed in" | A button that always fails, or a wrong person allowed to press it | Small: one contract test file each | Before public launch |
| 5 | No test in CI signs in, joins, recites, and gets a grade through a real server in one go | A break between two parts that are each fine | Medium, and slow to run. `make load-baseline` does most of it on demand | After launch |

Closed on 2026-12-25:

- **Upgrading a database that already holds data.** `migrations_keep_data_test.go` writes rows under older
  rules, applies every migration in order, and fails when a stored value is lost or changed without being
  listed on purpose. New migrations are included automatically. It holds rows in the main tables
  only: 18 supporting ones, such as schedule changes, preferences, and uploads, are empty in it. A migration
  that touches one of those should add a row for it there.
- **Scheduling contract tests did not run in CI.** `make test-contract` now includes them.

### Before each release

By hand, on the release build and the real server. It takes about 30 minutes with two phones.

1. CI is green on the exact commit being released, and `make release-check` passes.
2. The new migrations ran on a restored copy of the real database, and the people, circles, and messages
   counts are the same before and after.
3. **The app version people have now**, not updated, against the new server: open the app, a circle, its chat,
   and the progress screen.
4. The new app: sign in, join by code, start a session, hear each other, one turn with a grade, chat, end the
   session, see attendance and progress.
5. One push notification arrives on a locked phone.
6. Restart the server during a session: both phones come back without help.

The security checks above and the phone checks in
[MOBILE_TEST_SCENARIOS.md](MOBILE_TEST_SCENARIOS.md#checks-that-still-need-a-real-phone) are separate.

---

## Performance Tests

There are two kinds, and neither says what the real server can carry.

- `backend/tests/performance/` runs in CI: one client at a time, so it catches a query that became slow, not
  crowding.
- `make load-baseline` (in `backend/`) runs on demand and never in CI. It starts the real API on this computer
  with its own temporary database, imitates phones, and removes everything. It cannot be pointed at a running
  API, and Firebase and LiveKit are stubs, so nothing outside receives load. Results, problems found, and
  how to repeat: [LOAD-BASELINE-2026-12-25.md](../audits/LOAD-BASELINE-2026-12-25.md).

The loads are assumptions, not measured use. The hard moment is the evening: many circles start together.

| `LOAD_PROFILE` | People | Live circles | Why |
|---|---:|---:|---|
| `trial` | 6 | 1 | The closed trial: one teacher, five students |
| `launch` | 50 | 10 | The scale target in the constitution |
| `growth` | 300 | 10 | The same circles, full |

Targets come from the specs: a queue change reaches everyone within 500 ms (p95, F-003 SC-008), a chat message
within 2 s (p95, F-004 SC-006), chat history within 2 s (p95, F-004 SC-005). They are set for 50 people.

### Live audio

Not loaded yet, because it needs the real server and LiveKit's own load tool, which is not installed. By
[ARCHITECTURE.md](../architecture/ARCHITECTURE.md) section 3.7 each open microphone is one 48 kbit/s stream copied
to everyone else in the room. With two microphones open in each room, the server sends about 4 Mbit/s for
`launch` and 28 Mbit/s for `growth`; if all 30 people in one room open theirs, that room alone needs about
42 Mbit/s. Measure on the chosen server, at `launch` size, for 15 minutes: processor under 70%, packet loss
under 1%, no dropped participant, and the API targets above still met at the same time.

---

## What to do, and when

**Before the closed trial**

- Turn on the merge rule in gap 2.
- Decide on the request limit per internet address: a circle that sits together loses requests today
  (problem 1 in the [baseline](../audits/LOAD-BASELINE-2026-12-25.md#problems-found)).
- Give the API its own database address with `pool_max_conns=20`. The address it shares with `migrate` in
  `DEPLOYMENT.md` must not have it, or migrations fail. Then a few queue actions in the same instant cannot stop
  the API (problem 2 there).
- Do the release checklist once. No load test is needed for six people.

**Before public launch**

- Close gaps 1, 3, and 4.
- Fix problem 2 in the baseline in the code; the setting above only makes it rare.
- On the real server, before it holds real people: the audio measurement above, and the `launch` profile
  against a copy of the API there with a temporary database. Not after: it would slow the people using it.
- Fix or accept, by name, the other problems in the baseline.

**After launch**

- Read real numbers from `/metrics` instead of assuming, and repeat the baseline when a feature changes the
  live session, chat, or notifications, or when real use passes half of the last measured profile.

---

## CI/CD Gates

The implemented test workflow is
[`tests-unit-integration.yml`](../../../.github/workflows/tests-unit-integration.yml).
Flutter functional integration tests run on Linux; the UX and Wave 0–2
screenshot suites run on Android. Both jobs must pass. See the
[GitHub Actions guide](../deployment/GITHUB_ACTIONS.md) for routing, artifacts,
fixture limitations, and failure diagnosis.

The complete pre-merge gates remain defined in
[DEVELOPMENT.md](../../../DEVELOPMENT.md). Go coverage must reach at least 80%
aggregate over `internal/`, measured by `make coverage` from `backend/` with
the combined unit, contract, and integration profile. A unit-only coverage
profile or a green CI run with skipped fixture-dependent tests does not
establish that all gates passed.

---

## Test Data

**Go:** Use `testdata/` fixtures for static inputs (valid/invalid JWT payloads, queue state snapshots).

**Seed data:** The `quran_surahs` reference table is seeded in every test database via `backend/migrations/seed_quran_surahs.sql`. Tests that validate Ayah range rejection (e.g., Al-Baqarah has 286 Ayahs) rely on this seed being present.

---

## What We Deliberately Don't Test

| Area | Reason |
|------|--------|
| Firebase Auth itself | Tested by Google; we mock the JWT validator in tests |
| LiveKit server | Tested by LiveKit; we mock the LiveKit SDK in Go unit tests |
| MinIO file storage | We mock the storage interface; content-addressed storage is deterministic |
| Flutter rendering pixel-perfect | Too brittle; focus on logic, not pixels |

---

*See [DEVELOPMENT.md](../../../DEVELOPMENT.md) for how tests are run in the CI/CD pipeline.*
