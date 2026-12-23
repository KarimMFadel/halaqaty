# Open task tracker

Where every unticked `- [ ]` task in `specs/*/tasks.md` on `main` stands, and what closes it.
Checked against `origin/main` at `bc1b8a7` (PR 69), 2026-12-23.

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
| In progress | 5 | A session or branch is building it now |
| Queued | 0 | Given to a session that starts it after its current PR |
| Deferred | 2 | Left for later by a recorded decision |
| Blocked | 15 | Needs a device, a release step or Karim |
| Unowned | 0 | Nobody is on it |
| **Total** | **25** | |

**Unowned:** none. PR 73 (branch `device-trial`) records phone evidence for F-001 T089 and T135, F-006 T063 and T067, and F-020 T009, but ticks nothing yet.

**Done on main, only the tick is missing:** none.

## F-001 Auth, roles and profile

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T089 | Deletion journey on a device, pending-cleanup outcome | Device run in progress: evidence on PR 73, not ticked yet; `account_deletion_live_test` passed on the A52 against the real server | main session, PR 73 | Full phone results, including the 202 pending-cleanup outcome |
| T090 | F-001 deletion gates and review | Blocked: needs T089 | none | Close after T089; Karim's review is already recorded |
| T135 | Full mobile journey on a device, both languages, large text, screen reader | Device run in progress: evidence on PR 73, not ticked yet | main session, PR 73 | Full journey on the phones, both languages, large text and screen reader |
| T136 | Every gate unfiltered, recorded | Blocked: needs T135 | none | Release closeout batch |
| T137 | New independent security review | Blocked: needs T136 | none | Release closeout batch |
| T138 | Update FEATURES, register, JOURNEY, ADR-024/027 | Blocked: needs T137 | none | Release closeout batch |
| T139 | Give Karim RC-001–RC-005 | Blocked: needs T137, then Karim | none | Release closeout batch |
| T140 | Wire owner and staff closure | Blocked: T137, F-008 in target env, Karim's approval | none | Karim's explicit approval |
| T153 | Web deletion page | Deferred: `web/account-deletion/README.md`, before store submission | none | Picked up with T154 before store submission |
| T154 | Email after erasure | Deferred with T153; needs an ADR | none | Same as T153 |
| T155 | Privacy policy | Blocked: Karim's legal review and the app email | none (draft notes on main) | Karim gives the contact and reviews |

Merged: PR 47 ticked T080; PR 45 ticked T143; PR 51 (`cc92a3e`) ticked T147, T150–T152 and T156–T160; PR 74 (`2ffa3b7`) ticked T148 and T149.

## F-002 Circle management

No open task on main. PR 41 (`c0b9f7f`) merged T093–T098, PR 61 (`a68a6d5`) merged T079, T085, T099 and T100, and PR 69 (`bc1b8a7`) closed T078, T086 and T090 on the agent reviews Karim accepted.

## F-003 Recitation queue

No open task on main: PR 66 (`b253b77`) merged T116.

## F-004 Chat

PR 48 merged T098 (`234adca`); PR 64 (`bd59c7a`) merged T099–T101. PR 56 (`ce34617`) added T102, a release gate before store submission (OQ-072, SP-012).

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T102 | Report and block in chat | Waiting to merge | PR 72 | PR 72 merges, before store submission |

## F-005 Live sessions

No open task on main: PR 57 (`68393a1`) merged T047 and T112–T116.

## F-006 Schedule, calendar and attendance

PR 49 merged T074 and T076 (`2cded45`). PR 70 also fixes the excuse Send button.

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T063 | Flutter gates with the device integration suite | Device run in progress: evidence on PR 73, not ticked yet | main session, PR 73 | Device integration suite results |
| T066 | Label the partial pilot; SC-009 waits for delivery on devices | Blocked: reminders on a real phone | none | Device check of 1h/30m/15m/5m delivery |
| T067 | Timed schedule journeys on a device | Device run in progress: evidence on PR 73, not ticked yet | main session, PR 73 | Timed journeys on the phones |
| T073 | Start on a recurring occurrence card | Waiting to merge | PR 70 (live-room session) | PR 70 merges |
| T075 | Localized date and time pickers | Waiting to merge | PR 70 (live-room session) | PR 70 merges |

## F-007 Student progress

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T015 | Microphone checks on real phones and LiveKit | Blocked: real phones | none | Karim's phone test |
| Release rule for T048 | Run migration `000026` before this backend | Blocked: release step | none | Done at the first deployment |
| T065 | Quickstart end to end (5 scenarios on phones, screen reader) | Blocked: real phones | none | Karim's phone test |

## F-020 Live circle room

PR 45 merged (`80f97f4`); PR 57 ticked T050. PR 71 (the declined re-ask fix) changes no task.

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T009 | Update shell and room tests in all three layers | Device run in progress: evidence on PR 73, not ticked yet; widget layer done | main session, PR 73 | Run `queue_late_join_opt_out`, `teacher_round_journey` and `wave2_sessions_visual` |
| T040 | Throwaway trial on Android and iPhone | Blocked: Karim's phones | none | Karim's phone test |
| T045 | Pictures of every state for Karim | Blocked: emulator, then Karim's review | none | Emulator run, Karim reviews |
| T046 | Screen reader walk-through | Blocked: device | none | Device run |
| T047 | Real-phone checks in `quickstart.md` | Blocked: Karim's phones | none | Karim's phone test |

## Other open items (not Spec-Kit tasks)

| Item | State | Owner | What closes it |
|---|---|---|---|
| Flaky integration test `TestCorrectAttendance_SharesTheCircleLock` (`backend/internal/attendance/attendance_repository_integration_test.go:418`): failed PR 47's CI and once locally; passed on re-run | Done | PR 60 (`6f43d55`) | Merged; tests only, nothing to tick |
