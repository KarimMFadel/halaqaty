# Open task tracker

Where every unticked `- [ ]` task in `specs/*/tasks.md` on `main` stands, and what closes it.
Checked against `origin/main` at `cc92a3e` (PR 51), 2026-12-22.

Rules:
- Every PR that adds a task to a `tasks.md` also adds its row here, with an owner.
- A task is ticked by the PR that does the work, with evidence. Tasks already done on `main` get a small "tick with evidence" PR.
- One branch, one session and one PR per feature to `main`.
- When a PR merges, its rows move to the next state in a small update PR.

## Summary

| State | Count | Meaning |
|---|---|---|
| Waiting to merge | 0 | Built on an open PR, not on `main` yet |
| Done on main, not ticked | 1 | The code is on `main`; only the tick is missing |
| In progress | 7 | A session or branch is building it now |
| Queued | 7 | Given to a session that starts it after its current PR |
| Deferred | 2 | Left for later by a recorded decision |
| Blocked | 23 | Needs a device, a release step or Karim |
| Unowned | 4 | Nobody is on it |
| **Total** | **44** | |

**Unowned, proposed batch (one F-002 branch, ready once PR 43 merges; the main session starts it):** F-002 T099 (join requests, from ADR-039), T085 (Flutter integration test for named invitations), T079 (invitations in the feature-local OpenAPI) and T100 (disconnect a leaver from the live session). F-002 T078, T086 and T090 stay blocked on review: they need more than the PR 41 reviews (see PR 41).

Also unowned, not on main yet: F-004 T102 (report and block in chat, PR 56), started after the live-room session's F-004 work.

**Done on main, only the tick is missing:**
- F-020 T050 ("own PR to `main`"): PR 45 merged (`80f97f4`). The live-room session can tick it in its next PR.

