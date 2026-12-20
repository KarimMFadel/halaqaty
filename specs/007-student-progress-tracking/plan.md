# Implementation Plan: F-007 Student Progress Tracking

**Branch**: `007-student-progress-tracking` | **Date**: 2026-12-19 | **Spec**: [spec.md](spec.md)

## Summary

Show students their attendance, recitations, and Quran progress, and let circle staff review it. F-003 recitations and F-006 attendance remain the sources of truth. F-007 adds the missing history (staff periods, grade changes, memorization assessments), private excuse requests, Quran divisions, and live read queries. It also delivers the F-006, F-008, and F-001 changes it depends on, and one independent F-005 correction: microphones start off and only their owner can open them (XF-005). Managers can ask someone to speak instead (XF-006).

**Status:** Design complete; no code exists. [ADR-029](../../docs/engineering/architecture/adr/ADR-029-student-progress-access-and-history.md) is accepted (Karim, 2026-12-19). [ADR-033](../../docs/engineering/architecture/adr/ADR-033-recitation-range-across-surahs.md) (ranges across Surahs, added 2026-12-20) is proposed and needs its attack review before code.

## Technical Context

- **Language/Version**: Go 1.26; Flutter/Dart on the repository's pinned CI image
- **Dependencies**: existing pgx, Riverpod, go_router, and dio; nothing new
- **Storage**: PostgreSQL; migrations `000025`–`000028`, after F-003's `000024`
- **Testing**: Go unit, contract, and integration; Flutter unit, widget, and integration
- **Platform**: existing Go service and Flutter app, Arabic RTL first
- **Performance**: each endpoint within 500 ms for a student with 500 recitations (FEATURES AC-027)
- **Scale**: 50 concurrent users
- **Constraints**: no student data in logs or push content; no offline writes

## Constitution Check

| Gate | Before design | After design |
|---|---|---|
| Spec-first and approved scope | Pass: clarifications complete on 2026-12-19 | Pass |
| Stack | Pass | Pass: no new dependency or service |
| Authorization from PostgreSQL, per circle | Required | Pass: one scope resolver reads `circle_members` and `circle_staff_periods` |
| Schema change needs an ADR | Required | ADR-029 is accepted; ADR-033 is proposed and blocks phase 6b |
| Contract before code | Required | Pass: [proposal](contracts/progress.openapi.yaml); the first task merges it into `docs/contracts/openapi.yaml` |
| Test-first, ≥80% Go coverage | Required | Planned below |
| YAGNI | Required | Pass: no cache, job, view, or chart library |

## Design

