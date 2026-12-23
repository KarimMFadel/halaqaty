# Open task tracker

Where every unticked `- [ ]` task in `specs/*/tasks.md` on `main` stands, and what closes it.
Checked against `origin/main` at `b3c8768` (PR 83), 2026-12-23.

Rules:
- Every PR that adds a task to a `tasks.md` also adds its row here, with an owner.
- A task is ticked by the PR that does the work, with evidence. Tasks already done on `main` get a small "tick with evidence" PR.
- One branch, one session and one PR per feature to `main`.
- When a PR merges, its rows move to the next state in a small update PR.

## Summary

| State | Count | Meaning |
|---|---|---|
| Waiting to merge | 0 | Built on an open PR, not on `main` yet |
| Done on main, not ticked | 0 | The code is on `main`; only the tick is missing |
| In progress | 6 | A session or branch is building it now |
| Queued | 0 | Given to a session that starts it after its current PR |
| Deferred | 2 | Left for later by a recorded decision |
| Blocked | 10 | Needs a device, a release step or Karim |
| Unowned | 1 | Nobody is on it |
| **Total** | **19** | |

**Unowned:** F-001 T090. PR 73 ticked T089, its last dependency, and Karim's deletion review is already recorded; what is left is recording fresh F-001 gate results and ticking it, which could ride with T136.

**In progress now:** Karim's phone session in the device-tests session (microphone, two devices, TalkBack) covers F-001 T135, F-007 T015 and T065, and F-020 T040, T046 and T047.

**Done on main, only the tick is missing:** none.

## F-001 Auth, roles and profile

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T090 | F-001 deletion gates and review | Unowned: T089 ticked in PR 73; Karim's review already recorded | none | Record fresh F-001 gate results and tick, possibly with T136 |
| T135 | Full mobile journey on a device, both languages, large text, screen reader | In progress: Karim's phone session (microphone, two devices, TalkBack); Arabic and 200% text already passed on two phones | device-tests session | Phone session results |
| T136 | Every gate unfiltered, recorded | Blocked: needs T135 | none | Release closeout batch |
| T137 | New independent security review | Blocked: needs T136 | none | Release closeout batch |
| T138 | Update FEATURES, register, JOURNEY, ADR-024/027 | Blocked: needs T137 | none | Release closeout batch |
| T139 | Give Karim RC-001–RC-005 | Blocked: needs T137, then Karim | none | Release closeout batch |
| T140 | Wire owner and staff closure | Blocked: T137, F-008 in target env, Karim's approval | none | Karim's explicit approval |
| T153 | Web deletion page | Deferred: `web/account-deletion/README.md`, before store submission | none | Picked up with T154 before store submission |
| T154 | Email after erasure | Deferred with T153; needs an ADR | none | Same as T153 |
| T155 | Privacy policy | Blocked: Karim's legal review and the app email | none (draft notes on main) | Karim gives the contact and reviews |

Merged: PR 47 ticked T080; PR 45 ticked T143; PR 51 (`cc92a3e`) ticked T147, T150–T152 and T156–T160; PR 74 (`2ffa3b7`) ticked T148 and T149; PR 73 (`5eea411`) ticked T089.

## F-002 Circle management

No open task on main. PR 41 (`c0b9f7f`) merged T093–T098, PR 61 (`a68a6d5`) merged T079, T085, T099 and T100, and PR 69 (`bc1b8a7`) closed T078, T086 and T090 on the agent reviews Karim accepted.

## F-003 Recitation queue

No open task on main: PR 66 (`b253b77`) merged T116.

## F-004 Chat

No open task on main: PR 48 (`234adca`) merged T098, PR 64 (`bd59c7a`) T099–T101, and PR 72 (`137b1e0`) T102.

## F-005 Live sessions

No open task on main: PR 57 (`68393a1`) merged T047 and T112–T116.

## F-006 Schedule, calendar and attendance

PR 49 merged T074 and T076 (`2cded45`); PR 70 (`e69a59d`) T073 and T075; PR 73 (`5eea411`) ticked T063.

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T066 | Label the partial pilot; SC-009 waits for delivery on devices | Blocked: reminders on a real phone | none | Device check of 1h/30m/15m/5m delivery |
| T067 | Timed schedule journeys on a device | Blocked: the three files pass on two phones with the supervisor (2026-12-23); English LTR and a person's timing remain | none | English run and a timed run by a person |

## F-007 Student progress

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T015 | Microphone checks on real phones and LiveKit | In progress: Karim's phone session (microphone, two devices, TalkBack) | device-tests session | Phone session results |
| Release rule for T048 | Run migration `000026` before this backend | Blocked: release step | none | Done at the first deployment |
| T065 | Quickstart end to end (5 scenarios on phones, screen reader) | In progress: Karim's phone session (microphone, two devices, TalkBack) | device-tests session | Phone session results |

## F-020 Live circle room

PR 45 merged (`80f97f4`); PR 57 ticked T050; PR 73 (`5eea411`) ticked T009.

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T040 | Throwaway trial on Android and iPhone | In progress: Karim's phone session (microphone, two devices, TalkBack) | device-tests session | Phone session results |
| T045 | Pictures of every state for Karim | Blocked: Karim's review of 48 pictures at 320 dp and 200% text (PR 73) | none | Karim reviews |
| T046 | Screen reader walk-through | In progress: Karim's phone session (microphone, two devices, TalkBack) | device-tests session | Phone session results |
| T047 | Real-phone checks in `quickstart.md` | In progress: Karim's phone session (microphone, two devices, TalkBack) | device-tests session | Phone session results |

## Other open items (not Spec-Kit tasks)

| Item | State | Owner | What closes it |
|---|---|---|---|
| Flaky integration test `TestCorrectAttendance_SharesTheCircleLock` (`backend/internal/attendance/attendance_repository_integration_test.go:418`): failed PR 47's CI and once locally; passed on re-run | Done | PR 60 (`6f43d55`) | Merged; tests only, nothing to tick |
