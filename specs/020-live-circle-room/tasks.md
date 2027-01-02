# Tasks: F-020 Live Circle Room

**Input**: [spec.md](spec.md), [plan.md](plan.md), [data-model.md](data-model.md), [contracts](contracts/queue-changes.md)

Tests come first in each phase and must fail before the code is written. `[P]` means it can
run beside its neighbours. Paths under `room/` are in
`mobile/lib/features/sessions/presentation/room/`. Mark a task done only with evidence.

## Phase 1: Room shell, entering and leaving (US1, P1)

- [X] T001 [US1] Widget tests: each of the four entrances opens the room with no main bar, in `mobile/test/widget/sessions/room_entry_test.dart`
- [X] T002 [US1] Widget tests: Leave and Back ask once in live and reconnecting, never before joining, after a failed join, or after ending; a teacher who is not the last chooses Stay and no leave request is sent; the last teacher gets the approved question; two requests share one answer; removal shows its reason, in `session_room_leave_test.dart`
- [X] T003 [US1] Tests: a tapped push, a tapped notice, and an invitation ask first; Stay opens nothing; a second notice during the question; a notice about this session stays, in `notification_history_screen_test.dart` and a new `mobile/test/widget/notifications/live_room_notice_test.dart`
- [X] T004 [US1] Add `openSessionRoom` on the root navigator and use it in all four entrances
- [X] T005 [US1] Add `requestLeave()` to the room presence; use it for Leave, Back, `main.dart`, and `notification_destination.dart`
- [X] T005a [US1] Keep the people count fresh: the server sends no event when someone comes or goes, so the room reads the list again when media reports a change, through the neutral media interface
- [X] T006 [US1] Build the shell in `room/`: header, view, notice area, and fixed bar in the bottom slot, with a test that a floating message does not cover it. Until phase 5, chat stays a page over the room
- [X] T007 [US1] Build the states: not started, joining, join failed, ended with Review attendance, removed (from the media disconnect reason)
- [X] T007a [US1] Refresh the role on reconnect and after a `403`. Today the room keeps the role it had when it connected — Done 2026-12-22: `flutter test test` 1,792 passed; `flutter analyze` clean. Entering or Try again takes `is_moderator` from the server; an automatic reconnect and a `403` on a moderator action read the person's own row (teacher or supervisor manages). Tests in `session_microphone_controller_test.dart`.
- [X] T008 [US1] Move the request-to-speak banner into the notice area, so it never covers the microphone
- [X] T009 [US1] Update the shell and room tests in all three layers that assumed the bar or the old buttons: `test/widget_test.dart`, `session_discovery_test.dart`, `calendar_screen_test.dart`, `session_room_start_join_test.dart`, `session_room_reconnect_test.dart`, `circle_retirement_test.dart`, `session_room_microphone_test.dart`, `session_room_chat_entry_test.dart`, `session_room_moderation_test.dart`, `session_room_queue_dialog_test.dart`, `queue_flow_test.dart`, `wave2_sessions_visual_test.dart`, `ux_visual_journey_test.dart` — Updated 2026-12-22: every widget file passes in `flutter test test` (1,792); the integration and picture files (`queue_flow`, `queue_late_join_opt_out`, `teacher_round_journey`, `wave2_sessions_visual`) take the fake chat and compile under `flutter analyze`, and every key they use exists. Linux run 2026-12-22 (`halaqaty-flutter-ci:local`): `queue_flow_test` 4 passed; `queue_late_join_opt_out_test` and `teacher_round_journey_test` skipped because their real-server accounts (`T048_*`, `ROUND_*`) are not set up, so they are not passing. `wave2_sessions_visual_test` cannot run on Linux (screenshots need the emulator). Open until those three run. Done 2026-12-23: Phones 2026-12-23: Samsung A52 (Android 14) and Samsung J7 Pro (Android 9) over USB, against a disposable local stack (PostgreSQL, LiveKit, MinIO, API) through `adb reverse`. On the merged code (`5fb7f31`, with PR 70 and PR 71), 33 of 34 integration files passed on each phone; `livekit_media_session_test` skips itself on Android by design and runs on Linux. `queue_flow_test` (4), `queue_late_join_opt_out_test`, `teacher_round_journey_test` and `wave2_sessions_visual_test` pass on both phones. Test-only updates for F-020: the grading picture takes the teacher's grading step (`c89922d`), and the late-join journey lets the room reconnect by itself (`5fb7f31`).

