# Tasks: Google Sign-In and Confirmed Email

**Input**: [spec.md](spec.md), [plan.md](plan.md), [research.md](research.md), [data-model.md](data-model.md), [contract](contracts/auth.md), [quickstart.md](quickstart.md)
**Tests**: Required by constitution VI. Write them first and see them fail.

**[M]** is the phone app and **[W]** the web app. A story is done only when both are done.

## Phase 1: Approval, proof and contract

- [X] T001 Record Karim's approval and his answers to Q1 to Q3 in `spec.md`. Add F-025 to `FEATURES.md`; a new decision and amendments to OQ-035, OQ-059 and OQ-079 in `MVP_DECISION_REGISTER.md` and `docs/management/arabic/DECISIONS_AR.md`; T-02, T-03, T-07, the sign-in screen, S-06 and S-07 in `JOURNEY.md` and `JOURNEY_AR.md`
- [X] T002 [P] ADR-049: Google and confirmed email, plain Firebase behind a boundary, signing out everywhere, when to look at Supabase again; a note in ADR-009. Correct the "two files" line of `ARCHITECTURE.md` and the 50,000 line of `TECHNOLOGY_AR.md`
- [ ] T003 Prove every "try" of `research.md` on the emulator, and on the real test project with invented accounts where the emulator differs: each order of the two ways and the ID kept; an old sign-in of an unconfirmed maker after Google took over; a maker who connected their own Google; the reset of a Google-only account and of one whose email was never confirmed; the chooser after signing out; the pop-up in each browser of research 3. Record the results. **Stop and ask Karim** if an order gives a second ID, or an old sign-in survives the server's checks. Also: a Google address in mixed case, an old and a used confirmation link, a wrong account on the closing page creating nothing; whether the daily message limit has its own error code; whether the text of the confirmation message can be edited. Needs Karim's console steps 2, 3, and 8 for the debug key. **Emulator part done 2027-01-02** ([research 10](research.md#10-what-the-emulator-showed-2027-01-02)); **the real project done 2027-01-02** ([research 11](research.md#11-what-the-real-project-showed-2027-01-02)): no order gives a second ID, and no old sign-in passes the server's checks, so phases 3 and 4 may start. Open until tried: an address outside Gmail, an older link, and the browsers (T017), the chooser (T016)
- [X] T004 [P] A sample in `docs/engineering/design/` with every screen of the plan and every state of FR-008, phone and web, Arabic and English, every sentence, and Google's button by its [rules](https://developers.google.com/identity/branding-guidelines). **Karim approves it before T021**. Approved by Karim as it is on 2027-01-02: [sample](../../docs/engineering/design/google-sign-in-sample.html). Its Google mark is drawn by hand: the build uses the official file
- [X] T005 [P] `contracts/auth.md` into `docs/contracts/openapi.yaml`; `make api-lint`; `npm run api:types`

## Phase 2: Boundary, no change in behaviour (US6)

- [X] T006 [M] `core/identity/` with the interface for what exists today, the Firebase implementation, and one fake for tests, with a test for each row of the error table
- [X] T007 [M] Move every use in `mobile/lib/` to it, one feature at a time, with the error codes in `excuse_controllers.dart`, `moderation_failure.dart` and `progress_load_controller.dart`; move the 27 test files; the existing tests keep their assertions
- [X] T008 [P] [W] `src/auth/identity.ts`; move `store.ts`, `api/client.ts`, `api/errors.ts`, `signInChecks.ts`, `PasswordResetPage.tsx` and `closeAccount.ts`
- [X] T009 The automatic checks of FR-041; break each on purpose once and see it fail, the LiveKit rule too
- [ ] T010 `$clean-code-guard`, `$test-guard`; all phone and web gates, with the integration and visual suites
- [ ] T011 Attack review: nothing changed for people, offline and disabled accounts included. Karim's review or Q3. Pull request 1

## Phase 3: Server additions (US3, US5)

- [ ] T012 [P] Contract tests: `404` for an unknown identity at session start only; reactivation and closed-account deletion keep `401`; `401` for an erased one; staff-closed email still `403`; `409` without a session for an email of another account; `403 ERR_GOOGLE_EMAIL_CHANGED`, and `401` for a way no longer connected, on register, sessions and reactivation, and never on closed-account deletion; `logout-all` with `204`, `400`, `401`, `503`
- [ ] T013 [P] Unit and integration tests: a way no longer connected; a refreshed token whose `auth_time` is before the last ended sign-ins, on all three paths, with nothing written; a Google email that differs, and one that differs in letter case only; both still able to delete a closed account; a restore whose second check fails, then a normal session; `logout-all` with two devices, an old sign-in tried again, Firebase failing, the transaction failing, the app disconnecting, a repeat with the same token, another person untouched; a sign-in checked before and stored after it; the second check failing; a command on an open connection after its session ended
- [ ] T014 The comparison of `auth_time` and the two facts in `firebase_verifier.go`, carried by `auth_middleware.go` and `principal.go`, and their refusal in the shared helper of `handler.go`; the unknown identity in `account_return.go`; the second read in `service.go`; the session check in `hub.go`; remove the unused claims
- [ ] T015 `LogoutAll` in service, repository, handler, routes, audit and `main.go`. Guards, server gates with `make coverage`, attack review. Pull request 2

## Phase 4: Enter with Google, confirmed email, one account (US1, US2, US3)

- [ ] T016 [M] Add `google_sign_in`; the new parts of the boundary with tests: one initialisation, cancelled, no Google services, no Google account, a clearing that fails, the waiting credential used only for its own email and dropped on leaving, an address held by someone else's Google
- [ ] T017 [P] [W] The same in `identity.ts`, with the second instance that lives only on the sign-in and closing pages
- [ ] T018 [M] Controller tests, then the three states in `auth_controller.dart`: each scenario of US1 to US3, a double press, a lost connection at each step, a lost answer to "Create account", a restart at each step, a start with a leftover sign-in and no note, a restore that answers `503` and then `409`, a changed Google address
- [ ] T019 [P] [W] The same in `store.ts`, with two tabs of two people at each step
- [ ] T020 [M] Routes of the three states, legal pages open from each; router tests
- [ ] T021 [M] First add the sentence of an address held by another Google account ([research 11](research.md#11-what-the-real-project-showed-2027-01-02)) to the sample and show it to Karim. Widget tests for every state of FR-008, then the welcome, sign-in, confirmation, connecting and create-account screens. Move the tests of `auth_screens`, `integration_test/` and the visual suites in the same change
- [ ] T022 [P] [W] The same in `features/account/`; the invitation kept through every step; the message for browsers inside other apps, and the one after signing out
- [ ] T023 [M] Google is hidden on iPhone, with a test

## Phase 5: Closing and signing out everywhere (US4, US5)

- [ ] T024 [M] Tests, then `confirmWithGoogle` in the boundary and the confirmation by the connected way in `account_closure_controller.dart` and its screen: only Google, only password, both, another account, cancelled
- [ ] T025 [P] [W] The same in `closure/`
- [ ] T026 [M] "Sign out of all devices" in the profile, repeated without a fresh token when it could not be confirmed
- [ ] T027 [P] [W] The same in `ProfilePage.tsx`
- [ ] T028 Guards, phone and web gates, pictures of every state beside the sample, attack review. Pull request 3

## Phase 6: Refuse unconfirmed emails (US2)

- [ ] T029 Contract and integration tests, then the refusal in `handler.go`: the three paths, for open, closed, staff-closed and unknown accounts; nothing is written; closed-account deletion still works
- [ ] T030 Test accounts confirmed as the plan says, never with a key on the phone; the release step of `data-model.md` in `DEPLOYMENT.md`. Attack review. Pull request 4

## Phase 7: Release parts

- [ ] T031 Privacy policy in both languages and its version: everything in FR-050; the web deletion page; the staff procedure for an unfinished registration; the Data safety answers for name, email and user ID in `docs/engineering/compliance/`. Waits for the lawyer with the other texts
- [ ] T032 Release signing in `build.gradle.kts` from a file outside the repository, and a guide for Karim to make the key. Only release builds fail without it. Try a shrunk release build with Google
- [ ] T033 [W] The content policy in `frontend/README.md`, tried with a production build behind it
- [ ] T034 A confirmed email-and-password account for the store reviewers, with steps in English; Karim keeps its password
- [ ] T035 The checks of `quickstart.md`, and entering with the new password after the reset of an address that someone else held, on the emulator and then on a real phone with the release key. Ask Karim before the phone
- [ ] T036 `$docs-guard`; `FEATURES.md`, `TASK_TRACKER.md` and the technology register with the new library; last attack review of the whole feature after all tests, with the questions of plan "Security"; fix until every role gives 90% or more. Pull request 5

## Phase 8: Before the public launch

- [ ] T037 Exit rehearsal (US6), in a separate Firebase project that Karim makes: invented accounts with a password, Google and both; export them; import into a local Supabase; sign in, reset, close. Write in ADR-049 what moves, what people must do again, and which files change
- [ ] T038 Google verifies our name: needs the domain, the published home page and the approved privacy policy. Karim sends the request. Until then people see the web address; the trial can run with it

## Order

- T001 first. T003 before phases 3 and 4. T004 before T021, T022, T024 to T027.
- Phase 2 waits for PR 150. Phase 3 can run beside phase 2.
- Phase 4 needs phases 2 and 3. Phase 5 needs phase 4. Phase 6 needs phase 5 merged. T035 needs T030, T032, T033 and console steps 4 to 8.

## Requirements and tasks

| Requirement | Tasks |
|---|---|
| FR-001 to FR-008 | T004, T016 to T023, T028 |
| FR-010 to FR-013 | T018 to T022, T029, T030 |
| FR-020 to FR-023 | T003, T012 to T014, T016 to T022 |
| FR-030 | T024, T025 |
| FR-031 to FR-034 | T012 to T016, T026, T027 |
| FR-040 to FR-042 | T006 to T011 |
| FR-050 | T031 |
| US6 scenario 2 | T037 |