1. **Progress package.** Add `backend/internal/progress/` with a scope resolver, queries, pure calculation functions, and handlers. Rules and tables are in [data-model.md](data-model.md).
2. **Authorization.** Every progress read resolves a scope first, and every query takes it. The client's `scope=all` is a request, never proof of access. Former-staff cutoffs apply in SQL, before pagination and totals.
3. **Staff history.** A database trigger records staff periods. The migration backfills current staff and provable earlier departures in the same locked transaction.
4. **Grade history.** `TurnService.Correct` records old and new values in its existing transaction, and skips the progress write when nothing changed. Values are stored but not exposed by an endpoint in this release.
5. **Calculations.** Go merges Ayah ranges and derives status, rates, stale state, and the support count from one ordered result set.
6. **Assessments.** Only a current teacher can append one. Responses carry `can_assess`, so the app never guesses. A suggestion is a read-time flag, not a stored task or notification.
7. **Excuses.** Add them to `backend/internal/attendance/`. An effective decision appends an attendance correction. The first finalization applies earlier approvals; repeated passes never do. A student can edit a pending reason and can answer a rejection with a new explanation. Calendar items gain the caller's role and excuse status, so only students see the action.
8. **Supervisor correction.** Allow the `supervisor` role in `CorrectAttendance` and show the existing dialog to supervisors, including the role check at `circle_detail_screen.dart:133`. Attendance rows must return `display_name`: today names come only from a joined live room, so an ended session opened from the circle reads "Member 1". Ended session tiles also show their date.
9. **Notifications.** Create both excuse types inside the source transaction. Wire the type catalog, dispatch eligibility, and mobile routing listed in [cross-feature-changes.md](contracts/cross-feature-changes.md). Opening a `grade_posted` notification now leads to its recitation, from a push and from the in-app list, through one shared destination resolver.
10. **Divisions.** Seed verified Tanzil metadata. The round form gains a Juz/Hizb/Rub' picker that fills the start and end fields with the whole division, also across Surahs (design item 13). Manual entry keeps working if divisions fail to load.
11. **Microphone (XF-005).** Today `livekit_media_session.dart` opens the microphone on connect, participants have no control of their own, and an unmute route exists although no screen offers it. Stop opening the microphone on connect, expose the local microphone state through the neutral `MediaSession`, and add the participant toggle. Remove unmuting others completely: the REST route and its contract entries, `UnmuteParticipant` in the service, gateway, and LiveKit adapter, and the mobile client and controller methods, with their tests. Keep manager mute, publish permission, and the queue as they are. Never enable LiveKit's `enable_remote_unmute`, so the media server also refuses it.
    - **Opening:** publish the first track only when the participant taps. Never publish a muted track on entry.
    - **Recitation audio:** the SDK defaults turn on noise suppression, echo cancellation, and gain control, against constitution section V. Turn off every processing option in the adapter's capture options, including voice isolation and typing-noise detection, and set Opus to at least 48 kbps explicitly. On Android this may not be enough: `LiveKitClient.initialize(bypassVoiceProcessing: true)` selects the plain microphone source, must run before WebRTC starts, and changes capture to stereo. Compare both on real Android and iOS devices before choosing, and keep the call in the adapter file. Add no setting for it; processing inside a headset or phone is the owner's responsibility. Compare speakerphone and headset on real devices, and report echo to Karim instead of turning processing back on.
    - **Reconnecting:** an automatic media reconnect keeps the microphone as it was. Leaving and rejoining, or tapping Retry, starts with it off. While audio is live, the button stays visible, even on a connection error.
    - **Leaving the screen:** Back leaves the session and disconnects audio, like Leave; so does the session ending. Today Back keeps the microphone open. Opening chat over the room turns the microphone off and says so. Sending the app to the background also turns it off; a permission prompt does not. The microphone is never open in the app without its button visible. If audio is lost for good, the room shows an error with Retry instead of "connected".
    - **Failures:** the button is disabled while a change is pending. If opening fails, it shows off with a message. A permanently denied permission offers Open settings, through a small platform channel that also reports the permission state, so no package is added. Ask for permission on the first tap, never on entry. Add the missing iOS `NSMicrophoneUsageDescription` in Arabic and English, and confirm the built Android manifest declares the microphone permission.
    - **Mute-all:** continue through every participant, then report any error. Someone who has just left counts as success. Today it stops at the first error.
12. **Request to speak (XF-006).** Add a manager-only REST action that sends one live event to the chosen participant through the existing `Hub.SendToUser`. Nothing is stored, and no push notification is sent.
    - **Server:** requires an active session, a caller who is a current teacher or supervisor, and a target who is present and is not the caller. One request per target every 15 seconds, whoever asks; use the per-process limiter pattern from chat.
    - **Participant:** a banner over the room, and over chat opened from it: "المعلم يطلب منك التحدث" / "The teacher is asking you to speak", or the supervisor wording. Buttons: "فتح الميكروفون" / "Turn on microphone" and "ليس الآن" / "Not now". Opening uses the normal microphone action, including its permission steps. If the microphone is already on, the banner only informs. It closes after 20 seconds, or when the session ends.
    - **Look:** a soft pulse, still when the device asks for reduced motion, with one screen-reader announcement and no sound, so a recitation is not disturbed.
    - **Manager:** "اطلب منه التحدث" / "Ask to speak" on each participant row, then "تم إرسال الطلب" / "Request sent" while it is limited. It does not claim that the person saw it.