**Evidence for T001–T005 (2026-12-21):** `session_room_leave_test.dart`, `live_room_notice_test.dart`, `notification_history_screen_test.dart`, and `widget_test.dart` pass with the rest of `flutter test test`. The entry test lives in `widget_test.dart` (main bar covered) and in the four existing entrance tests, not in a separate `room_entry_test.dart`.

**Evidence for T005a–T008 (2026-12-21):** `session_room_shell_test.dart` (header, people count, removal, floating message and keyboard at 320 dp and 200% text, state pages) and the updated room tests pass with the rest of `flutter test test`. T009 is done for the widget layer; the integration and picture suites were analyzed but not run, because they need a device.

**Checkpoint**: a person can enter, stay, and leave. The old queue panels still work inside the shell.

## Phase 2: The student knows their turn (US2, P1)

- [X] T010 [P] [US2] Unit tests for the student state: before-me count, chosen, reciting, finished, skipped, opted out, no round
- [X] T011 [US2] Widget tests: skip action only while waiting or chosen; microphone highlighted when chosen and never opened, in `queue_student_panel_test.dart`
- [X] T012 [US2] Student state function and view in `room/`
- [X] T013 [US2] Circle drawing: up to 12 seats, then nearby seats and a count; hidden from the screen reader; one sentence at large text
- [X] T014 [US2] Announce a new turn once; labels in both languages in `session_ui_labels.dart`

**Evidence for T010–T014 (2026-12-22):** `test/unit/sessions/student_turn_test.dart` and `test/widget/sessions/room/student_turn_view_test.dart` were written first and failed, then pass with the rest of `flutter test test` (1,714 tests); analyze and format are clean. The state lives in `room/student_turn.dart`. The skip action now hides once the recitation starts and before a round is active. A round finished early reads "The teacher finished this round" while the finished round is shown; once the next round starts, the student sees their place in it. The integration and picture suites were analyzed, not run (no device).

## Phase 3: Server (US2, US3)

**Starts after** the erased-person changes are committed on `007-completion` and merged here.

- [X] T015 [US3] Merge [the contract changes](contracts/queue-changes.md) into `docs/contracts/openapi.yaml` and `ws_events.md`; run `make api-lint`
- [X] T016 [US3] Contract tests: finish `200`, `403` for a student, `404` for another session's round, `409`, an ended session, repeat with the same key, and the key reused for another round; reset with a stale version
- [X] T017 [US3] Integration tests: two teachers finish together; 100 repeated and concurrent finishes create no round (SC-003); a late joiner makes a finish stale; both finalization policies keep grades
- [X] T018 [US2] Integration tests: a request crossing a start ends in one valid result; start declines a pending request and emits the event; automatic approval is also refused after the start; same key, no key, and asking again after a refusal
- [X] T019 [US3] Finish command: route, handler, `RoundService.Finish`, queries in `queue_queries.go`
- [X] T020 [US3] Compare the version in `Reset`; update the tests that call it without one; `round_id` for `PUT /queue/order`
- [X] T021 [US2] Lock order and waiting-only check in `OptOutService.Request`; decline in `TurnService.Start`, with the acting teacher and its audit record; approval needs a waiting entry
- [X] T022 [US3] `next_prepared_round` for managers and `queue.round_prepared`; tests that a student receives neither, and that changing the prepared order works while another round runs
- [X] T023 [US2] `skipped_by_finish` in the queue state, with tests for a hand-skipped turn in the same round and for a session that ended
- [X] T024 Run Go unit, contract, integration, coverage, lint, and format gates

**Evidence for T015–T023 (2026-12-21):** on a throwaway database, `go test -short ./...`, `go test -tags=contract ./...` and `go test -tags=integration ./...` pass (the first parallel run failed only on memory and a shared schema name; `internal/auth`, `internal/platform/pgtx` and `tests/integration` passed when rerun alone). golangci-lint 2.12.2 reports 0 issues, gofmt is clean, and Spectral reports no errors. New tests: `tests/contract/recitation_queue_finish_contract_test.go`, `internal/queue/finish_integration_test.go`, and `TestRecitationQueueOptOut_RepeatAndAskAgainAfterDecline`. T019 needed no new query: finish reuses the round and outbox queries. T024: the combined coverage profile (unit + contract + integration, `-p 1 -timeout 60m` on Windows) gives 83.04% over `internal/` (floor 80%); the app suite passes 1,688 tests after merging `007-completion` a4baba9.

