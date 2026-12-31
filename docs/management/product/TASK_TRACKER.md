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
| In progress | 1 | A session or branch is building it now |
| Queued | 0 | Given to a session that starts it after its current PR |
| Deferred | 3 | Left for later by a recorded decision |
| Blocked | 29 | Needs a device, a release step or Karim |
| Unowned | 2 | Nobody is on it |
| **Total** | **35** | |

**Unowned:** F-001 T090. PR 73 ticked T089, its last dependency, and Karim's deletion review is already recorded; what is left is recording fresh F-001 gate results and ticking it, which could ride with T136. F-001 T165, a clear sign-in error, came from the password reset review.

**In progress now:** F-001 T163.

**Closed by Karim on 2026-12-23 with untested parts written down:** F-001 T135, F-007 T015 and T065, and F-020 T046 and T047. F-020 T040 is done on Android.

**Later, after the first Android release:** the iPhone checks ([decision register](MVP_DECISION_REGISTER.md), 2026-12-23). They are not tasks and block nothing. They include sharing an F-011 report, whose share list must not offer "Save Image".

**Done on main, only the tick is missing:** none.

## F-001 Auth, roles and profile

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T090 | F-001 deletion gates and review | Unowned: T089 ticked in PR 73; Karim's review already recorded | none | Record fresh F-001 gate results and tick, possibly with T136 |
| T136 | Every gate unfiltered, recorded | Blocked: release closeout | none | Release closeout batch |
| T137 | New independent security review | Blocked: needs T136 | none | Release closeout batch |
| T138 | Update FEATURES, register, JOURNEY, ADR-024/027 | Blocked: needs T137 | none | Release closeout batch |
| T139 | Give Karim RC-001–RC-005 | Blocked: needs T137, then Karim | none | Release closeout batch |
| T140 | Wire owner and staff closure | Blocked: T137, F-008 in target env, Karim's approval | none | Karim's explicit approval |
| T153 | Web deletion page | Page built 2026-12-24, not published: `web/account-deletion/README.md` | none | Support email, domain, and a staff way to start the deletion |
| T154 | Email after erasure | Deferred with T153; needs an ADR | none | Same as T153 |
| T155 | Privacy policy | Blocked: Karim's legal review and the app email | none (drafts in `mobile/assets/legal/`) | Karim gives the contact and reviews |
| T163 | Try the password reset on a phone, also with an account waiting for deletion | In progress: the reset, real email and new sign-in worked on a Galaxy J7 on 2026-12-24 | Password reset session | The restore screen tried on a phone after a reset, and the language and spam placement of the email checked |
| T165 | One sign-in error in Arabic and English instead of Firebase's message | Unowned: PR 105 did most of it | none | The same message for a disabled account, and the missing sign-in tests (see `tasks.md`) |
| T175 | Staff procedures behind the promises | Blocked: lawyer; the rest is written in DEPLOYMENT.md 7.7 and 7.8 | none | Child-abuse evidence and reporting written |
| T176 | Fill placeholders and publish | Blocked: lawyer, app email, server | none | Both texts published |
| T178 | Guardian's consent for 13 to 17 | Deferred: closed trial is 18 and over | none | Lawyer's answer, then Karim |

Merged: PR 47 ticked T080; PR 45 ticked T143; PR 51 (`cc92a3e`) ticked T147, T150–T152 and T156–T160; PR 74 (`2ffa3b7`) ticked T148 and T149; PR 73 (`5eea411`) ticked T089; PR 102 (`a33885e`) merged T166 and T168, and T167 was ticked after Karim accepted the independent review for that pull request. T167's follow-ups in `tasks.md` stay open.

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
| Release rule for T048 | Run migration `000026` before this backend | Blocked: release step | none | Done at the first deployment |

## F-020 Live circle room

PR 45 merged (`80f97f4`); PR 57 ticked T050; PR 73 (`5eea411`) ticked T009.

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T045 | Pictures of every state for Karim | Blocked: Karim's review of 48 pictures at 320 dp and 200% text (PR 73) | none | Karim reviews |

## F-021 Next assignment

The first part (T001 to T021, T033, T034 and T036) merged in PR 103 (`12ff724e`). For that pull request Karim approved the look, accepted the independent review in place of his own for access and erasure (T007, T010), and approved the merge on 2026-12-24. The live room (T022 to T032, T035 and T037) is written on branch `021-next-assignment-room` (PR 117), with its [walk-through](../../../specs/021-next-assignment/evidence/room-walk-through-2026-12-24/README.md) done on 2026-12-24.

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T039 | Independent review | Done: the live room part was accepted on 2026-12-24 at `0df979ed`. The screen-reader line added after it is the reviewer's own prescribed fix | PR 117 | Nothing |
| Follow-up F4 | A slow save holds the teacher in the step until the request times out | Open | none | The teacher can leave the step while the save goes on |
| Follow-up F5 | Unsaved choices are lost without a message when the session ends or the teacher leaves | Open | none | The teacher is told, or the choices are kept |
| Follow-up | Older than F-021: when starting a session fails because the server does not answer, Retry tries to join instead of starting, so it keeps failing. Leaving and starting again works | Open | none | Retry starts the session |
| Follow-up | Older than F-021: for about two seconds after joining again, the room says that no round has started, and "Prepare a round" can be pressed | Open | none | The room says that it is loading until the round is known |