13. **Ranges across Surahs (XF-007).** Follow [ADR-033](../../docs/engineering/architecture/adr/ADR-033-recitation-range-across-surahs.md): add a nullable `to_surah_id` to rounds and progress rows, keep one progress row and one grade per turn, and split only long ranges by Surah, when reading.
    - **Queue code:** `sameRoundRequest` compares the end Surah, with null equal to the start Surah. `Correct` currently passes the round's range to the progress write; it must keep the recited range.
    - **Round form:** start Surah and Ayah, end Surah and Ayah. Choosing a Surah fills its whole range. The picker fills both ends in one tap; the per-Surah choice inside a division is removed.
    - **Completing a turn:** there are two forms, the dialog opened by `_showGradeDialog` in `session_room_screen.dart` and `QueueGradingPanel`. Both show the recited start and end, prefilled from the round and editable, through one shared field group. The app sends the range only when the teacher changed it. Correcting a grade does not show it.
    - **Names and counts:** `QueueState` returns the Surah names. The forms use a constant list of the 114 Surahs for names and Ayah counts, so they do not depend on divisions.
    - **Range text:** one shared formatter for the queue, history, and details. One Surah reads as today; otherwise it shows both ends, for example "النبأ 1 – الناس 6". Notifications carry no range, and that does not change.
    - **Microphone (XF-005):** every dialog in the room covers the microphone button today, including the round form, the completion form, and the picker. One shared dialog frame shows the same microphone control inside each of them.

## Mobile and UX

Add `mobile/lib/features/progress/`; extend `attendance/` for excuses and `sessions/` for the picker.

| Screen | Entry | Content |
|---|---|---|
| My Progress | Student profile and home | Tabs: attendance history, Quran Map with a Surah/Juz/Hizb/Rub' switch, recitation log, statistics with Present, Late, Absent, and Excused counts |
| Surah detail | Map tile or recitation | Coverage bar with text ranges, recitations, assessments, last revision date |
| Recitation detail | Grade notification or recitation log | One recitation; a clear message when it is not available |
| Circle progress | Circle detail, current staff | Student list, rates, support flag with explanation, Surah insights |
| Student progress | Circle progress row | Same views, including the division switch; current teachers can switch to all circles and record assessments |
| Former circles | Staff member's profile | Read-only circles, showing the access end date |
| Session room | Existing screen | Own microphone button in the fixed header, off on entry; managers can mute a participant or everyone, with no unmute action, or ask someone to speak |
| Excuse request | Calendar session or own attendance row | Reason form and request status; edit while pending, or explain again after a rejection |
| Excuse review | Circle detail and notification | Pending and decided requests, approve or reject |

- Every screen defines loading, empty, error with retry, success, and offline states. Last loaded data may stay visible with a stale label; writes need a connection. Each empty state says why: no sessions yet, no recitations in this filter, no students, no requests, or no former circles. The UX brief holds the screen-by-state matrix.
- Status uses text and an icon, never color alone. Touch targets are at least 48dp. Arabic is verified first, then English LTR.
- An unavailable rate reads "not available", never 0%. A stale Surah reads "last revised X days ago", or "approved X days ago" when it was never recited here.
- The map is a lazy grid. Each tile has one spoken label with Surah, status, and coverage, and the layout falls back to one column at large text sizes.
- Microphone labels name the action, and participant rows name the person. A change made by a manager is announced.
- Taps to the goal: recent recitation from My Progress, 2; Surah detail, 2; excuse from the calendar, 2 plus the reason; decision from its notification, 2; own microphone, 1. The UX brief confirms them.
- Follow the existing `data/application/presentation` split: one API client per feature and one controller per screen. All destinations are named routes.
- Update widget, integration, and visual tests together when a screen's structure changes.
- The UX and UI role briefs and Karim's visual approval come before Flutter screen work.

## Delivery order