## Phase 4: The teacher has one next step (US3, P1)

- [X] T025 [P] [US3] Unit tests: every row of the story 3 table, plus a late joiner, an empty round, and a role change
- [X] T026 [US3] Controller tests: a new round shows even with a lower version; an event or a new order of a prepared round never replaces the running one; finish reuses its key on retry; a conflict refreshes the state
- [X] T027 [US3] Widget tests: confirmations for finishing, and for skipping someone reciting; none before the start; Choose the next student keeps the turn
- [X] T028 [US3] API client and controller: finish, prepared round, early-finish reason; stop using reset
- [X] T029 [US3] Next-step function and buttons; grading in place, with Back
- [X] T030 [US3] Manage round menu: choose the next student, prepare, change the order of a named round, queue settings, finish
- [X] T031 [US3] Skip requests beside the name, with a count line that does not interrupt grading
- [X] T032 [US3] Delete the old panels and dialogs that nothing uses; update their tests in all three layers: `queue_manager_panel_test.dart`, `queue_grading_*`, `session_room_queue_*`, `queue_flow_test.dart`, `queue_late_join_opt_out_test.dart`, `queue_grading_history_test.dart`, `teacher_round_journey_test.dart`

**Evidence for T025–T032 (2026-12-22):** `test/unit/sessions/next_step_test.dart` covers every row of the story 3 table plus a late joiner, an empty round, a role change and an erased student. The new `F-020 T026` group in `queue_controller_test.dart` and the `F-020 T027` group in `queue_manager_panel_test.dart` were written first and failed, then passed. The full `flutter test test` passes (1,746 tests, including the fake-backed run of `queue_flow_test.dart`); analyze and format are clean. The next step lives in `room/next_step.dart`. The client's `reset` call is gone, and so are the always-shown grading card and the reset dialog. Grading now opens in place after "Finish recitation" in a graded round, with Back. The empty-session state could not prepare a round in the first build; the test `a session with no round yet can prepare one` now covers that. Not run: `teacher_round_journey_test.dart`, `queue_grading_history_test.dart` and `queue_late_join_opt_out_test.dart` (they need a real server), and the picture suites (no device); all were analyzed. Open: the two confirmation dialogs (finish, skip while reciting) use a plain dialog and do not yet close by themselves when the session ends.

## Phase 5: Fixed controls, chat, and people (US4, P2)

**Starts after** the main session's chat changes are merged here.

- [X] T040 [US4] [US5] Throwaway trial on Android: connect, play a voice message, record one, reopen the microphone, then receive a call. Record the result in `research.md`, items 7 and 8. Needs Karim's phones — Android done 2026-12-23 on Android 14 and Android 9: [live session](evidence/phones-2026-12-23/live-session.md). Karim moved the iPhone part to after the first Android release, 2026-12-23.

- [X] T033 [US4] Widget tests: microphone stays open in chat and people; closes before recording and before playing; cannot open during either; two players, a failure, the session ending, and hiding the app during loading release it correctly; a cancelled permission prompt starts nothing — Done 2026-12-22, before the phone trial T040, which can still change it: `flutter test test` 1,778 passed; `flutter analyze` clean. Tests in `test/core/audio/voice_gate_test.dart`, `voice_note_controller_test.dart`, `chat_media_access_gate_test.dart` and `session_room_microphone_test.dart`.
- [X] T034 [US4] Widget tests: bar reachable with the keyboard open at 320 dp and 200% text; a draft survives a change of view; the new message sign appears and clears; messages are marked as read only while chat is visible — Done 2026-12-22: `flutter test test` 1,757 passed; session, chat and journey files 387 passed after the last layout fix; `flutter analyze` clean. Both directions. While typing at large text the microphone shows as a named icon, the chat strip and attach bar hide, and the bar's chat button and Back still return to the turn.
- [X] T035 [US4] Split the body from `group_chat_screen.dart`; its existing tests pass unchanged — Done 2026-12-22: `flutter test test` 1,757 passed; session, chat and journey files 387 passed after the last layout fix; `flutter analyze` clean. Body in `group_chat_body.dart`; chat tests (147) unchanged and passing.
- [X] T036 [US4] Voice-message gate in `mobile/lib/core/audio/`, used by the recorder and both players — Done 2026-12-22, before the phone trial T040, which can still change it: `flutter test test` 1,778 passed; `flutter analyze` clean. `VoiceGate` in `core/audio/voice_gate.dart`; the room registers through `SessionRoomPresence`. While it is busy the microphone shows why and cannot open.
- [X] T037 [US4] Chat view, kept alive, and the new message sign — Done 2026-12-22: `flutter test test` 1,757 passed; session, chat and journey files 387 passed after the last layout fix; `flutter analyze` clean. `GroupChatController.setVisible` defers reads while hidden.
- [X] T038 [US4] Back order: menu, then chat or people, then leave. People view with raised hands, mute, ask to speak, and remove with a confirmation; More menu with hand, mute everyone, and lock — Done 2026-12-22: `flutter test test` 1,757 passed; session, chat and journey files 387 passed after the last layout fix; `flutter analyze` clean.
- [X] T039 [US4] Update `session_room_chat_entry_test.dart`, `session_room_microphone_test.dart`, `session_room_moderation_test.dart` — Done 2026-12-22: `flutter test test` 1,757 passed; session, chat and journey files 387 passed after the last layout fix; `flutter analyze` clean. Also the other room tests, and integration/visual files (`queue_flow`, `queue_late_join_opt_out`, `teacher_round_journey`, `wave2_sessions_visual`) take the fake chat; the visual moderation picture now opens People. The Linux integration and visual runs were not run here.

