# Open task tracker

Where every unticked `- [ ]` task in `specs/*/tasks.md` on `main` stands, and what closes it.
Checked against `origin/main` at `c0b9f7f` (PR 41), 2026-12-22.

Rules:
- Every PR that adds a task to a `tasks.md` also adds its row here, with an owner.
- A task is ticked by the PR that does the work, with evidence. Tasks already done on `main` get a small "tick with evidence" PR.
- One branch, one session and one PR per feature to `main`.
- When a PR merges, its rows move to the next state in a small update PR.

## Summary

| State | Count | Meaning |
|---|---|---|
| Waiting to merge | 12 | Built on an open PR, not on `main` yet |
| Done on main, not ticked | 2 | The code is on `main`; only the tick is missing |
| In progress | 2 | A session or branch is building it now |
| Queued | 4 | Given to a session that starts it after its current PR |
| Deferred | 2 | Left for later by a recorded decision |
| Blocked | 18 | Needs a device, a release step or Karim |
| Unowned | 4 | Nobody is on it |
| **Total** | **44** | |

**Unowned, proposed batch (one F-002 branch, after PR 43 merges; the main session starts it):** F-002 T099 (join requests, from ADR-039), T085 (Flutter integration test for named invitations), T079 (invitations in the feature-local OpenAPI) and T100 (disconnect a leaver from the live session). T100 changes `backend/internal/sessions/presence.go`, which PR 45 also changes, so the batch starts after PR 45 merges or leaves T100 for last. F-002 T078, T086 and T090 stay blocked on review: they need more than the PR 41 reviews (see PR 41).

**Done on main, only the tick is missing:**
- F-001 T080: `make coverage` is the gate (`backend/Makefile:42`); `specs/001-auth-roles-profile/validation-report.md:7` records 81.1%. PR 47 ticks it.
- F-001 T143: the "Deleted user" label landed with PR 36 (`c4afd9e`, `mobile/lib/core/deleted_user.dart`). PR 45 ticks it (`9cab56c`); nothing else needed.

