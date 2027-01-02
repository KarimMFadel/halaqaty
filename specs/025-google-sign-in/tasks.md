# Tasks: Google Sign-In and Confirmed Email

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md), [data-model.md](data-model.md), [contract](contracts/auth.md), [quickstart.md](quickstart.md)
**Tests**: Required by constitution VI. Write them first and see them fail.

**[M]** is the phone app and **[W]** the web app. A story is done only when both are done.

## Phase 1: Approval, proof and contract

- [ ] T001 Record Karim's approval and his answers to Q1 and Q2 in `spec.md`. Add F-025 to `FEATURES.md`; a new decision and amendments to OQ-035 and OQ-059 in `MVP_DECISION_REGISTER.md` and `docs/management/arabic/DECISIONS_AR.md`; T-02, T-03, the sign-in screen, S-06 and S-07 in `JOURNEY.md` and `JOURNEY_AR.md`
- [ ] T002 [P] ADR-049: Google and confirmed email, plain Firebase behind a boundary, signing out everywhere, when to look at Supabase again. Correct the "two files" line of `ARCHITECTURE.md` and the 50,000 line of `TECHNOLOGY_AR.md`
- [ ] T003 Prove every "try" of `research.md` against the emulator, and on the real project with invented accounts where the emulator differs: each order of the two ways and the ID kept, the reset of a Google-only account, the chooser after signing out, the pop-up when its scripts load at the press. Record the results in `research.md`. If an order gives a second ID, stop and ask
- [ ] T004 [P] A sample of the five screens in `docs/engineering/design/`, phone and web, Arabic and English, with all error states and every sentence. **Karim approves it before T018**
- [ ] T005 [P] `contracts/auth.md` into `docs/contracts/openapi.yaml`; `make api-lint`; `npm run api:types`

## Phase 2: Boundary, no change in behaviour (US6)

- [ ] T006 [M] `core/identity/` with the interface, the Firebase implementation for what exists today, and one fake for tests, with tests of the error names
- [ ] T007 [M] Move every use in `mobile/lib/` to it, one feature at a time; move the 26 test files; the existing tests keep their assertions
- [ ] T008 [P] [W] `src/auth/identity.ts`; move `store.ts`, `api/client.ts`, `PasswordResetPage.tsx` and `closeAccount.ts`
- [ ] T009 The three automatic checks of FR-041; break each on purpose once and see it fail
- [ ] T010 `$clean-code-guard`, `$test-guard`; all phone and web gates, with the integration and visual suites
- [ ] T011 Independent review: nothing changed for people. Pull request 1

## Phase 3: Server (US2, US3, US5)

- [ ] T012 [P] Contract tests: `403` unconfirmed on the three paths, also for a closed and a staff-closed account, `404` for an unknown identity, `401` for an erased one, staff-closed email still `403`; `logout-all` with `204`, `400`, `401`, `503`
- [ ] T013 [P] Integration tests: nothing is written for an unconfirmed email; `logout-all` with two devices, an old sign-in tried again, Firebase failing, the transaction failing, a sign-in at the same moment, and another person untouched
- [ ] T014 `EmailVerified` in `firebase_verifier.go`, `auth_middleware.go` and `principal.go`; the refusal in `handler.go`; the unknown identity in `account_return.go`; remove the unused claims
- [ ] T015 `LogoutAll` in service, repository, handler, routes, audit and `main.go`
- [ ] T016 Test accounts confirmed in every helper the plan names; a person's existing account is never touched
- [ ] T017 Guards, server gates with `make coverage`, and the one-time end of old sessions in `DEPLOYMENT.md`. Pull request 2, merged together with 3

## Phase 4: Enter with Google, confirmed email, one account (US1, US2, US3)

- [ ] T018 [M] Karim's console steps 1 to 5 and 8 are done for the debug key; add `google_sign_in`; `signInWithGoogle`, `connectGoogle`, `deleteUnused`, `sendConfirmation`, `reload` in the boundary, with tests
- [ ] T019 [P] [W] The same in `identity.ts`
- [ ] T020 [M] Controller tests, then the two held states in `auth_controller.dart`: each acceptance scenario of US1 to US3, a double press, a lost connection at each step, an app closed at each step
- [ ] T021 [P] [W] The same in `store.ts`
- [ ] T022 [M] Widget tests, then the sign-in, confirmation and create-account screens and their routes, with the waiting invitation. Move `auth_screens` tests, `integration_test/` and the visual suites in the same change
- [ ] T023 [P] [W] The same in `features/account/`, and the message after signing out
- [ ] T024 [M] Google is hidden on iPhone, with a test

## Phase 5: Closing and signing out everywhere (US4, US5)

- [ ] T025 [M] Tests, then the confirmation by the connected way in `account_closure_controller.dart` and its screen: only Google, only password, both, another account, cancelled
- [ ] T026 [P] [W] The same in `closure/`
- [ ] T027 [M] "Sign out of all devices" in the profile; signing out clears Google's choice
- [ ] T028 [P] [W] The same in `ProfilePage.tsx`

## Phase 6: Release parts

- [ ] T029 Privacy policy in both languages and its version: Google, the United States, 180 days, identities without an account; the web deletion page; the store answers in `docs/engineering/compliance/`. The same change asks people to agree again, and waits for the lawyer with the rest
- [ ] T030 Release signing in `build.gradle.kts` from a file outside the repository, and a guide for Karim to make the key. A release build without it fails instead of using the debug key
- [ ] T031 `docs-guard`; `FEATURES.md`, `TASK_TRACKER.md` and the technology register with the new library
- [ ] T032 [W] The content policy in `frontend/README.md`, tried with a production build behind it
- [ ] T033 The checks of `quickstart.md`, on the emulator and then on a real phone with the release key. Ask Karim before the phone
- [ ] T034 Attack review of the whole change with the questions of plan "Security"; fix until every role gives 90% or more; Karim's own review, or his word that this one replaces it
- [ ] T035 All gates. Pull request 3, merged with 2

## Phase 7: Exit rehearsal (US6)

- [ ] T036 In a separate Firebase project that Karim makes: invented accounts with a password, Google and both; export them; import into a local Supabase; sign in, reset, close
- [ ] T037 Write the result in ADR-049: what moves, what people must do again, and which files change

## Order

T001 comes first. T003 comes before T012 and T018. T004 comes before T022 to T028. Phase 2 comes before
phases 4 and 5; phase 3 can run beside it. Phase 7 can run any time after T003 and must be done before the public launch.

## Requirements and tasks

| Requirement | Tasks |
|---|---|
| FR-001 to FR-007 | T018 to T024 |
| FR-010 to FR-013 | T012 to T014, T017, T020 to T023 |
| FR-020 to FR-023 | T003, T018 to T023 |
| FR-030 | T025, T026 |
| FR-031 to FR-033 | T012, T013, T015, T027, T028 |
| FR-040 to FR-042 | T006 to T011 |
| FR-050 | T029 |
| US6 scenario 2 | T036, T037 |
