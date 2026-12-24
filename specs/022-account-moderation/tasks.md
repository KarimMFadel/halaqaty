# Tasks: F-022

**Input**: [spec.md](spec.md), [plan.md](plan.md), [data-model.md](data-model.md), [contract](contracts/staff-moderation.md)

Tests come with each task. Mark a task done only with evidence.

## Phase 1: Foundation

- [X] T001 Decision OQ-080, ADR-045, ARCHITECTURE.md, ROLES.md, FEATURES.md
- [X] T002 Contract in `docs/contracts/openapi.yaml`; `make api-lint`
- [X] T003 Migration `000044_account_moderation` and the erasure inventory

## Phase 2: Server

- [X] T004 [US3] Sign-in, restore and registration refuse an account closed by staff, with the reason
- [X] T005 [US3] Close by staff: sessions, requests, circles, takeover, live sessions
- [X] T006 [US1] Read reports, app staff check, notice for a new report, file link
- [X] T007 [US1, US2, US3] Decide a report; the repeat and serious rules; remove the message
- [X] T008 [US2] The person's warnings and their confirmation
- [X] T009 [US4] Reverse a warning or closure
- [X] T010 [US5] Deletion request while closed; fingerprint at erasure; refusal and expiry

## Phase 3: App

- [X] T011 [US1] Reports list and report page for app staff, with decision and reversal
- [X] T012 [US2] Warning page, notice, and opening it once by itself
- [X] T013 [US3, US5] Closed account page with the reason, how to object, and deletion

## Phase 4: Finish

- [X] T014 DEPLOYMENT.md 7.7 and section 8, JOURNEY.md and Arabic mirrors
- [X] T015 All gates in AGENTS.md, except the Flutter integration tests, which run in CI
- [X] T016 Attack review: server and docs 94, app 93 after the fixes (2026-12-24)
- [X] T017 Karim's approval before merge (2026-12-24)