## F-001 Auth, roles and profile

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T080 | Coverage gate ≥80% recorded | Done on main, not ticked | PR 47 (tick with evidence) | PR 47 merges |
| T089 | Deletion journey on a device, pending-cleanup outcome | Blocked: device and live Firebase | none | Live 202 pending-cleanup run on the emulator |
| T090 | F-001 deletion gates and review | Blocked: needs T089 | none | Close after T089; Karim's review is already recorded |
| T143 | "Deleted user" in every history screen | Done on main, not ticked | PR 45 (`9cab56c` ticks it) | PR 45 merges |
| T135 | Full mobile journey on a device, both languages, large text, screen reader | Blocked: device | none | Device run by Karim or on the emulator |
| T136 | Every gate unfiltered, recorded | Blocked: needs T135 | none | Release closeout batch |
| T137 | New independent security review | Blocked: needs T136 | none | Release closeout batch |
| T138 | Update FEATURES, register, JOURNEY, ADR-024/027 | Blocked: needs T137 | none | Release closeout batch |
| T139 | Give Karim RC-001–RC-005 | Blocked: needs T137, then Karim | none | Release closeout batch |
| T140 | Wire owner and staff closure | Blocked: T137, F-008 in target env, Karim's approval | none | Karim's explicit approval |
| T147 | Backup and log retention | Waiting to merge | PR 51 (`33170f7`) | PR 51 merges |
| T148 | Export erased and pending list off the server | In progress (not built yet) | main session, `001-release-tasks` | Built on that branch before its PR |
| T149 | Archive circles of an erased owner; take over and reopen | In progress (not built yet; Karim's takeover rule recorded on the branch) | main session, `001-release-tasks` | Spec change and build on that branch |
| T150 | Date of birth, refuse under 13 | Waiting to merge | PR 51 (`1ec4f94`, `b533756`, `7294614`) | PR 51 merges |
| T151 | Stop erasure until the Firebase project is confirmed | Waiting to merge | PR 51 (`2601297`) | PR 51 merges |
| T152 | Kept-name wording and App Review note | Waiting to merge | PR 51 (`84ff042`) | PR 51 merges |
| T153 | Web deletion page | Deferred: `web/account-deletion/README.md`, before store submission | none | Picked up with T154 before store submission |
| T154 | Email after erasure | Deferred with T153; needs an ADR | none | Same as T153 |
| T155 | Privacy policy | Blocked: Karim's legal review and the app email | PR 51 (draft notes) | Karim gives the contact and reviews |
| T156 | Stop accepting `avatar_url` | Waiting to merge | PR 51 (`a3dff1d`) | PR 51 merges |
| T157 | First letter instead of a picture | Waiting to merge | PR 51 (`0603131`) | PR 51 merges |
| T158 | Profile-update audit event | Waiting to merge | PR 51 (`e8bfc64`) | PR 51 merges |
| T159 | Hub limits from `AUTH_WS_MAX_*` | Waiting to merge | PR 51 (`cfca863`) | PR 51 merges |
| T160 | Delete the unused `RoleGuard` | Waiting to merge | PR 51 (`b7dca83`) | PR 51 merges |

PR 51 (`001-release-tasks`) ticks T147, T150–T152 and T156–T160. Its migrations are now 000035 and 000036; PR 43 merges after it. T148 and T149 stay on the main session's list after PR 51.

## F-002 Circle management

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T079 | Invitations in ADR-010, ARCHITECTURE and the feature OpenAPI | Unowned | none | ADR-010 and the canonical OpenAPI already cover invitations; the feature-local `contracts/circle-management.openapi.yaml` does not. Proposed F-002 batch |
| T085 | Invitation flows with Flutter tests | Unowned (screens and widget tests are on main; no integration test) | none | Proposed F-002 batch |
| T086 | F-002 invitation gates and Karim's review | Blocked: T079, T085, then Karim | none | Karim's RBAC review |
| T078 | Tech Lead review and Karim's RBAC review | Blocked: Karim (`validation-report.md:122`) | none | Karim's RBAC review |
| T090 | Attack review of T087–T089, then Karim | Blocked: review. The attack review returned READY, 93% (`tasks.md:229`); PR 41 says what else is needed | none | Karim's RBAC review |
| T099 | Build join requests | Unowned (ADR-039 and T096 are on main since PR 41) | none | Proposed F-002 batch |
| T100 | Disconnect a leaver or removed member from the live session | Unowned (found by the PR 41 security review) | none | Proposed F-002 batch, after PR 45 |

PR 41 merged T093–T098 (`c0b9f7f`). PR 43 (migration 000037) changes no task.

## F-003 Recitation queue

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T116 | Send or drop `decided_at` on opt-out answers | Queued | live-room session, after PR 45 | Its next PR |

## F-004 Chat

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T098 | `media_type`, `media_size`, `deleted_at` as the contract says | Waiting to merge | PR 48 (F-004 T098 session) | PR 48 merges |

## F-005 Live sessions

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T047 | Focused US3 recovery suites | Queued | live-room session, after PR 45 | Its next PR |

## F-006 Schedule, calendar and attendance

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T063 | Flutter gates with the device integration suite | Blocked: device | none | Device run |
| T066 | Label the partial pilot; SC-009 waits for delivery on devices | Blocked: reminders on a real phone | none | Device check of 1h/30m/15m/5m delivery |
| T067 | Timed schedule journeys on a device | Blocked: device | none | Device run |
| T073 | Start on a recurring occurrence card | Queued | live-room session, after PR 45 | Its next PR |
| T074 | Readable attendance 404 and 409 messages | Waiting to merge | PR 49 (F-006 T074/T076 session) | PR 49 merges |
| T075 | Localized date and time pickers | Queued | live-room session, after PR 45 | Its next PR |
| T076 | Remove `planning-preview` | Waiting to merge | PR 49 (F-006 T074/T076 session) | PR 49 merges |

## F-007 Student progress

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T015 | Microphone checks on real phones and LiveKit | Blocked: real phones | none | Karim's phone test |
| Release rule for T048 | Run migration `000026` before this backend | Blocked: release step | none | Done at the first deployment |
| T065 | Quickstart end to end (5 scenarios on phones, screen reader) | Blocked: real phones | none | Karim's phone test |

## Not on main yet: F-020 live circle room (PR 45)

Owned by the live-room session. Open on the branch: T009 (three test layers), T040 and T042 (phone trial), T045 (pictures for Karim), T046 (screen reader), T047 (real phones, Karim), T050 (PR after Karim's word). They join the tables above when PR 45 merges.

## Not on main yet: PR 50, live-session audit gaps

Adds F-004 T099–T101 and F-005 T112–T116. Owner: the live-room session, after PR 45 merges. They join the tables when PR 50 merges.

## Other open items (not Spec-Kit tasks)

| Item | State | Owner | What closes it |
|---|---|---|---|
| Flaky integration test `TestCorrectAttendance_SharesTheCircleLock` (`backend/internal/attendance/attendance_repository_integration_test.go:418`): failed PR 47's CI and once locally; passed on re-run | Unowned | none | Find why it races and make it deterministic, in a small F-006 fix PR |