## F-011 Session summary and follow-up report

Built on branch `011-follow-up-message`; see [tasks.md](../../../specs/011-follow-up-message/tasks.md).

| Task | Title | State | Owner | What closes it |
|---|---|---|---|---|
| T027 | Share to WhatsApp from a real Android phone, in both languages | Open | none | The received picture is read on a phone |

## Other open items (not Spec-Kit tasks)

| Item | State | Owner | What closes it |
|---|---|---|---|
| Flaky integration test `TestCorrectAttendance_SharesTheCircleLock` (`backend/internal/attendance/attendance_repository_integration_test.go:418`): failed PR 47's CI and once locally; passed on re-run | Done | PR 60 (`6f43d55`) | Merged; tests only, nothing to tick |
| Signing out other devices after a password reset | Done | F-001 T166 | Approved by Karim on 2026-12-24 and built; reviewed in T167. A person already in an audio room can still stay until its 4-hour limit |

## Release gaps

What still stands between `main` and a first release, in order. Checked in the code at `9c17146` on
2026-12-23 and agreed with an independent review by Codex. Steps 1 to 4 can run side by side.

| Step | Gap | Evidence | Waits for |
|---|---|---|---|
| 1 | Reconnecting after a sudden network change was refused. A test confirmed it: with three silent connections, the room's retries after 1, 2 and 4 seconds all got HTTP 429. Now, at the limit, the server pings the person's open connections and closes those that stay silent for 3 seconds; the limit of 3 is unchanged | `dropSilentConnections` in `backend/internal/realtime/hub.go`; `hub_silent_connections_test.go` | Fixed in code; the check on a phone with Wi-Fi switched to mobile data is part of step 6 |
| 1 | The microphone stays open when an Android phone locks. On 2026-12-24 a voice was heard from a locked Galaxy J7 (Android 9), whose microphone kept recording with the screen off for three minutes without a break | F-020 FR-017a (PR 93); `specs/020-live-circle-room/evidence/phones-2026-12-24/locked-microphone.md` | Done on one phone; the longer session, and the lock-screen notification (T067), are part of step 6 |
| 2 | Done: the production example in `DEPLOYMENT.md` matches the code. It ran on one computer with dummy values; a real server, certificate and Cloudflare are step 5 | `DEPLOYMENT.md` sections 6, 8, 9 and 10 (PR 91) | Nothing |
| 3 | No signed Android release: release builds use the debug key, an unset server address falls back to the emulator or localhost, Firebase points at the test project, the app name shows as `halaqaty_mobile`, and CI builds debug only | `mobile/android/app/build.gradle.kts`, `auth_api_client.dart`, `firebase_options.dart`, `AndroidManifest.xml`, `mobile-build.yml` | Karim: signing key owner, Firebase project |
| 3 | Email enumeration protection must be on in the release's Firebase project, so sign-in does not reveal who has an account | F-001 RC-006; `firebase-livekit-testing-setup.md` | Karim: Firebase console |
| 4 | Final gates and the new independent security review, before any real person's data: student deletion and erasure are already active | F-001 T090, T136, T137 | Nobody yet |
| 5 | A real server with TLS, LiveKit, file storage and backups; migrations in order (`000026` before the backend); one rehearsed restore on it (so far only on throwaway databases); fix forward, no rollback | `DEPLOYMENT.md` sections 6 to 10 | Karim: server and domain; then steps 2 and 3 |
| 5 | Monitoring and crash reports. The API exposes `/metrics`, but nothing reads it, and the app reports no crashes | `DEPLOYMENT.md` section 7; `mobile/pubspec.yaml` | Nobody yet |
| 6 | Checks on phones with the signed app and the real server: a session of 10 to 15 minutes with chat, network change and a removed member; reminders arriving (F-006 T066) | | Steps 1 to 5 |
| 7 | Closed trial: one teacher and five students, all 18 or over (Karim, 2026-12-24) | | Karim, steps 1 to 6 |
| 8 | Closing owner and staff accounts (F-001 T140), after T137 and working notifications on the real server | `EnableStaffClosure` is not called in `backend/cmd/api/main.go` | Karim's approval |
| 9 | Store items: web deletion page, email after erasure, privacy policy, release conditions. In the profile, "Help & support" only answers "not available yet" | F-001 T138, T139, T153–T155; `profile_screen.dart` | Karim: app email, legal review |