## Phase 6: Interruptions (US5, P2)

- [X] T041 [US5] Unit tests with a fake source: the microphone closes once, says why, and never reopens; our own playback and short sounds do not close it — Done 2026-12-22, before the phone trial T040: `flutter test test` 1,788 passed; `flutter analyze` clean. In `test/features/sessions/application/session_interruption_test.dart`. A loss while the microphone is still opening is ignored, because the media library may take the audio itself then; T040 must confirm this on Android.
- [X] T042 [US5] `AudioInterruptions` with its Android and iPhone channels — Done 2026-12-22, before the phone trial T040: `flutter test test` 1,788 passed; `flutter analyze` clean. `core/audio/audio_interruptions.dart`; Android in `MainActivity.kt` (our own focus request, plus ringing or in-call mode on Android 12+), iPhone in `AppDelegate.swift` (interruption began). **The Kotlin and Swift are not compiled yet**: `flutter build apk` fails on this machine before compiling (Gradle: "Unable to establish loopback connection"). Compile them on the T040 trial. Reopened 2026-12-22 by the attack review: a Docker build (`halaqaty-flutter-ci:local`) also failed, once on a dependency download and once after 24 minutes for a reason the log did not show, so the native code is still unverified. The Dart side is done and tested. Compiled 2026-12-22 by the new CI workflow `mobile-build.yml` (`cfecf1e`): the `android` job (debug APK) and the `ios` job (`flutter build ios --debug --no-codesign`) pass. How calls behave on a real phone, including whether opening the microphone looks like an interruption on Android, stays with T040.
- [X] T043 [US5] Lost connection: true microphone state, close always possible, open and queue actions unavailable; XF-005 kept; Try again starts with it off. Includes the automatic reconnect of the realtime connection, 1s/2s/4s with fresh credentials (OQ-052; audit gap G-07, client side) — Done 2026-12-22, before the phone trial T040: `flutter test test` 1,788 passed; `flutter analyze` clean. Reconnect reads who is present and the queue again, without touching the audio. A connection that brought an event or stayed up 10 seconds gets all three retries again. Tests in `session_microphone_controller_test.dart`, `session_room_queue_dialog_test.dart`, and the reconnect/leave tests; the `queue_flow` journey now expects the reconnect by itself.
- [X] T043a [US4] Lock readable at all times (FR-005): the server sends `session.lock_changed`, and the room follows it (audit gap G-10, this event only) — Done 2026-12-22: `SetLock` announces every accepted change through the session event notifier (renamed from the ended-only one), with the same recipients as `session.ended`; a refused change sends nothing and a failed delivery never undoes the lock. `ws_events.md` marks the event live and documents it. Tests: `TestModeration_LockChangeIsAnnounced` (unit), `TestModerationLockChangedEventContract` (contract), and an unlock-then-lock case in `session_room_shell_test.dart`. The room already read the event. Go unit, all contract, and the session integration tests pass (throwaway database, dropped after).