1. Merge the F-003 grade-visibility branch, merge the contracts into the canonical files, and update the schema, progress access, and session routes in `ARCHITECTURE.md`.
2. Staff periods, grade changes, and the scope resolver, with authorization tests.
3. Student history, Quran Map (US1, US2), Recitation detail, and the grade notification destination.
4. Statistics (US3), circle summaries, insights, the staff view of a student, and Former circles (US4), then assessments.
5. Supervisor attendance correction with student names, then excuses, calendar fields, and notifications (`000026`).
6. Quran divisions, progress by division, and the range picker (`000027`).
7. Microphone control (XF-005) and request to speak (XF-006). **Ships first** (Karim, 2026-12-19): today the app opens microphones on entry. It depends only on its own contract and `ARCHITECTURE.md` edits, not on step 1.
8. Ranges across Surahs (XF-007, `000028`), after step 6. Replace every server before releasing the app, and follow the rollback steps in ADR-033.

Step 5 merges before step 6, because migrations must land in number order: a lower number added later is skipped silently. Each step is one reviewable pull request and ships its backend tests before its screens.

## Security and privacy

- Karim's manual deep review covers the scope resolver, staff-period backfill, excuse privacy, supervisor correction, and the account-closure change.
- `403` responses carry no student detail. Excuse lookups return `404` to anyone without access.
- Logs record IDs, action, and outcome; never names, grades, notes, or reasons.
- Former staff never receive excuse or attendance-correction reasons.
- Nobody decides their own excuse or corrects their own attendance.
- Existing per-IP and per-user rate limits apply.

## Failure handling and operations

- **Retries:** assessments use idempotency keys, excuses allow one request per occurrence, and decisions use `expected_version`.
- **Races:** tests cover a session starting during an excuse decision, the student joining the live session during a decision, another teacher removing a member during a decision, two decisions at once, repeated finalization after a direct correction, account closure during a decision, and staff removal during a grade correction.
- **Rollout:** apply migrations, deploy the backend, then release mobile. Notification types must exist before any excuse write.
- **Rollback:** roll back code and keep the new tables. Down migrations refuse to run when the tables hold data, like `000019`.
- **Observability:** use existing request metrics and structured errors; watch latency on the progress routes.

## Project Structure

```text
specs/007-student-progress-tracking/
├── plan.md, research.md, data-model.md, quickstart.md
└── contracts/
backend/migrations/                     # 000025–000027
backend/internal/progress/              # scope, queries, calculations, handlers
backend/internal/attendance/            # excuses, supervisor correction, finalization
backend/internal/queue/                 # grade-change write
backend/internal/notifications/         # two event types
backend/internal/api/                   # routes and wiring
mobile/lib/features/progress/
mobile/lib/features/attendance/
mobile/lib/features/sessions/           # division picker, microphone, request to speak
```

**Structure Decision**: One new domain package and one new mobile feature. Other changes stay with the feature that owns them.

## Verification

[quickstart.md](quickstart.md) maps scenarios to checks. Rerun the F-001, F-003, F-005, F-006, and F-008 suites this feature touches, then every gate in `AGENTS.md`.

- **Backend:** queue tests that list migration files by name need the new ones.
- **Mobile, per new screen:** the five states, RTL and LTR, large text, role visibility, stale `409`, and lost access `403`.
- **Mobile, existing suites to update:** calendar, profile, home, circle detail, attendance, round dialog, notification history (which now asserts that a grade does not navigate), session room, `widget_test.dart`, the fakes that implement `MediaSession`, and the affected integration and visual tests.
- **Microphone:** one test drives the real adapter with a fake room and proves that connecting publishes nothing and that voice processing is off. Widget tests prove that Back, session end, and opening chat stop the microphone.

## Risks

| Risk | Handling |
|---|---|
| A query skips the former-staff cutoff | Scope is a required query argument; a role-by-endpoint test matrix covers every route |
| Division boundaries are wrong | Check that segments cover 6,236 Ayahs once, then review samples against a printed Medina Mushaf |
| Juz names vary between sources | Karim reviews the 30 names before the seed is final |
| F-007 grows through excuses and divisions | Keep them as separate, independently testable steps |
| A path to open someone else's microphone remains | Remove the route and every layer behind it; test that the old route returns `404` and that a real LiveKit room refuses a server-side unmute |

## Complexity Tracking

No constitution violations to justify.