## F-001 Auth, roles and profile

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T089 | Deletion journey on a device, pending-cleanup outcome | Blocked: device and live Firebase | none | Live 202 pending-cleanup run on the emulator |
| T090 | F-001 deletion gates and review | Blocked: needs T089 | none | Close after T089; Karim's review is already recorded |
| T135 | Full mobile journey on a device, both languages, large text, screen reader | Blocked: device | none | Device run by Karim or on the emulator |
| T136 | Every gate unfiltered, recorded | Blocked: needs T135 | none | Release closeout batch |
| T137 | New independent security review | Blocked: needs T136 | none | Release closeout batch |
| T138 | Update FEATURES, register, JOURNEY, ADR-024/027 | Blocked: needs T137 | none | Release closeout batch |
| T139 | Give Karim RC-001–RC-005 | Blocked: needs T137, then Karim | none | Release closeout batch |
| T140 | Wire owner and staff closure | Blocked: T137, F-008 in target env, Karim's approval | none | Karim's explicit approval |
| T148 | Export erased and pending list off the server | In progress (not built yet) | main session | Its next F-001 PR |
| T149 | Archive circles of an erased owner; take over and reopen | In progress (not built yet; Karim's takeover rule recorded on the branch) | main session | Spec change, then its next F-001 PR |
| T153 | Web deletion page | Deferred: `web/account-deletion/README.md`, before store submission | none | Picked up with T154 before store submission |
| T154 | Email after erasure | Deferred with T153; needs an ADR | none | Same as T153 |
| T155 | Privacy policy | Blocked: Karim's legal review and the app email | none (draft notes on main) | Karim gives the contact and reviews |

Merged: PR 47 ticked T080; PR 45 ticked T143; PR 51 (`cc92a3e`) ticked T147, T150–T152 and T156–T160.

## F-002 Circle management

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T079 | Invitations in ADR-010, ARCHITECTURE and the feature OpenAPI | Unowned | none | ADR-010 and the canonical OpenAPI already cover invitations; the feature-local `contracts/circle-management.openapi.yaml` does not. Proposed F-002 batch |
| T085 | Invitation flows with Flutter tests | Unowned (screens and widget tests are on main; no integration test) | none | Proposed F-002 batch |
| T086 | F-002 invitation gates and Karim's review | Blocked: T079, T085, then Karim | none | Karim's RBAC review |
| T078 | Tech Lead review and Karim's RBAC review | Blocked: Karim (`validation-report.md:122`) | none | Karim's RBAC review |
| T090 | Attack review of T087–T089, then Karim | Blocked: review. The attack review returned READY, 93% (`tasks.md:229`); PR 41 says what else is needed | none | Karim's RBAC review |
| T099 | Build join requests | Unowned (ADR-039 and T096 are on main since PR 41) | none | Proposed F-002 batch |
| T100 | Disconnect a leaver or removed member from the live session | Unowned (found by the PR 41 security review) | none | Proposed F-002 batch |

PR 41 merged T093–T098 (`c0b9f7f`). PR 43 (migration 000037) changes no task and merges next.

## F-003 Recitation queue

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T116 | Send or drop `decided_at` on opt-out answers | Queued | live-room session, after its F-005 PR | Its F-003 PR |

## F-004 Chat

PR 48 merged T098 (`234adca`). PR 50 added T099–T101.

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T099 | Send and show `sender_name` on group messages and reply previews | Queued | live-room session, after its F-005 PR | Its F-004 PR |
| T100 | Same composer in direct chat as in group chat | Queued | live-room session, after its F-005 PR | Its F-004 PR |
| T101 | Show the sender who read a group message and when | Queued | live-room session, after its F-005 PR | Its F-004 PR |

Not on main yet: PR 56 adds T102, a release gate before store submission (OQ-072, SP-012, approved by Karim 2026-12-22).

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T102 | Report and block in chat | Unowned (on PR 56) | none; the main session starts a session after the live-room session finishes its F-004 work, so the two do not collide in chat code | Its own F-004 PR, before store submission |

## F-005 Live sessions

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T047 | Focused US3 recovery suites | Queued | live-room session | Its F-005 PR, or the F-005 branch if it fits |
| T112 | Send the remaining live events from `ws_events.md` | In progress | live-room session, branch `005-live-session-completion` (not pushed yet) | Its F-005 PR |
| T113 | Audit event for every mute and removal | In progress | live-room session, `005-live-session-completion` | Its F-005 PR |
| T114 | Refuse a mute unless the session is live and the target present | In progress | live-room session, `005-live-session-completion` | Its F-005 PR |
| T115 | Log and handle a failed queue open at session start | In progress | live-room session, `005-live-session-completion` | Its F-005 PR |
| T116 | Refresh the media credential before it expires | In progress | live-room session, `005-live-session-completion` | Its F-005 PR |

## F-006 Schedule, calendar and attendance

PR 49 merged T074 and T076 (`2cded45`).

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T063 | Flutter gates with the device integration suite | Blocked: device | none | Device run |
| T066 | Label the partial pilot; SC-009 waits for delivery on devices | Blocked: reminders on a real phone | none | Device check of 1h/30m/15m/5m delivery |
| T067 | Timed schedule journeys on a device | Blocked: device | none | Device run |
| T073 | Start on a recurring occurrence card | Queued | live-room session, after its F-005 PR | Its F-006 PR |
| T075 | Localized date and time pickers | Queued | live-room session, after its F-005 PR | Its F-006 PR |

## F-007 Student progress

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T015 | Microphone checks on real phones and LiveKit | Blocked: real phones | none | Karim's phone test |
| Release rule for T048 | Run migration `000026` before this backend | Blocked: release step | none | Done at the first deployment |
| T065 | Quickstart end to end (5 scenarios on phones, screen reader) | Blocked: real phones | none | Karim's phone test |

## F-020 Live circle room

PR 45 merged (`80f97f4`).

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T009 | Update shell and room tests in all three layers | Blocked: emulator and real-server test accounts (`T048_*`, `ROUND_*`); widget layer done | none | Run `queue_late_join_opt_out`, `teacher_round_journey` and `wave2_sessions_visual` |
| T040 | Throwaway trial on Android and iPhone | Blocked: Karim's phones | none | Karim's phone test |
| T045 | Pictures of every state for Karim | Blocked: emulator, then Karim's review | none | Emulator run, Karim reviews |
| T046 | Screen reader walk-through | Blocked: device | none | Device run |
| T047 | Real-phone checks in `quickstart.md` | Blocked: Karim's phones | none | Karim's phone test |
| T050 | Own PR to `main` | Done on main, not ticked | live-room session | Tick in its next PR |

## Other open items (not Spec-Kit tasks)

| Item | State | Owner | What closes it |
|---|---|---|---|
| Flaky integration test `TestCorrectAttendance_SharesTheCircleLock` (`backend/internal/attendance/attendance_repository_integration_test.go:418`): failed PR 47's CI and once locally; passed on re-run | In progress | main session is starting a small F-006 fix PR | Find why it races and make it deterministic |