**Note (2026-12-22):** T036 and T041–T043 are built from the plan before the phone trial T040. They still need T040, which stays open until Karim's phones are connected.

## Phase 7: Finish

- [X] T044 [P] `JOURNEY.md` and `JOURNEY_AR.md`: T-10 to T-17 and S-03; `ARCHITECTURE.md` event table; the F-003, F-005, and F-019 notes — Done 2026-12-22: `JOURNEY.md` T-10 to T-17 and S-03; `docs/management/arabic/JOURNEY_AR.md` teacher step 5 and student steps 3–4 (it is a summary without step IDs); `ARCHITECTURE.md` gains `queue.round_prepared`, the new `queue.round_finalized` reason, and the reconnect policy; `FEATURES.md` notes under F-003, F-005, and F-019. No diagram showed the room.
- [X] T045 Pictures of every state in both languages and themes, at 320 dp and 200% text, in `wave2_sessions_visual_test.dart`; Karim reviews them Phones 2026-12-23: all wave2 states, Arabic and English, light and dark, captured on the J7 at 320 dp and 200% text (48 pictures) in `evidence/phones-2026-12-23/j7-android9-320dp-200pct/`. Taken again after PR 79 (`b3c8768`): the room title now shows in full. To look at: in the participants list a name breaks inside a word ("المعلم / ة"). Accepted by Karim on 2027-01-02, from the 24 Arabic pictures, light and dark; the English ones were not shown. The name fault stays open in `TASK_TRACKER.md`.
- [X] T046 Screen reader walk-through on a device — 2026-12-23: the teacher's room passed in Arabic with TalkBack, [live session](evidence/phones-2026-12-23/live-session.md). Open: the student's room. Closed by Karim, 2026-12-23: the open parts were **not tested**; he accepted them as they are.
- [X] T047 Real-phone checks in [quickstart.md](quickstart.md) (SC-006). Needs Karim — 2026-12-23: a ringing and a declined mobile call on Android 14, one network drop on Android 9, and a voice message then the microphone passed, [live session](evidence/phones-2026-12-23/live-session.md). Not tested: answered, silent and internet calls (accepted by Karim), any call on Android 9, the whole session with a screen reader. Closed by Karim, 2026-12-23: the open parts were **not tested**; he accepted them as they are. iPhone checks come after the first Android release.
- [X] T048 All local gates in `AGENTS.md`; record skipped ones — Done 2026-12-22 after merging `origin/main` (`1aaaa04`): Go unit, contract, integration (throwaway database, dropped), coverage 83.06%, golangci-lint 0 issues, gofmt, Spectral, gitleaks, `flutter analyze`, `dart format`, and `flutter test test` (1,813 after the review fixes) pass. In the coverage run one performance test (`chat_delivery_performance_test`) timed out under machine load and passed alone. Skipped: the Linux integration files needing real-server accounts, the pictures, the Android and iPhone builds (see T042, T045). Record: [attack review](evidence/attack-review-2026-12-22.md), Checks.
- [X] T049 Attack review with architect, QA, backend, Flutter, and UX reviewers; fix what must be fixed — Done 2026-12-22: [record](evidence/attack-review-2026-12-22.md). Four independent reviewers (architect and backend, QA, Flutter and UX, store compliance). Four Must fix items fixed in `a0c3b68`; the fifth, compiling the native code, stays with T042 and T040.
- [X] T050 Own PR to `main` after Karim's word; bring the branch up to date with `origin/main` first (007-completion landed squashed as c4afd9e) Evidence: PR 45 merged into main as 80f97f43.

## Phase 8: The approved look (Karim, 2026-12-23)

T013 said only "circle drawing", so plain dots were built and closed. Karim noticed on the phone that the room was not the sample he approved on 2026-12-21 (option B, [live-room-focus-sample.html](../../docs/engineering/design/live-room-focus-sample.html)). These tasks bring the room to that sample; the spec still decides behaviour.

