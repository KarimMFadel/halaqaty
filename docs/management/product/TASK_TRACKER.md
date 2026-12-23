# Open task tracker

Where every unticked `- [ ]` task in `specs/*/tasks.md` on `main` stands, and what closes it.
Checked against `origin/main` at `b253b77` (PR 66), 2026-12-23.

Rules:
- Every PR that adds a task to a `tasks.md` also adds its row here, with an owner.
- A task is ticked by the PR that does the work, with evidence. Tasks already done on `main` get a small "tick with evidence" PR.
- One branch, one session and one PR per feature to `main`.
- When a PR merges, its rows move to the next state in a small update PR.

## Summary

| State | Count | Meaning |
|---|---|---|
| Waiting to merge | 3 | Built on an open PR, not on `main` yet |
| Done on main, not ticked | 0 | The code is on `main`; only the tick is missing |
| In progress | 3 | A session or branch is building it now |
| Queued | 2 | Given to a session that starts it after its current PR |
| Deferred | 2 | Left for later by a recorded decision |
| Blocked | 19 | Needs a device, a release step or Karim |
| Unowned | 1 | Nobody is on it |
| **Total** | **30** | |

**Unowned:** F-004 T102 (report and block in chat), a release gate before store submission (OQ-072, SP-012). The live-room session's F-004 work merged in PR 64, so the main session can start a session for it now.

**Done on main, only the tick is missing:** none.

## F-001 Auth, roles and profile

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T089 | Deletion journey on a device, pending-cleanup outcome | Waiting to merge: ticked in PR 73. Since the closure amendment the only success is 202 with an erase date; it passed live on two phones (2026-12-23) | device-test session | PR 73 merges |
| T090 | F-001 deletion gates and review | Blocked: needs T089 (ticked in PR 73) | none | Close after PR 73; Karim's review is already recorded |
| T135 | Full mobile journey on a device, both languages, large text, screen reader | Blocked: Karim. Arabic and 200% text pass on two phones (2026-12-23); English functional journeys and the screen reader remain | none | TalkBack walk-through with Karim; English journeys |
| T136 | Every gate unfiltered, recorded | Blocked: needs T135 | none | Release closeout batch |
| T137 | New independent security review | Blocked: needs T136 | none | Release closeout batch |
| T138 | Update FEATURES, register, JOURNEY, ADR-024/027 | Blocked: needs T137 | none | Release closeout batch |
| T139 | Give Karim RC-001–RC-005 | Blocked: needs T137, then Karim | none | Release closeout batch |
| T140 | Wire owner and staff closure | Blocked: T137, F-008 in target env, Karim's approval | none | Karim's explicit approval |
| T148 | Export erased and pending list off the server | Waiting to merge (built 2026-12-23) | main session | PR `HLQ-001: erasure export and circles of an erased owner` |
| T149 | Archive circles of an erased owner; take over and reopen | Waiting to merge (built 2026-12-23, ADR-041) | main session | PR `HLQ-001: erasure export and circles of an erased owner` |
| T153 | Web deletion page | Deferred: `web/account-deletion/README.md`, before store submission | none | Picked up with T154 before store submission |
| T154 | Email after erasure | Deferred with T153; needs an ADR | none | Same as T153 |
| T155 | Privacy policy | Blocked: Karim's legal review and the app email | none (draft notes on main) | Karim gives the contact and reviews |

Merged: PR 47 ticked T080; PR 45 ticked T143; PR 51 (`cc92a3e`) ticked T147, T150–T152 and T156–T160.

## F-002 Circle management

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T086 | F-002 invitation gates and Karim's review | Blocked: Karim | none | Karim's RBAC review |
| T078 | Tech Lead review and Karim's RBAC review | Blocked: Karim (`validation-report.md:122`) | none | Karim's RBAC review |
| T090 | Attack review of T087–T089, then Karim | Blocked: review. The attack review returned READY, 93% (`tasks.md:229`); PR 41 says what else is needed | none | Karim's RBAC review |

PR 41 merged T093–T098 (`c0b9f7f`); PR 61 (`a68a6d5`) merged T079, T085, T099 and T100. PR 43 (migration 000037, `e7be89d`) changed no task.

## F-003 Recitation queue

No open task on main: PR 66 (`b253b77`) merged T116.

## F-004 Chat

PR 48 merged T098 (`234adca`); PR 64 (`bd59c7a`) merged T099–T101. PR 56 (`ce34617`) added T102, a release gate before store submission (OQ-072, SP-012).

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T102 | Report and block in chat | Unowned | none; the main session can start a session now that PR 64 merged | Its own F-004 PR, before store submission |

## F-005 Live sessions

No open task on main: PR 57 (`68393a1`) merged T047 and T112–T116.

## F-006 Schedule, calendar and attendance

PR 49 merged T074 and T076 (`2cded45`).

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T063 | Flutter gates with the device integration suite | Waiting to merge: ticked in PR 73 (33 of 34 on two phones, LiveKit skips by design; host gates green) | device-test session | PR 73 merges |
| T066 | Label the partial pilot; SC-009 waits for delivery on devices | Blocked: reminders on a real phone | none | Device check of 1h/30m/15m/5m delivery |
| T067 | Timed schedule journeys on a device | Blocked: the three files pass on two phones with the supervisor (2026-12-23); English LTR and a person's timing remain | none | English run and a timed run by a person |
| T073 | Start on a recurring occurrence card | Queued | live-room session, its next PR | Its F-006 PR |
| T075 | Localized date and time pickers | Queued | live-room session, its next PR | Its F-006 PR |

## F-007 Student progress

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T015 | Microphone checks on real phones and LiveKit | Blocked: real phones | none | Karim's phone test |
| Release rule for T048 | Run migration `000026` before this backend | Blocked: release step | none | Done at the first deployment |
| T065 | Quickstart end to end (5 scenarios on phones, screen reader) | Blocked: real phones | none | Karim's phone test |

## F-020 Live circle room

PR 45 merged (`80f97f4`); PR 57 ticked T050.

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T009 | Update shell and room tests in all three layers | Waiting to merge: ticked in PR 73 (all four files pass on two phones) | device-test session | PR 73 merges |
| T040 | Throwaway trial on Android and iPhone | Blocked: Karim's phones | none | Karim's phone test |
| T045 | Pictures of every state for Karim | Blocked: Karim's review of 48 pictures at 320 dp and 200% text (PR 73) | none | Karim reviews |
| T046 | Screen reader walk-through | Blocked: device | none | Device run |
| T047 | Real-phone checks in `quickstart.md` | Blocked: Karim's phones | none | Karim's phone test |

## Other open items (not Spec-Kit tasks)

| Item | State | Owner | What closes it |
|---|---|---|---|
| Flaky integration test `TestCorrectAttendance_SharesTheCircleLock` (`backend/internal/attendance/attendance_repository_integration_test.go:418`): failed PR 47's CI and once locally; passed on re-run | Done | PR 60 (`6f43d55`) | Merged; tests only, nothing to tick |
