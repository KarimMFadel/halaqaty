# Mobile Test Scenarios

The one list of what to test in the Android app, how, and where. Use it to
decide which tests to run after a change, and what still needs a real phone.

The general policy is in [TESTING_STRATEGY.md](TESTING_STRATEGY.md), commands
and the emulator are in
[LOCAL_ENVIRONMENT_RUNBOOKS.md](LOCAL_ENVIRONMENT_RUNBOOKS.md), CI is in
[GITHUB_ACTIONS.md](../deployment/GITHUB_ACTIONS.md), and iOS is in
[PLATFORM_TESTING_LIMITATIONS.md](PLATFORM_TESTING_LIMITATIONS.md). Product
rules stay in [JOURNEY.md](../../management/product/JOURNEY.md) and the
[decision register](../../management/product/MVP_DECISION_REGISTER.md).

**Contents:** [Verdict](#verdict) · [How to use this file](#how-to-use-this-file) ·
[Which level](#which-level-does-a-scenario-belong-to) · [Scenarios](#scenarios) ·
[Cross-cutting checks](#cross-cutting-checks) · [Gap analysis](#gap-analysis) ·
[Proposed tests](#proposed-tests) · [Real-phone checks](#checks-that-still-need-a-real-phone) ·
[Devices](#device-matrix) · [Two-phone rig](#two-phone-rig) · [Sources](#sources)

## Verdict

As of 2026-12-21 the automated tests are **not enough** to make phone testing
rare, but the largest hole is closed. The screens and the server were each
tested well and almost never together. All five bugs fixed after the phone run
of 2026-12-21 were in that space, and all five now have a test that fails when
the bug returns: see [the three tests](#the-three-tests-built-on-2026-12-21).

Two of those three tests run only when somebody starts them. The proposals still
open are in [Proposed tests](#proposed-tests), and the checks that always need a
phone are in the [short list below](#checks-that-still-need-a-real-phone).

## How to use this file

- **A feature change updates its rows in the same PR.** Change the steps, the
  test file, and the level. Add a row for new behavior.
- **IDs are permanent.** Add the next number in the group. Do not renumber or
  reuse. If a behavior is removed, keep the row and write "Removed" and the date.
- **After a run, replace the last result.** Write the date, and link the bug or
  commit if it failed. Git keeps the older results.
- **Before connecting phones,** filter for level `P`, and for rows whose result
  is older than the last change to that area.
- A row says what to check, not the product rule. If the expected result
  disagrees with the decision register, the register wins.

### Reading the tables

"Test" gives paths relative to `mobile/`, unless they start with `backend/`. It
names the closest automated tests, which may not cover every step. "None" means
no test covers the scenario.

| Level | Meaning | Runs in CI |
|---|---|---|
| `U` | Unit test, one class | Yes |
| `W` | Widget test, one screen, no device | Yes |
| `F` | Integration journey with a fake server (`integration_test/fake_backed_journeys.dart`) | Yes |
| `S` | Real server and database, on the emulator | No, local only |
| `P` | Real phone | No |

"Level" is the lowest level that can prove the scenario. **Bold means today's
tests do not reach that level through the app's own screens.**

| Last result | Meaning |
|---|---|
| Phones 12-21 | Run on the two real phones on 2026-12-21, no open problem reported |
| Fixed 12-21 | Failed on phones on 2026-12-21, fixed in commit `8384916` unless the row names another. "Rechecked" means it then worked on the phones |
| Open 12-21 | Problem found on phones on 2026-12-21, not fixed |
| Not recorded as checked | Part of the phone run of 2026-12-21, but its notes give no result |
| Not on phone | No phone result recorded. Its automated test, if any, is the only evidence |

## Which level does a scenario belong to?

```mermaid
flowchart TD
    A[New or changed scenario] --> B{Does it depend on sound,<br/>a radio network, or how a phone<br/>maker manages power?}
    B -- Yes --> P[P: real phone]
    B -- No --> C{Does it cross a boundary?<br/>server, LiveKit, Firebase,<br/>or an Android permission}
    C -- Yes --> S[S: real server on the emulator<br/>or Linux, plus the contract<br/>check in CI]
    C -- No --> D{Several screens in a row?}
    D -- Yes --> F[F: journey with a fake server]
    D -- No --> E{Does a person see it?}
    E -- Yes --> W[W: widget test]
    E -- No --> U[U: unit test]
```

A scenario proven at `S` or `P` still needs fast tests below it for its error
cases. Do not repeat every error case on a phone.

## Scenarios

"Staff" means a teacher or supervisor. Unless a row says otherwise, the setup is
a signed-in user who is a member of an active circle.

### Sign-in and account (AUTH)

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| AUTH-01 | New user: register with name, email, password | Home opens, signed in | `integration_test/auth_journey_test.dart`, `test/widget/auth/auth_forms_test.dart` | **S** | Not on phone |
| AUTH-02 | Any: sign in with a correct password | Home opens | `test/widget/auth/auth_forms_test.dart` | **S** | Not on phone |
| AUTH-03 | Any: wrong password, then empty fields | Clear message, typed email stays | `test/widget/auth/auth_forms_test.dart` | W | Not on phone |
| AUTH-04 | Any: close and reopen the app | Still signed in, no welcome screen | `test/features/auth/application/auth_controller_test.dart` | **S** | Not on phone |
| AUTH-05 | Any: sign out, then sign in as another person | Nothing from the first account is visible | `test/features/auth/application/auth_controller_test.dart`, `test/widget_test.dart` | W | Not on phone |
| AUTH-06 | Any: the session is refused by the server, or the sign-in ends (password reset elsewhere, disabled or deleted account), while in use or in a live room | Returned to welcome, which says why in the person's language; protected screens and the live room closed | `test/widget_test.dart`, `test/app/ended_sign_in_test.dart` | W | Not on phone |
| AUTH-07 | Any: delete the account with the password | Confirmation, signed out, cannot sign in again | `integration_test/account_deletion_live_test.dart` | S | Not on phone |
| AUTH-08 | Any: "Forgot password?" from sign-in, send the email | Typed email carried over, same answer with or without an account, back to sign-in | `integration_test/auth_journey_test.dart`, `test/widget/auth/password_reset_test.dart` | W | Not on phone |

### Profile and language (PROF)

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| PROF-01 | Any: edit name, country, and time zone, then save | Saved and still there after reopening | `integration_test/profile_flow_test.dart` | **S** | Phones 12-21 |
| PROF-02 | Any: change the language in Profile | Whole app changes language and direction | `test/widget_test.dart` | W | Phones 12-21 |
| PROF-03 | Any: account language differs from the phone language; sign in, do not open Profile | App uses the account language at once | None | **F** | Open 12-21: uses the phone language until Profile opens |
| PROF-04 | Any: change only the language, with name or country empty | Language changes | None. `test/widget/profile/profile_form_test.dart` expects both to be required | **W** | Open 12-21: name and country are demanded first |
| PROF-05 | Any: open Data sources | Sources are listed and readable | `test/widget/profile/profile_form_test.dart` | W | Phones 12-21 |
| PROF-06 | Any: Profile, then Notifications | Notification settings open | None | **W** | Open 12-21: says "not available", though the screen exists behind the bell |
| PROF-07 | Any: on the completion form, search for the country and choose the day, month and year | Country shows by name; 31 then February clears the day and says so | `integration_test/profile_flow_test.dart`, `test/widget/profile/birth_date_field_test.dart`, `test/widget/profile/country_field_test.dart` | W | Not on phone |

### Circles and invitations (CIRC)

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| CIRC-01 | Any: open Circles | Joined circles listed, not repeated under Discover | `test/widget/circles/discover_join_screen_test.dart` | W | Phones 12-21 |
| CIRC-02 | Any: create a circle; first leave the name empty | Error on the field, then the circle and its invite link | `test/widget/circles/create_circle_screen_test.dart` | W | Phones 12-21 |
| CIRC-03 | Any: search a public circle and join | Confirmation, then joined | `integration_test/circle_join_flow_test.dart` | F | Phones 12-21 |
| CIRC-04 | Any: join when a limit is reached | Reason shown, not a general error | `integration_test/circle_join_flow_test.dart` | F | Phones 12-21 |
| CIRC-05 | Any: join with a code or pasted link; then with an invalid one | Joined; then a clear error | `test/widget/circles/discover_join_screen_test.dart` | W | Not on phone |
| CIRC-06 | Any: tap an invite link outside the app | App opens on that invitation | None. The app's Android manifest has no filter for this link | **S** | Not built |
| CIRC-07 | Teacher invites a named person as teacher; that person accepts | Role is teacher only after acceptance | `test/widget/circles/circle_invitation_management_test.dart`, `backend/tests/integration/circle_invitation_lifecycle_test.go` | **S** | Not on phone |
| CIRC-08 | Teacher: change a role, refresh the link, try the old link | Role changes; old link refused | `integration_test/circle_role_invite_flow_test.dart` | F | Not on phone |
| CIRC-09 | Student: open the circle | No staff control visible | `test/widget/circles/circle_detail_screen_test.dart` | W | Not on phone |
| CIRC-10 | Teacher: archive during a live session, then after it | Refused, then read-only | `integration_test/circle_retirement_flow_test.dart` | F | Not on phone |

### Schedule and calendar (SCHED)

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| SCHED-01 | Staff: create a weekly schedule; first with errors | Errors on the fields, then it is listed | `test/widget/scheduling/schedule_editor_test.dart`, `integration_test/schedule_management_flow_test.dart` (API calls only) | **S** | Phones 12-21 |
| SCHED-02 | Any: open the calendar and change month | Sessions of all circles, in the profile's time zone | `test/widget/scheduling/calendar_screen_test.dart`, `integration_test/schedule_calendar_flow_test.dart` (API calls only) | **S** | Phones 12-21 |
| SCHED-03 | Staff: save a time that overlaps another session | Warning with only what they may see; saving is still possible | `test/widget/scheduling/overlap_warning_test.dart`, `integration_test/schedule_overlap_flow_test.dart` (API calls only) | **S** | Not on phone |
| SCHED-04 | Staff: cancel one date of a series | Only that date changes | `test/widget/scheduling/schedule_editor_test.dart` | **S** | Not on phone |
| SCHED-05 | Any: profile time zone differs from the phone's | Times and days follow the profile | `test/features/scheduling/calendar_controller_test.dart` | U | Not on phone |

### Live session and audio (LIVE)

Setup: a session ready to start, a teacher, and one student. Microphone rules:
[ADR-020](../architecture/adr/ADR-020-voluntary-recitation-queue.md).

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| LIVE-01 | Teacher starts, student joins, first time on each phone | Both connected, microphones off, both listed | `integration_test/livekit_media_session_test.dart`, `test/features/sessions/data/livekit_media_session_test.dart` (fake room) | **S** | Fixed 12-21, rechecked |
| LIVE-02 | Student speaks, then the teacher | Each hears the other clearly | None | **P** | Waiting for the two-person check with Karim |
| LIVE-03 | Listen to a long recitation | No voice processing, no gaps | `test/features/sessions/data/livekit_media_session_test.dart` (settings only) | **P** | Waiting for the two-person check with Karim |
| LIVE-04 | Student: deny the microphone once, then permanently | Can still listen; message, then a way to settings | `test/widget/sessions/session_room_microphone_test.dart` | **S** | Not on phone |
| LIVE-05 | Teacher mutes the student; student reopens | Button off with a notice, then on | `integration_test/livekit_media_session_test.dart`, `test/features/sessions/application/session_microphone_controller_test.dart`, `backend/internal/sessions/session_moderation_service_test.go` | **S** | Not recorded as checked |
| LIVE-06 | Teacher uses mute all, then lock | Everyone else off; nobody new can enter | `test/widget/sessions/session_room_moderation_test.dart`, `backend/internal/sessions/session_moderation_service_test.go` | **S** | Phones 12-21 for lock; mute all not recorded |
| LIVE-07 | Teacher asks a student to speak | Only that student sees the banner; microphone opens only on their tap | `test/widget/sessions/session_room_microphone_test.dart` | **S** | Phones 12-21 |
| LIVE-08 | Student raises and lowers a hand | Teacher sees it change | `test/features/sessions/application/session_room_controller_test.dart` | **S** | Phones 12-21 |
| LIVE-09 | Microphone on: press Back and leave; separately, open chat or press Home | After leaving nobody hears the person. In chat, and behind Home on Android, the microphone stays on and says so (F-020 FR-016, FR-017a) | `test/widget/sessions/session_room_microphone_test.dart` | **P** | Not on phone |
| LIVE-10 | Student: lock the phone for ten minutes while the teacher recites, then open and close the microphone from the notification | Sound continues; the notification follows the turn without a sound; its button unlocks, opens the session page and acts once (F-020 FR-017a) | `test/features/sessions/application/live_room_service_test.dart`, `test/widget/sessions/session_room_press_test.dart` | **P** | Not on phone |
| LIVE-11 | Last teacher leaves | Asked to end for everyone or only leave | `test/widget/sessions/session_room_leave_test.dart` | **S** | Not on phone |
| LIVE-12 | Teacher ends the session | Student sees the ending and hears nothing more | `test/widget/sessions/session_room_reconnect_test.dart`, `backend/tests/integration/session_end_queue_convergence_test.go` | **S** | Phones 12-21 for the ending; sound not checked |
| LIVE-13 | Leave, then join again | Works, microphone off | `integration_test/livekit_media_session_test.dart`, `test/features/sessions/application/session_microphone_controller_test.dart` (fake media) | **S** | Not on phone |
| LIVE-14 | A phone call arrives, or a Bluetooth headset connects, during a session | Sound returns or moves; the microphone button stays true | None | **P** | Not on phone |
| LIVE-15 | Turn your own microphone on, then off | No message that somebody muted you | `integration_test/livekit_media_session_test.dart`, `test/features/sessions/data/livekit_media_session_test.dart` (fake room) | **S** | Fixed 12-21 in `f3b4d7e`, rechecked |
| LIVE-16 | Teacher taps End session | Asked to confirm first (JOURNEY T-17) | None | **W** | Open 12-21: ends for everyone in one tap |

### Recitation round and grading (ROUND)

Setup: LIVE-01, with no round yet. Grades:
[ADR-013](../architecture/adr/ADR-013-recitation-grade-scale.md).

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| ROUND-01 | Open the room of a session that has no round | Empty queue, no error | `integration_test/teacher_round_journey_test.dart`, `test/features/sessions/application/queue_controller_test.dart` | **S** | Fixed 12-21, rechecked |
| ROUND-02 | Teacher prepares the first round, from one Surah into the next | Round appears on both phones with both ends | `integration_test/teacher_round_journey_test.dart`, `integration_test/queue_flow_test.dart`, `backend/tests/integration/recitation_queue_round_flow_test.go` | **S** | Fixed 12-21, rechecked |
| ROUND-03 | Teacher selects next, then starts the turn | Both phones show the student reciting; microphone unchanged | `integration_test/teacher_round_journey_test.dart`, `integration_test/queue_flow_test.dart` | **S** | Fixed 12-21, rechecked |
| ROUND-04 | Teacher skips a turn | Turn closed as skipped, next can be selected | `integration_test/teacher_round_journey_test.dart`, `test/features/sessions/application/queue_controller_test.dart` | **S** | Fixed 12-21, rechecked |
| ROUND-05 | Teacher completes with a grade, note, and shorter range | Student sees them; counts use the shorter range | `integration_test/teacher_round_journey_test.dart`, `integration_test/queue_flow_test.dart`, `backend/tests/integration/recitation_queue_completion_test.go` | **S** | Phones 12-21 |
| ROUND-06 | Teacher corrects the grade | Only the new grade is shown | `integration_test/teacher_round_journey_test.dart`, `integration_test/queue_grading_history_test.dart` (API calls only) | **S** | Phones 12-21 |
| ROUND-07 | Student asks to opt out; staff decide | Request pending, then the decision shows | `integration_test/queue_late_join_opt_out_test.dart` (decision sent by API) | **S** | Open 12-21: staff cannot see or answer the request, so it waits forever |
| ROUND-08 | Student joins after the round started | Added at the end, or as the policy says | `integration_test/queue_late_join_opt_out_test.dart` | S | Not on phone |
| ROUND-09 | Teacher reorders, moves a student, changes the policy, resets | Both phones show the new state | `integration_test/queue_flow_test.dart`, `test/widget/sessions/session_room_queue_dialog_test.dart` | **S** | Not on phone |
| ROUND-10 | Staff member opens their own turn | Cannot grade or correct themselves | `test/widget/sessions/queue/queue_manager_panel_test.dart` | W | Not on phone |
| ROUND-11 | The Juz and Hizb divisions fail to load | Range can still be chosen by Surah and Ayah | `test/widget/sessions/session_room_queue_dialog_test.dart` | W | Not on phone |
| ROUND-12 | Student's turn is completed or skipped, with and without a waiting opt-out request | No opt-out button and no "awaiting approval" text | None | **W** | Open 12-21: both stay, and the button then fails |
| ROUND-13 | Teacher prepares a second round while the first is active | Current round stays on screen; Select next works | None | **S** | Open 12-21: shows the next round until a refresh, and Select next is refused |

### Excuses and attendance (ATT)

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| ATT-01 | Student: calendar session, Request excuse, send | Shown as pending on the card | `test/widget/attendance/student_excuse_screen_test.dart`, `test/widget/scheduling/calendar_screen_test.dart` | **S** | Phones 12-21 |
| ATT-02 | Staff: open the request, approve or reject | Student sees and is told the decision | `integration_test/excuse_flow_test.dart`, `test/widget/attendance/circle_excuses_screen_test.dart` | **S** | Phones 12-21 |
| ATT-03 | Student explains again after a rejection | Pending again, earlier decision kept | `integration_test/excuse_flow_test.dart` | F | Not on phone |
| ATT-04 | Staff: correct a student's attendance with a reason | New status and reason for staff and student | `test/widget/attendance/attendance_screen_test.dart`, `integration_test/attendance_flow_test.dart` (API calls only) | **S** | Phones 12-21 |
| ATT-05 | Staff: open their own attendance or excuse | No action on their own record | `test/widget/attendance/attendance_screen_test.dart`, `backend/tests/integration/attendance_excuses_access_test.go` | W | Not on phone |
| ATT-06 | Student edits a request while a reviewer has it open | Reviewer sees the new text before deciding | `test/widget/attendance/circle_excuses_screen_test.dart`, `backend/tests/integration/attendance_excuses_race_test.go` | W | Not on phone |

### Progress (PROG)

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| PROG-01 | Student: My Progress, Attendance tab | Sessions with status and recitations | `test/widget/progress/my_progress_screen_test.dart` | **S** | Phones 12-21 |
| PROG-02 | Student: map by Surah, Juz, Hizb, and Rub'; open a Surah | Coverage and status agree with the Surah screen | `integration_test/quran_divisions_flow_test.dart`, `test/widget/progress/quran_map_divisions_test.dart` | **S** | Phones 12-21 |
| PROG-03 | Student: Recitations tab, open one | Range, grade, and note | `test/widget/progress/recitation_detail_screen_test.dart` | **S** | Phones 12-21 |
| PROG-04 | Student: Insights tab, change period and circle | Rates and counts change together | `test/widget/progress/statistics_test.dart`, `backend/tests/integration/progress_statistics_test.go` | **S** | Phones 12-21 (tab opened) |
| PROG-05 | Right after ROUND-05, student opens My Progress | The new recitation is there | `integration_test/teacher_round_journey_test.dart` | **S** | Phones 12-21 |
| PROG-06 | Staff: Circle Progress, open a student | Rates, last practice, support flag | `test/widget/progress/circle_progress_screen_test.dart`, `backend/tests/integration/progress_access_matrix_test.go` | **S** | Phones 12-21 |
| PROG-07 | Teacher approves a Surah as memorized | Status and teacher shown, coverage unchanged | `test/widget/progress/assessment_test.dart`, `backend/tests/integration/progress_assessments_test.go` | **S** | Phones 12-21 |
| PROG-08 | Supervisor opens the same Surah | Cannot make an assessment | `test/widget/progress/circle_progress_screen_test.dart`, `backend/tests/integration/progress_access_matrix_test.go` | W | Not on phone |
| PROG-09 | Former staff member opens a former circle | Read-only, up to the day access ended | `test/widget/progress/former_circles_screen_test.dart`, `backend/tests/integration/progress_access_matrix_test.go` | W | Not on phone |
| PROG-10 | Staff set a student's next assignment; the student opens My Progress | The student sees exactly the parts that were set | `integration_test/next_assignment_flow_test.dart`, `test/widget/progress/next_assignment_test.dart`, `backend/tests/integration/next_assignments_access_test.go` | W | Not on phone |

The full rule-by-rule list for F-007 is its
[quickstart](../../../specs/007-student-progress-tracking/quickstart.md).

### Chat (CHAT)

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| CHAT-01 | Send a text in the circle chat | Appears once, status changes to sent | `integration_test/chat_group_flow_test.dart` | **S** | Phones 12-21 |
| CHAT-02 | Two phones open the chat; each sends | Each message arrives without refreshing, once, in order | `integration_test/chat_presence_flow_test.dart` (fake server) | **S** | Phones 12-21 |
| CHAT-03 | Record a voice note, listen, send; play it on the other phone | Same sound, right length | `integration_test/chat_media_flow_test.dart`, `test/widget/chat/chat_media_widgets_test.dart` | **P** | Not on phone |
| CHAT-04 | Send an image and a PDF; cancel one | Opens on the other side; cancelled one is not sent | `integration_test/chat_media_flow_test.dart`, `test/widget/chat/chat_media_widgets_test.dart` | **S** | Not on phone |
| CHAT-05 | Direct message between a teacher and a student | Only those two can read it | `integration_test/chat_direct_flow_test.dart` (API calls only) | **S** | Not on phone |
| CHAT-06 | Reply, search in Arabic, pin, delete | Works; deleted text disappears everywhere | `integration_test/chat_discovery_flow_test.dart`, `integration_test/chat_moderation_flow_test.dart` | F | Not on phone |
| CHAT-07 | Member is removed while the chat is open | History disappears, sending stops | `integration_test/chat_lifecycle_flow_test.dart` | F | Not on phone |

### Notifications (NOTIF)

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| NOTIF-01 | Open the list, mark one and all read | Badge matches the list | `integration_test/notification_history_flow_test.dart` | F | Phones 12-21 (list opened) |
| NOTIF-02 | Change settings and quiet hours, reopen | Choices are kept | `test/features/notifications/application/notification_preferences_controller_test.dart` | **S** | Phones 12-21 (screen opened) |
| NOTIF-03 | Sign in; the app registers the phone for push | Server accepts the registration | `test/contract/openapi_requests_test.dart` (the request only), `test/features/auth/data/fcm_token_request_test.dart` | **S** | Fixed 12-21, rechecked: the server accepts it |
| NOTIF-04 | App in the background, then closed: cause a notice, tap it | Notice arrives; tap opens the right screen | `test/widget_test.dart` (starts from a pretend tap) | **S** | Not on phone |
| NOTIF-05 | Same as NOTIF-04, phone locked and unused for an hour | Notice still arrives in reasonable time | None | **P** | Not on phone |
| NOTIF-06 | Notice arrives while in a live room, then tap it | Room stays open; the notice opens after leaving it. One about this session shows the session page | `test/widget_test.dart`, `test/widget/sessions/session_room_press_test.dart` | W | Not on phone |

### Offline and recovery (OFF)

| ID | Role and steps | Expected | Test | Level | Last result |
|---|---|---|---|---|---|
| OFF-01 | Open the app with no network | Honest offline message and Retry, not an empty list | `test/widget_test.dart` | W | Phones 12-21 |
| OFF-02 | Send a chat message offline, close the app, reconnect | Sent once | `integration_test/chat_offline_recovery_test.dart` | F | Not recorded as checked |
| OFF-03 | Live session, microphone on: turn Wi-Fi off, then on | Returns alone, however long it took, or at once with Retry; if the audio was lost too, once the app is on screen; button tells the truth | `test/features/sessions/application/session_room_reconnect_test.dart`, `test/features/sessions/application/session_microphone_controller_test.dart`, `test/widget/sessions/session_room_reconnect_test.dart` | **P** | Waiting for the two-person check with Karim |
| OFF-04 | Same, moving from Wi-Fi to mobile data | Same as OFF-03 | None | **P** | Not on phone |
| OFF-05 | Teacher completes a turn; the answer is lost; tap again | One grade, not two | `backend/tests/integration/recitation_queue_completion_test.go` | **S** | Not on phone |
| OFF-06 | Server restarts during a session | Room and queue recover without duplicates | `backend/tests/integration/recitation_queue_reliability_test.go` | **S** | Not on phone |

### Steps in JOURNEY.md with no screen yet

A search of `mobile/lib` on 2026-12-21 found no code for these approved steps.
Add rows when they are built: Google and Apple sign-in, onboarding screens, and
email verification (T-01 to T-03), invite QR code (T-06), who read a message
(T-15), leaving a circle (S-05), and an offline copy of the home screen,
members, and progress (Offline Behavior).

## Cross-cutting checks

Run the affected checks on every new or changed screen.

| ID | Check | How | Test today | Level | Last result |
|---|---|---|---|---|---|
| X-01 | Arabic and English | Both directions, long names, mixed text | `test/widget/wave5/cross_app_surfaces_audit_test.dart` | W | Open 12-21: a finished turn says "completed" in Arabic; Manage circle shows Arabic roles and buttons in English |
| X-02 | Light and dark | Readable text, visible focus | `test/widget/wave5/cross_app_theme_audit_test.dart`, `test/widget/dark_controls_audit_test.dart` | W | Phones 12-21: light on one, dark on the other |
| X-03 | Large text | 200% at 320 dp wide; then the phone's largest setting | `test/widget/progress/progress_small_phone_test.dart` and the 320 dp tests of other screens | W | Phones 12-21 at 1.7 times; the largest setting not tried |
| X-04 | TalkBack | Go through a round and grading by listening only | None by a person. `test/widget/sessions/queue/queue_grading_panel_test.dart` and others check labels | **P** | Not on phone |
| X-05 | Small and large screens | Smallest is 320 x 640 dp | `test/helpers/small_phone.dart` is the shared setup | W | Phones 12-21: 1080 x 2340 and 1080 x 2400 px |
| X-06 | Rotation | Turn the phone in a form and in a live room | None. The app does not lock rotation | **S** | Not on phone |
| X-07 | Android Back | Button and gesture, from every dialog and the live room | `test/widget/sessions/session_room_leave_test.dart` | **S** | Not on phone |
| X-08 | Notification permission | Allow, deny; Android 13 and later ask at run time | `test/features/notifications/application/notification_permission_controller_test.dart` | **S** | Not on phone |
| X-09 | Microphone explanation and permission | The first press in a live room explains first, once per account; then allow, deny, deny twice, remove it in settings and return | `test/features/sessions/application/microphone_permission_test.dart`, `test/widget/sessions/microphone_disclosure_test.dart` | **S** | Not on phone |
| X-10 | App in the background, then killed by Android | Returns signed in, no lost draft, microphone off | `test/widget/sessions/session_room_microphone_test.dart` (background only) | **S** | Not on phone |
| X-11 | App upgrade | Install the new build over the previous one, without deleting data | None | **S** | Not on phone |
| X-12 | Release build | Install a release build: sign in, join a session, receive a notice | None | **S** | Not on phone |

Network loss is covered by OFF-01 to OFF-06.

X-12 matters because debug and release builds differ. For example, the app's own
release manifest does not ask for internet access; the Firebase Messaging plugin
adds it.

## Gap analysis

### What each layer can and cannot catch

| Layer | Catches well | Cannot catch |
|---|---|---|
| Flutter unit and widget tests | Layout, wording, roles on screen, states, error handling | A wrong idea of the server or the LiveKit client. The fake repeats the same wrong idea |
| Fake-backed journeys, in CI | Moving between screens, state kept between them | The same. They also run on Linux, so nothing about Android |
| Go unit, contract, and integration tests | Rules, permissions, races, the database, the published contract | What the app really sends |
| Contract check of the app's requests, in CI | A wrong path, method, header, field, or word in any request | What the server does with it, and words chosen by a screen, such as a round type |
| Real-server Flutter files, local | Server behavior through the app's API classes | Most of the app: see below |
| Visual suites, local | How screens look on Android | Server behavior; they use fakes |
| Real phones | What the others miss, once and slowly | Regressions, because nobody repeats every row each day |

Of the eleven real-server files, six only call API classes and never open a
screen: attendance, direct chat, queue grading, and the three schedule files.
The late-join file opens the real room, but with a media client that does
nothing. Only `teacher_round_journey_test.dart` runs a whole round from the
screens, and only `livekit_media_session_test.dart` uses the real LiveKit client.

### Why the five fixed bugs passed every test

| Bug | Why tests passed | Test that catches it now |
|---|---|---|
| First join always failed: the media client waited for a disconnect event on a room that never connected | The fake room did not behave like the real one. The real-server tests use no media | LiveKit |
| A session without a round showed an error, and Prepare round did nothing | Fakes always had a round. The real-server tests prepare the round by API, before any screen opens | Teacher round |
| Start and Skip sent words the server refuses | The fake accepted any word. The real-server test sent the right word itself, so it skipped the controller that had the wrong one | Contract, teacher round |
| Push registration always got `401`: a header was missing | No test looked at the request. The contract does require the header | Contract |
| Closing your own microphone said somebody had muted you | The real client updates its own flag a moment after the call returns. The fake updated it at once | LiveKit |

The first four were fixed in `8384916`, the last in `f3b4d7e`.

```mermaid
flowchart LR
    subgraph app[App tests]
      UI[Screens] --> C[Controllers] --> FA[Fake server and<br/>fake media client]
    end
    subgraph srv[Server tests]
      GT[Go test requests] --> H[Server] --> DB[(Database)]
    end
    FA -. never compared .- H
    C ==>|contract and teacher round| H
    C ==>|LiveKit test| LK[Real LiveKit server]
```

This matches published advice. Google's engineering book says a fake should pass
the same tests as the real thing, and names unfaithful fakes and wrong
configuration as gaps that unit tests leave ([ch. 13][swe13], [ch. 14][swe14]).
Flutter's guide says only integration tests exercise the link between Dart and
native code, and advises at least one per native call ([plugins][fl-plugins]).

### The open problems tell a different story

The same run left nine open problems in the app: PROF-03, PROF-04, PROF-06,
LIVE-16, ROUND-07, ROUND-12, ROUND-13, and two under X-01. Most need no phone and
no server. They are missing questions, missing screens, and wrong words that a
widget test can check once somebody writes the scenario down. A screen review
against [JOURNEY.md](../../management/product/JOURNEY.md) before the phone run
would find this kind sooner. The run also found one server problem, outside this
list: the server keeps retrying to delete about 56 LiveKit rooms that are already
gone.

### Device testing and integration testing are different questions

An **integration test** asks whether the parts agree. An emulator is usually
enough, and Android's guide calls it the best choice in most cases
([emulator][emu]). A **device test** asks whether the real world behaves: sound,
radio, power saving. Android still says to try the app on a real device before
every release ([device][dev]). Those five bugs were integration bugs. They were
found on phones only because no lower level looked.

## Proposed tests

### The three tests built on 2026-12-21

| Test | File | Runs |
|---|---|---|
| **Contract.** Every request the app sends is compared with `docs/contracts/openapi.yaml`: path, method, headers, fields, and allowed words. A new request without a check fails the test | `mobile/test/contract/openapi_requests_test.dart` | In CI |
| **Teacher round.** The real room screen, controllers, and server: a session with no round, prepare, start, complete with a grade and a shorter range, correct, skip, end. Students join by API, and the test then reads what each student's progress shows | `mobile/integration_test/teacher_round_journey_test.dart` | Locally |
| **LiveKit.** The app's media client and a real LiveKit: first join, microphone on and off, mute by the teacher, leave, rejoin | `mobile/integration_test/livekit_media_session_test.dart` | Locally, on Linux |

The [runbook](LOCAL_ENVIRONMENT_RUNBOOKS.md#real-server-tests-on-linux) starts
everything the two local tests need, without the real Firebase project. Run both
before merging any change to sessions, the queue, or sign-in, and after every
LiveKit update.

What they do not prove:

- Sound. The LiveKit test proves connection and the microphone's state on Linux.
- The student's own screens. The teacher round checks the student side by API.
- Android's microphone question and Android's network behavior.

**The LiveKit client version matters.** Versions 2.11.0 to 2.14.0 wait for an
event that can be lost; 2.15.0 no longer does. On 2.11.0 the LiveKit test catches
the first-join bug, and even with today's fix about 1 run in 9 failed and leaving
usually took ten seconds. On 2.15.0 putting the old code back does no harm.
`pubspec.yaml` accepts any version from 2.11.0, and `pubspec.lock` is not in git,
so two computers can build different apps. Check the version before blaming the
app: `flutter pub deps --style=compact | grep livekit_client`.

The contract check lists two places where `openapi.yaml` and the server
disagree and the app follows the server: creating a session needs no request
body, and a voice upload needs `duration_seconds`.

### Still proposed

Nothing below is built, and Karim chooses. Effort is relative: small is one test
file or none, medium is a few files, large also needs setup work.

| # | Add | Where | Why | Effort |
|---|---|---|---|---|
| 4 | **One strict fake queue server** in place of the six separate ones: starts with no round and refuses words outside the contract | `mobile/test/helpers/` | Stops fakes from agreeing with our mistakes | Medium |
| 5 | **Push on the emulator.** Register, send one real notice, open it from the background and from closed | Emulator; its system image includes Google Play | Covers NOTIF-03 and NOTIF-04, which no automated test proves today | Medium |
| 6 | **Oldest and newest Android run.** The existing fake-backed journeys and one visual suite on emulators E1 and E3 | No new test code; two emulators | This page has results for Android 14 to 16 only, while the app installs on Android 7 | Small |
| 7 | **Permission and background states**, set with `adb` before the test: microphone allowed and refused, app hidden and returned | Emulator | Covers LIVE-04, X-08, X-09, X-10. Tapping Android's own dialog needs another tool, so it stays manual | Medium |
| 8 | **Release and upgrade smoke test**: install the last release, then the new one over it, and sign in | Emulator, before each release | Covers X-11 and X-12 | Small |
| 9 | **One test with the fix for each open problem**: PROF-03, PROF-04, PROF-06, LIVE-16, ROUND-07, ROUND-12, ROUND-13, X-01 | Mostly `mobile/test/widget/`; ROUND-13 also in the teacher round | Stops the same problem from coming back | Small each |

**Order:** 4 next. Proposal 9 goes with each fix. Proposals 5 to 8 belong before the
first public release.

Proposals 5 to 8 run locally, not in CI, because CI has no app server
for Flutter tests, no signed-in accounts, and no emulator
([limits](../deployment/GITHUB_ACTIONS.md#test-fixtures-and-limits)). They
protect only if somebody runs them.

**Not recommended now:** a device farm. Firebase Test Lab offers 5 real-device
and 10 virtual runs a day at no cost ([quotas][ftl-quota]), but its own FAQ does
not commit to supporting Flutter ([FAQ][ftl-faq]), although Flutter documents a
way to do it ([guide][fl-int]). It also cannot judge a two-person audio call,
and its devices would need a server they can reach. Look again when many
different phones are in use.

## Checks that still need a real phone

After proposals 5 to 8, only these need one. Until then, every bold
`S` row on a changed journey needs a manual run on the emulator or a phone.

| Check | Rows | When |
|---|---|---|
| Two people hear each other well | LIVE-02, LIVE-03 | Before each release, and after a change to media code, audio settings, or the LiveKit version |
| Nobody hears a person who left the room screen | LIVE-09 | Same |
| Listening with the phone locked; a call or a headset arrives | LIVE-10, LIVE-14 | Before the first release, then after media changes |
| Network drops or changes during a session | OFF-03, OFF-04 | Before each release |
| Push on a locked, unused phone | NOTIF-05 | Before the first release, and after push changes |
| Voice note recorded on one phone and played on the other | CHAT-03 | Before the first release, and after recorder changes |
| A round and grading with TalkBack | X-04 | Before the first release, and after a redesign of those screens |

That is one two-phone session per release, plus one when audio or push code
changes. An ordinary screen or server change does not need phones.

**Check LIVE-10 first.** A foreground service keeps the session while the phone
is locked (F-020 FR-017a); without one, Android gives an app in the background
silence from the microphone ([audio input][mic]). A locked microphone was heard on one phone on 2026-12-24;
ten minutes of listening were not measured.

## Device matrix

### Supported versions

| Fact | Value | Source |
|---|---|---|
| Oldest Android the app installs on | API 24, Android 7.0 | `mobile/android/app/build.gradle.kts` uses Flutter's default; Flutter 3.47.4 sets 24, and a built debug manifest shows 24 |
| Android version the app targets | API 36, Android 16 | Same |
| Versions Flutter supports | API 24 to 37 | [Flutter supported platforms][fl-platforms] |
| Smallest screen we design for | 320 x 640 dp | `mobile/test/helpers/small_phone.dart` |

### Real phones used

| Phone | Android | API | Screenshot size | Setup on 2026-12-21 |
|---|---|---|---|---|
| Samsung Galaxy A24 | 16 | 36 | 1080 x 2340 px | Student, Arabic, light |
| Samsung Galaxy A52 | 14 | 34 | 1080 x 2400 px | Teacher, English, dark |

Exact model numbers, and the width in dp, were not recorded. At the next run,
record them for each phone:

```powershell
adb -s <serial> shell getprop ro.product.model
adb -s <serial> shell wm size
adb -s <serial> shell wm density
```

Width in dp is the pixel width x 160 / density.

Both phones are Samsung. Another maker's phone, with different power saving,
would teach us more than a third Samsung.

### Emulators

| Slot | Android | Screen | Why | Status |
|---|---|---|---|---|
| E1 | 7.0, API 24 | Small, 320 x 640 dp | Oldest supported version and smallest screen in one run | To create |
| E2 | 15, API 35 | 1080 x 2400 px at 420 dpi, about 411 x 914 dp | The project emulator, `Halaqaty_API35` | Exists |
| E3 | Newest stable version, at least API 37 | Largest phone profile | New Android rules arrive here first | To create |

The two real phones cover API 34 and 36, so three emulators are enough. E1 and
E3 change the rule of one project emulator, so they need Karim's approval, and
the [inventory](LOCAL_ENVIRONMENT_RUNBOOKS.md#emulator) must be updated in the
same commit. Run one at a time. On 2026-12-21 only the API 35 system image was
usable; the `android-37.1` image folder existed but was empty.

What each version boundary changes for us:

- **Android 9:** a hidden app gets silence from the microphone ([audio input][mic]).
- **Android 13:** notifications need permission while the app runs, and are off
  for a new install until allowed ([permission][notif]).
- **Android 14:** text can grow to 200%, and not evenly. Android asks for testing
  at the largest size ([features][a14]).
- **Android 16, when the app targets it:** drawing behind the system bars cannot
  be turned off, and Back works in a new way ([changes][a16]).

## Two-phone rig

Use this for level `P` rows. The app is a debug build, and the server runs on
the laptop.

```mermaid
sequenceDiagram
    actor T as Teacher phone
    participant API as Server on the laptop
    participant LK as LiveKit on the laptop
    actor S as Student phone
    T->>API: Start session (LIVE-01)
    API-->>T: Media connection for the teacher
    T->>LK: Connect, microphone off
    S->>API: Join session
    API-->>S: Media connection for the student
    S->>LK: Connect, microphone off
    T->>API: Prepare round, select next, start turn (ROUND-02, ROUND-03)
    API-->>S: Queue update
    S->>LK: Student opens their own microphone (LIVE-02)
    LK-->>T: Sound
    T->>API: Complete with a grade (ROUND-05)
    API-->>S: Queue update and grade
    T->>API: End session (LIVE-12)
    API->>LK: Close the room
    API-->>S: Session ended
```

These steps describe the setup of 2026-12-21, but were not run again from this
page. Correct them at the next run.

1. **Prepare the phones.** Turn on USB debugging, connect both by cable, and join
   the same Wi-Fi as the laptop. `adb devices -l` must show both as `device`.
2. **Start the services** in the
   [inventory](LOCAL_ENVIRONMENT_RUNBOOKS.md#long-lived-services-compose-project-halaqaty-dev),
   with LiveKit. Check first that no other session is using them.
3. **Tell LiveKit the laptop's Wi-Fi address,** so the sound can reach the
   phones. Put this in a temporary file outside the repository, for example
   `$env:TEMP\livekit-phones.yml`:

   ```yaml
   services:
     livekit:
       command: ["--dev", "--bind", "0.0.0.0", "--node-ip", "<laptop-wifi-ip>"]
   ```

   ```powershell
   docker compose -f docker-compose.yml -f "$env:TEMP\livekit-phones.yml" --profile media up -d livekit
   ```

4. **Start one server** from `backend/` with `go run ./cmd/api`, after setting
   the server variables listed in `.env.example`. Set `LIVEKIT_ENDPOINT` to
   `ws://127.0.0.1:7880`. Never print the values. Windows Firewall must allow
   port 8080, and 7881 (TCP) and 7882 (UDP) for sound, on the private network.
   Open `http://<laptop-wifi-ip>:8080/health` in the phone's browser to check.
5. **Forward the two local ports,** because the server hands the phones
   addresses on `127.0.0.1` or `localhost`. Repeat after reconnecting a cable:

   ```powershell
   adb -s <serial> reverse tcp:7880 tcp:7880   # LiveKit
   adb -s <serial> reverse tcp:9000 tcp:9000   # chat files
   ```

6. **Build once and install on both,** from `mobile/`. `-r` keeps the app's data:

   ```powershell
   flutter build apk --debug "--dart-define=API_BASE_URL=http://<laptop-wifi-ip>:8080/api/v1"
   adb -s <serial> install -r build/app/outputs/flutter-apk/app-debug.apk
   ```

7. **Sign in** with one test teacher and one test student, by hand. Do not write
   account details in notes, screenshots, or this file.
8. **Run the rows.** Save screenshots in `artifacts/phone-<date>/` at the
   repository root, which Git ignores. Name them `t` for teacher or `s` for
   student, then a number and a word. From the repository root:

   ```powershell
   adb -s <serial> shell screencap -p /sdcard/shot.png
   adb -s <serial> pull /sdcard/shot.png artifacts/phone-<date>/s01-home.png
   ```

9. **For audio, use two people in two rooms,** or headphones. Two phones on one
   desk can feed back, and you hear the voice directly.
10. **Clean up.** Remove the forwards with `adb -s <serial> reverse --remove-all`,
    stop the server you started, and return LiveKit to normal with
    `docker compose --profile media up -d livekit`. Delete the temporary file.
11. **Record results** in the tables above.

Useful commands during a run:

| To test | Command |
|---|---|
| Remove the microphone permission | `adb -s <serial> shell pm revoke com.halaqaty.mobile android.permission.RECORD_AUDIO` |
| Largest text; put back the old value after | `adb -s <serial> shell settings put system font_scale 2.0` |
| Deep sleep; end with `unforce` | `adb -s <serial> shell dumpsys deviceidle force-idle` ([guide][doze]) |

Turning Wi-Fi off cuts the app server and the sound, but the cable forward for
port 7880 stays. For OFF-03 and OFF-04, unplug the cable too, or LiveKit keeps
half a connection that no real user has. Mobile data cannot reach the laptop, so
OFF-04 needs a server on the internet.

## Sources

Read on 2026-12-21. Conclusions about Halaqaty are ours.

| Topic | Source |
|---|---|
| Many small tests, fewer large ones; emulators before merge, more phones before release | [Android testing strategies][strategy] |
| Emulator, and real device before release | [Emulator][emu], [Hardware device][dev] |
| The emulator's microphone is off by default and can use the computer's | [Extended controls][emu-ext] |
| Microphone in the background, notification permission, deep sleep | [Audio input][mic], [Notification permission][notif], [Doze][doze] |
| Android 14 text size, Android 16 changes | [Android 14 features][a14], [Android 16 changes][a16] |
| Flutter test levels, integration tests, native code, platforms | [Overview][fl-overview], [Integration tests][fl-int], [Testing plugins][fl-plugins], [Supported platforms][fl-platforms] |
| Firebase Test Lab limits and Flutter support | [Quotas][ftl-quota], [FAQ][ftl-faq] |
| Fakes and larger tests | *Software Engineering at Google*, [ch. 13][swe13] and [ch. 14][swe14] |

[strategy]: https://developer.android.com/training/testing/fundamentals/strategies
[emu]: https://developer.android.com/studio/run/emulator
[emu-ext]: https://developer.android.com/studio/run/emulator-extended-controls
[dev]: https://developer.android.com/studio/run/device
[mic]: https://developer.android.com/media/platform/sharing-audio-input
[notif]: https://developer.android.com/develop/ui/views/notifications/notification-permission
[doze]: https://developer.android.com/training/monitoring-device-state/doze-standby
[a14]: https://developer.android.com/about/versions/14/features
[a16]: https://developer.android.com/about/versions/16/behavior-changes-16
[fl-overview]: https://docs.flutter.dev/testing/overview
[fl-int]: https://docs.flutter.dev/testing/integration-tests
[fl-plugins]: https://docs.flutter.dev/testing/testing-plugins
[fl-platforms]: https://docs.flutter.dev/reference/supported-platforms
[ftl-quota]: https://firebase.google.com/docs/test-lab/usage-quotas-pricing
[ftl-faq]: https://firebase.google.com/docs/test-lab/troubleshooting
[swe13]: https://abseil.io/resources/swe-book/html/ch13.html
[swe14]: https://abseil.io/resources/swe-book/html/ch14.html