- [X] T051 [US1] [US2] [US3] The circle on the room's stage for the teacher and the student: a ring, seats with initials, a check on finished turns, the current person highlighted, and who is next or reciting in the centre, then the round and range (FR-021, FR-022; research.md, item 10) — Done 2026-12-23: `room/room_stage.dart`, tests in `room/room_stage_test.dart`. Before a round the circle shows everyone present
- [X] T052 [US1] Header with the circle's name, one bar of controls as in the sample, state pages and notices in the same look; ending the session moves into Leave — Done 2026-12-23: `room/room_layout.dart`, `room/room_views.dart`, `room/room_notices.dart`; the last teacher still gets the question of T-17 in `JOURNEY.md`
- [X] T053 [US3] Teacher: the next step stays above the bar, order rows, grading and its recited range as in the sample — Done 2026-12-23: `room/turn_layout.dart`, `queue/queue_manager_panel.dart`, `queue/queue_grading_panel.dart`
- [X] T054 [US2] Student: "Your turn now" card, order rows, and their own skip action on their row — Done 2026-12-23: `room/student_turn.dart`, `queue/queue_student_panel.dart`. The card says nothing about the microphone while disconnected (FR-019), which the sample does
- [X] T055 Tests in all three layers (widget, `integration_test/`, visual suites), `flutter analyze`, format, and the full `flutter test test` — Done 2026-12-23. On the emulator: `queue_flow`, `teacher_round_journey`, `queue_late_join_opt_out` (the last two against a real server) and `wave2_sessions_visual` (48 pictures) pass
- [X] T056 Teacher and student on the Android emulator with a real local server and LiveKit; the app beside the sample, light and dark — Done 2026-12-23 on `Halaqaty_API35`: a teacher and a student on their own database, API, Firebase Auth emulator and LiveKit; joining, both microphones, one graded turn each way, and the end passed. The room screen ran in a test app with an empty chat, not from the app's own sign-in
- [X] T057 Review by someone who did not write the code; fix the findings — Done 2026-12-23: an independent agent reviewed the change; no Must fix, four Should fix and seven Minor. All fixed

## Phase 9: The lock-screen notification (Karim, 2026-12-24)

FR-017a and FR-008 as amended on 2026-12-24; plan, "Design: the lock-screen notification". Tests come before the code they check.

- [X] T058 [US2] `studentTurn` in `application/` with the server's "next": the chosen student is not counted, and only a started round has a next. Unit tests, and the card
- [X] T059 [US5] `liveRoomNotice`: every state, its order, the open microphone, the voice message, the button, a teacher, the first entry. Unit tests
- [X] T060 [US5] `LiveRoomService` in Dart: `show`, `update`, presses, both languages, and a language change. Tests of every text over a fake channel
- [X] T061 [US5] Controller: words alone never ask for the microphone; a refused open gives its reason; no opening while a call or another app holds the audio, from the room too
- [X] T062 [US5] Room: a press or this session's push shows the session page; it acts once; the result shows in the notices or above a dialog. Widget tests in both directions
- [X] T063 [US5] Android: codes, the waiting press, the new channel, words without `startForeground`, no direct mute. JUnit tests, run by `mobile-build.yml`
- [X] T064 [P] Documents: journey, decision register, features, SP-013, test scenarios, tracker, with their Arabic copies
- [X] T065 All local gates for the change, and the checks an emulator can do; record what was skipped
- [X] T066 Attack review by people who did not write the code, 90% or more; fix the findings
- [ ] T067 Phone checks of the notification in `quickstart.md`. In part on 2027-01-01, on a J7 (Android 9) and an A52 (Android 14): showing, opening, a cancelled unlock, a changed turn and about 9 minutes locked with the microphone open passed. Open: closing from it, swiping it away, and steps 6, 7, 9, 10 and 11 (`docs/engineering/development/phone-tests-2027-01-01/README.md`)

## Coverage

| Requirement | Tasks |
|---|---|
| FR-001 to FR-006 | T001–T009, T027, T038 |
| FR-007, FR-008 | T010–T014, T058 |
| FR-009 | T011, T018, T021 |
| FR-010, FR-011 | T025, T027, T029, T030 |
| FR-012 to FR-014 | T016, T017, T019, T020, T022, T026, T028 |
| FR-015, FR-016 | T006, T033, T034, T037 |
| FR-017 | T033, T036, T040–T042, T061 |
| FR-017a | T058–T067 |
| FR-018 | T011; existing F-005 tests stay |
| FR-019 | T043, T061 |
| FR-020 | T022, T023 |
| FR-021, FR-022 | T013, T014, T034, T045, T046, T051 to T054 |
| SC-001 to SC-006 | T001, T025, T017, T041, T045, T047 |

**First useful delivery:** phases 1 and 2. Phases 1, 2, and 5 do not need the server phase.
