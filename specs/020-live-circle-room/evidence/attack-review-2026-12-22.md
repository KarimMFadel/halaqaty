# Attack Review: the built live circle room (T049)

**Date:** 2026-12-22 | **Mode:** implementation | **Reviewed:** `git diff origin/main...HEAD` at `9cab56c` (F-020 plus F-001 T143)

**Verdict after the fixes: READY WITH MINOR IMPROVEMENTS.** The last Must fix, the
uncompiled native code, was closed by CI: the new `mobile-build.yml` workflow compiled
the Android and iPhone apps (`cfecf1e`, both jobs green). How calls behave on a real
phone stays with T040; the pictures (T045) and phone checks (T046, T047) are also open.

Four reviewers ran in parallel, independent of each other. Each read the code and
documents only; nobody ran tests or used a phone. I checked every Must fix in the
code before acting on it.

| Reviewer | Met | Partial | Missing | Can't verify | Score |
|---|---|---|---|---|---|
| Architect, tech lead, and backend | 11 | 5 | 0 | 1 | 13.5 of 17, 79% |
| Requirements and QA (criteria) | 54 | 12 | 1 | 3 | 60 of 70, 86% |
| Flutter and UX | 11 | 7 | 0 | 0 | 14.5 of 18, 81% |
| Store compliance (Google Play, Apple) | 6 | 3 | 1 | 0 | 7.5 of 10, 75% |

The scores are from before the fixes. The QA percentage is the criteria completion
(FRs, acceptance scenarios, success criteria, and edge cases, counted once each).

## Must fix: fixed in `a0c3b68`

| Finding | Reviewer | Evidence | Fix | Test |
|---|---|---|---|---|
| Leaving the room marked every chat message the person never saw as read | Flutter | `RoomChatLink.dispose` called `setVisible(true)` | `setVisible(true, readHeld: false)` | `group_chat_controller_test.dart` |
| A grade being written was lost when the teacher looked at People or Chat | Flutter | The turn view was built only while shown | Kept built offstage, like the chat | `session_room_queue_dialog_test.dart` |
| On a dead network, reconnecting never stopped and never offered Try again | Architect | A failed reconnect reused the old socket's age; the snapshot on every subscribe reset the count | Clear the age once a drop is handled; only a non-snapshot event resets | Two tests in `session_microphone_controller_test.dart`; both fail without the fix |
| US4.1: nothing said "everyone hears you" while the microphone was open | QA | `microphone_control.dart` | "Everyone hears you" / «الجميع يسمعونك» under an open microphone, also read by the screen reader | `session_room_chat_entry_test.dart`, both directions |
| The Kotlin and Swift were never compiled | QA | `tasks.md` T042 note | Local and Docker builds failed for environment reasons; CI now compiles both apps (`mobile-build.yml`, `cfecf1e`) | `android` and `ios` CI jobs |

Also fixed, from Should improve and Nice to have: the chat body removes its presence
listener; an opt-out replay without a receipt answers a conflict instead of crashing;
a failed lock notice is logged; a misplaced doc comment; `ARCHITECTURE.md` lists
`session.lock_changed`; `JOURNEY.md` T-13 and T-17 now match the code.

## Left open: Should improve

| Finding | Reviewer | Why not now |
|---|---|---|
| A call that rings while the microphone is opening is ignored; on Android, opening may itself report a focus loss | QA, Architect (opposite risks) | Only T040 on a real phone can show which happens |
| Finish and skip confirmations, and Remove, stay open after the session ends | QA | The action then fails with a clear error; small follow-up |
| US2.5: when a prepared round starts, the student goes straight to round 2 without "the teacher finished this round" | QA | Needs a short notice design |
| "Prepare round n" shows the wrong number when two rounds are already prepared | QA | The server sends only the lowest prepared round |
| The SC-003 test of 100 finishes runs without a prepared round | QA | Test strength; the two-teacher test covers the prepared path |
| "Your turn" can be announced twice, or not in Chat or People | Flutter | Needs T046 on a device |
| The whole room rebuilds on every state change | Flutter | Events are rare; performance only |
| The header height is fixed while its text grows to 200% | Flutter | Needs T045 pictures |

Nice to have, also open: number agreement in «حاضرون»; inline labels; the leave
question stays open after a removal; the round-ready line shows twice for the
teacher; the 30-student drawing centres on the student; erased people are counted
but not listed; finished-round skips are matched by timestamp.

## Store compliance

F-020 breaks no store rule. It adds no permission, no background audio, and no
foreground service, and detects calls without any phone permission.

One gap existed before F-020 and must be fixed before store submission: chat has
no way to report or block a person, no filter, and no terms to accept (Apple 1.2,
Google Play user-generated content policy). No SP item tracks it yet. SP-006 (Google
Play web deletion page) and SP-008 (privacy policy and data forms) stay open.

## Checks

| Check | Result |
|---|---|
| Go unit, contract, integration (throwaway database, dropped) | Pass |
| Go coverage | 83.06% (floor 80%). In that run one performance test timed out reading an event under machine load; it passed alone (24 s) |
| golangci-lint 2.12.2, gofmt | Pass |
| Spectral, gitleaks | Pass |
| `flutter analyze`, `dart format` | Pass |
| `flutter test test` | 1,813 passed |
| Linux integration (`queue_flow_test`) | 4 passed |
| Linux integration (`queue_late_join_opt_out_test`, `teacher_round_journey_test`) | Skipped: real-server accounts not set up |
| Android build on this machine | Not run: Gradle cannot open a loopback connection here |
| Android build in Docker | Failed twice: a dependency download, then after 24 minutes with the cause not in the log |
| Android and iPhone builds in CI (`mobile-build.yml`) | Pass |
| iPhone build on this machine | Not possible: needs a Mac |
| Pictures (T045), screen reader (T046), phones (T047, T040) | Not run |