Not needed before the closed trial: F-006 T067 (English and a timed run) and F-020 T045 (Karim's look at the pictures). iPhone checks come after the first Android release.

## Real tests left

Everything that still needs a person, a real phone or a real browser, in one place (collected 2026-12-31 from the finished work sessions). A task ID points to the detail. "Automated" runs do not close these rows.

### On an Android phone

| Test | From | Can run now? |
|---|---|---|
| Share the follow-up report to WhatsApp in Arabic and English, and read the picture that arrives | F-011 T027 | Yes |
| After a password reset, an account waiting for deletion opens the restore screen; the email's language and whether it lands in spam | F-001 T163 | Yes |
| Reports, a warning, closing an account, and the message the closed person sees | F-022 | Yes, with test accounts |
| The lock-screen notification: the 11 steps in `specs/020-live-circle-room/quickstart.md` | F-020 T067 | Yes, two phones |
| Next assignment: set it in the room and see it on the student's phone | F-021 | Yes, two phones |
| Terms of use, blocking a person, taking over a circle, and Start appearing only at the start time | F-001, F-004, F-006 | Yes |
| Schedules in English, and a person timing the creation of one | F-006 T067 | Yes, not needed for the trial |
| A session of 10 to 15 minutes with chat, a removed member, and Wi-Fi switched to mobile data | Release gaps, step 6 | Needs the server and the signed app |
| In a session, turn the network off for over a minute and on again: the room returns by itself with the microphone off; repeat with the phone locked, where it returns after unlocking | F-005 OQ-052 | Yes |
| Reminders at 1 hour, 30, 15 and 5 minutes, with the app open, in the background and closed | F-006 T066, F-008 | Needs the server |

### On the web app (F-023)

So far it was tried only in Chrome on a computer, with a fake microphone.

| Test | Can run now? |
|---|---|
| A whole lesson with a real microphone and a second person listening | Yes, on a computer |
| Firefox: sign-in, chat with a voice message, a whole lesson | Yes, on a computer |
| Safari, on a Mac or an iPhone | Needs a device |
| A phone's browser: layout, microphone, locking the screen, moving to another app | Needs HTTPS |
| A session long enough to renew the sound credential or end by itself | Yes, on a computer |
| A screen reader: sign-in, joining a circle, taking a turn | Yes, on a computer |
| The nginx setup, and downloading chat files from the storage server | Needs the server |

### On the server, once it exists

One real restore of the database and of the file storage; the alert when the server stops; the failure logs read as an operator would.

## Work left that has no Spec-Kit task

The [architecture review](../../engineering/audits/ARCHITECTURE-REVIEW-2026-12-25.md) (section 8) holds the reasons and the order for the server and app items. Work after the trial is in [AFTER_PILOT.md](AFTER_PILOT.md), and features are in [FEATURES.md](FEATURES.md#what-comes-next).

| Work | Where | When |
|---|---|---|
| Server alert script, the API's own database address with a pool of 20 and time limits, log limits, a copy of `.env`, Bot Fight Mode off | Server | Before the trial |
| Crash reports: choose a tool, or agree that testers report crashes by message | App | Before the trial, Karim decides |
| The server cuts slow requests and uploads at 15 seconds without a message | Server | Before launch |
| Two background jobs repeat all finished sessions and all chat files | Server | Before launch |
| An "update the app" page, and unknown values that do not break an old app | App and server | Before launch |
| Home's next session looks only at the month last opened in Calendar: fixed with the new Home (F-024, `specs/024-home-dashboard/`) | App | Before launch |
| Creating a circle, starting an unplanned session or sending a direct message can happen twice; a failed reply loses what it replied to | App and server | Before launch |
| A live room that keeps trying to reconnect: done in the mobile app (OQ-052). The web app still waits for a tap when the audio is lost or reading the room fails, and its retries have no random part | Web app | Before launch |
| Nightly copies of chat files and of the audit log: written and rehearsed on a development computer; set them up on the real server (`DEPLOYMENT.md` section 8) and choose the service that alerts when a night fails | Server | Before launch |
| A job that deletes old rows | Server | Before launch |
| `GET /circles/{id}/sessions` ignores `status` and `limit`, against the contract | Server | Not urgent |
| Other students get no live event when a turn is graded, and nobody gets one for a role change or a pin | Server | Not urgent |
| An invitation stays in the list after its sender left, but cannot be accepted | Server | Not urgent |
| A database failure during a "typing" event is not logged | Server | Not urgent |
| Show the request number in the app's error message, so a complaint can be traced | App | Not urgent |
| A permanent record of mute, removal and grade corrections, instead of the server log only | Server, needs an ADR | Not approved |
| Notifications while the website is closed | Web and server | Not approved |
