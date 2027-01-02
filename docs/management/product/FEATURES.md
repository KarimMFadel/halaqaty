# Halaqaty — Feature Specification & Status Board

> **Version:** 1.0 | **Status:** Implementation Phase | **Last Updated:** 2027-01-01

**Related Documents:** [FEATURES_AR.md](../arabic/FEATURES_AR.md) · [PROJECT_PLAN.md](../planning/PROJECT_PLAN.md) · [ARCHITECTURE.md](../../engineering/architecture/ARCHITECTURE.md) · [DEVELOPMENT.md](../../../DEVELOPMENT.md) · [AGENT_COLLABORATION_GUIDE.md](../../engineering/collaboration/AGENT_COLLABORATION_GUIDE.md)

This is a **living document**. It tracks every feature from proposal through delivery, hosts design discussions, and captures open questions for the team.

Acceptance criteria below describe scope, not progress. Feature status is the status in each feature heading; task status lives in `specs/*/tasks.md` (audit D-09, 2026-12-22).

**Workflow Note**: Features marked `🟡 Approved` are ready for development using Spec-Kit. To start building:

1. Run `/speckit.specify` in VS Code Copilot Chat for the feature
2. Follow all 7 Spec-Kit phases: specify → clarify → checklist → plan → tasks → analyze → implement
3. The 5 specialized agents (Golang Developer, Flutter Engineer, Architect, Tech Lead, Team Leader) will collaborate autonomously
4. See [DEVELOPMENT.md](../../../DEVELOPMENT.md) and [AGENT_COLLABORATION_GUIDE.md](../../engineering/collaboration/AGENT_COLLABORATION_GUIDE.md) for detailed workflow

---

## Priority Levels

| Level | Meaning |
|-------|---------|
| P0 | Core MVP: must launch with this |
| P1 | Important: ship in first major update |
| P2 | Enhancement: valuable but not urgent |
| P3 | Future: long-term roadmap |

---

## Status Legend

| Status | Symbol | Meaning |
|--------|--------|---------|
| Proposed | 🔵 | Feature identified; not yet reviewed by team |
| Approved | 🟡 | Team has agreed to build this |
| In Progress | 🟠 | Actively being developed |
| Done | 🟢 | Approved implementation is complete and its acceptance evidence is recorded; production release is tracked separately |
| Rejected | 🔴 | Decided not to build (with reason) |

---

## Feature Status Table

| ID | Feature | Priority | Status | Phase | Owner |
|----|---------|----------|--------|-------|-------|
| [F-001](#f-001-user-management--authentication) | User Management & Authentication | P0 | 🟢 Done† | 1 | Backend |
| [F-002](#f-002-circle-management) | Circle Management | P0 | 🟢 Done† | 1 | Full Stack |
| [F-003](#f-003-recitation-queue-system) | 🔥 Recitation Queue System | P0 | 🟢 Done | 2 | Full Stack |
| [F-004](#f-004-real-time-chat) | Real-time Chat | P0 | 🟢 Done | 1 | Backend |
| [F-005](#f-005-live-sessions-livekit) | Live Sessions (Audio-only, LiveKit) | P0 | 🟢 Done† | 2 | Full Stack |
| [F-006](#f-006-schedule--calendar) | Schedule & Calendar | P0 | 🟢 Done† | 2 | Full Stack |
| [F-007](#f-007-enhanced-student-progress-tracking) | Enhanced Student Progress Tracking | P1 | 🟢 Done† | 3 | Full Stack |
| [F-008](#f-008-notification-system) | Notification System | P1 | 🟢 Done (local scope) | 2 | Backend |
| [F-009](#f-009-built-in-digital-mushaf) | Built-in Digital Mushaf | P2 | 🔵 Proposed, after the trial | 4 | Mobile |
| [F-010](#f-010-student--teacher-dashboards) | Student & Teacher Dashboards | — | 🔴 Merged into F-007 and F-011 | — | — |
| [F-011](#f-011-reports--statistics) | Session Summary & Follow-up Report | P1 | 🟢 Done (first part) | 3 | Full Stack |
| [F-012](#f-012-multi-language-support) | More Languages | P3 | 🔵 Proposed, when asked for | 4 | Mobile |
| [F-013](#f-013-ai-tajweed-assessment) | AI Tajweed Assessment | — | 🔴 Rejected | — | — |
| [F-014](#f-014-ai-memorization-planner) | Memorization Plan (no AI) | P2 | 🔵 Proposed, after the trial | 4 | Full Stack |
| [F-015](#f-015-certificate-system) | Certificates | P3 | 🔵 Proposed, after the trial | 4 | Mobile |
| [F-016](#f-016-desktop-app) | Desktop App (Flutter) | — | 🔴 Rejected | — | — |
| [F-017](#f-017-institutional-platform) | Institutional Platform | P3 | 🔵 Proposed, after the trial | 5 | Full Stack |
| [F-018](#f-018-provider-adapter-boundaries) | Provider Adapter Boundaries | P1 | 🟢 Done | Platform | Full Stack |
| [F-019](#f-019-mobile-app-shell-and-uiux-modernization) | Mobile App Shell and UI/UX Modernization | P0 | 🟢 Done | Mobile UX | Mobile |
| [F-020](#f-020-live-circle-room) | Live Circle Room | P1 | 🟠 In Progress | 3 | Full Stack |
| [F-021](#f-021-next-assignment) | Next Assignment | P1 | 🟢 Done† | 3 | Full Stack |
| [F-022](#f-022-report-review-and-account-moderation) | Report Review and Account Moderation | P0 | 🟢 Done | 3 | Full Stack |
| [F-023](#f-023-web-app) | Web App | P1 | 🟠 In Progress | 3 | Web |
| [F-024](#f-024-home-dashboard) | Home Dashboard | P1 | 🟠 In Progress | 3 | Full Stack |
| [F-025](#f-025-google-sign-in-and-confirmed-email) | Google Sign-In and Confirmed Email | P1 | 🟡 Approved | 3 | Full Stack |

† Closed by Karim with some checks not run. He directed the closure of F-001,
F-002, F-005 and F-006 on 2026-09-30, and accepted the untested phone checks of
F-007 on 2026-12-23. He directed the closure of F-021 on 2027-01-02, after its main
path passed on two phones. An accepted check did not pass; it was not run.

### What comes next

Agreed with Karim on 2026-12-23. Everything else among F-009 to F-017 waits for what the first
teacher says after the [closed trial](TASK_TRACKER.md#release-gaps).

| Order | Work | Where it lives | Before the trial? |
|---|---|---|---|
| 1 | Password reset by email | Built in F-001 (OQ-079, T162) and tried on phones (T163) | Yes |
| 2 | Next assignment for each student | Built in [F-021](#f-021-next-assignment); its main path was tried on two phones | Yes |
| 3 | Follow-up report the teacher shares | Built in [F-011](#f-011-reports--statistics), first part, and shared from a phone (T027) | The trial does not wait for it |
| 4 | Children under 13 | A study only, no feature number yet ([after the first version](AFTER_PILOT.md)) | No |

### Built, tested on phones, ready to release

"Done" means the approved scope is built and merged. It does not mean every check ran on a real
phone, and it does not mean the feature can be released. Checked against `main` at `9c17146`,
2026-12-23, with an independent review by Codex. The rows of F-011, F-021 and F-023 and the open tasks of
F-001 and F-020 were brought up to date on 2027-01-01 from the task files. The tests still to run are in
[Real tests left](TASK_TRACKER.md#real-tests-left).

The phone column covers automated journeys on two Android phones (33 of 34 test files, in Arabic,
at `5fb7f31`) and Karim's own session with a teacher and a student. PRs 72, 78, 80, 82 and 83 merged
later, so what they added was not tried in that run.

On 2027-01-01 Karim and a script tried more on the same two phones, marked "2027-01-01" below. The
[results](../../engineering/development/phone-tests-2027-01-01/README.md) say what passed, by whom, and what is left. PRs 152,
153, 154 and 156 merged after that build and were not tried on a phone.

| Feature | Built and merged | Tested on real phones (Android, 2026-12-23 unless dated) | Left |
|---|---|---|---|
| F-001 | Yes; closing an owner's or staff account is built but switched off | Sign-up, profile, closing and restoring a student account. 2027-01-01: the terms of use, taking over a circle, and the restore screen after a password reset | T090, T136–T140, T153–T155, T165, T175, T176, T178 |
| F-002 | Yes | Joining, members, invitations, transfer | Nothing |
| F-003 | Yes | One graded turn by a teacher and a student; queue screens | Nothing. Two teachers finishing a round together was accepted without a test |
| F-004 | Yes | Group, direct and media chat, and live messages more than two minutes after opening the room. 2027-01-01: reporting and blocking | Nothing |
| F-005 | Yes | Speaking, muting, a dropped connection, a declined call. 2027-01-01: returning by itself after more than a minute without a connection | Returning after the unlock when the phone was locked, and Wi-Fi switched to mobile data ([release gaps](TASK_TRACKER.md#release-gaps), step 6) |
| F-006 | Yes | Schedules, calendar and attendance, in Arabic. 2027-01-01: Start appearing at the start time, schedules in English, and a weekly schedule created by hand in 60 seconds | T066 (reminders on a phone), T067 (a one-off session timed by hand, and English with two circles and as a supervisor) |
| F-007 | Yes | In part; the rest was accepted by Karim without a test | Run migration `000026` before the backend at the first deployment |
| F-008 | Yes, checked with the test server only | In-app history. A push reached a phone from the test server | Delivery from the real server; reminders are F-006 T066 |
| F-011 | First part | 2027-01-01: shared to WhatsApp in Arabic and English, and read there | Nothing for the first part |
| F-018 | Yes | Not applicable | Nothing |
| F-019 | Yes | The screens above | Nothing |
| F-020 | Yes | The teacher's and student's room, in Arabic. 2027-01-01: opening the microphone from the lock screen, and about 9 minutes locked with it open | The rest of the lock-screen steps (T067) |
| F-021 | Yes | 2027-01-01: the main path, in Arabic, by a teacher and a student | The smaller paths and English on a phone; see the [results](../../engineering/development/phone-tests-2027-01-01/README.md#not-tested-and-why) |
| F-022 | Built; merge approved by Karim on 2026-12-24 | 2027-01-01: reports, a warning, closing, the closed person's page, and reversal, in Arabic | `CLOSED_EMAIL_KEY` and the first app staff account on the server, and a support email address |
| F-023 | Yes, not published | Not in a phone's browser; tried in desktop Chrome with a simulated microphone | The [web tests](TASK_TRACKER.md#on-the-web-app-f-023), and the publishing steps in F-023 below |

**Ready to release: none yet.** Nothing is deployed, and there is no signed release build or published
privacy policy. See [release gaps](TASK_TRACKER.md#release-gaps). iPhone checks come after the first Android release.

---

## Detailed Feature Discussions

> The acceptance checkboxes below list scope and are not ticked as work lands. Use the status table above and each feature's `specs/*/tasks.md` for progress.

---

### F-001: User Management & Authentication

**Priority:** P0 | **Status:** 🟢 Done† | **Phase:** 1

#### Description

Secure, multi-method user registration and authentication system with role-based access control. This is the foundation everything else depends on.

**Status — 🟢 Done (built; Karim's closure of 2026-09-30):** T080 and T089 were
completed on 2026-12-22 and 2026-12-23. T135, the phone journey, was run in part and
Karim accepted the rest without a test. Open: the final gate run and a new independent security
review (T090, T136, T137), the release conditions (T138–T140), and the store items (T153–T155). See
the [task record](../../../specs/001-auth-roles-profile/tasks.md).

#### User Stories

- As a new user, I can register with email/password so I can start using Halaqaty quickly (Google and Apple later, OQ-059); phone may be added as supplementary verification
- As a registered user, I can log in securely from any device
- As a user, I can set and update my profile (name, avatar, bio)
- As a teacher, I can optionally complete verification to build trust with students

#### Acceptance Criteria

- Email/password registration
- Not built, outside the first version (OQ-059): email verification, Google Sign-In, Apple Sign-In (required by App Store policy once Google is offered on iOS), and avatar upload
- Optional phone OTP verification for an existing email/social account; phone-only accounts are prohibited by OQ-001
- Firebase Auth registration/sign-in and ID-token refresh in the Flutter client; backend-validated per-device sessions with 30-day inactivity expiry and current-device logout
- User profile: display name, avatar (stored in RustFS), bio (optional), preferred language
- Password reset via email, from the sign-in screen (OQ-079; built 2026-12-23, tried on an Android phone 2026-12-24; T163 lists what is left). The next sign-in with the new password signs out the older devices
- Account deletion after recent Firebase reauthentication: invalidate every backend session, remove the Firebase identity and non-retained personal profile data, and preserve authorized teaching history with display-name attribution. It serves accounts with no active teacher/supervisor role or owned active circle.
- Account deactivation without a time limit, and 30 days to undo a deletion before personal data, the person's messages, and their name are erased, unless a teacher chooses to leave their name for the isnad (OQ-056). Includes circle transfer or archiving for owners (OQ-006). Built in Phases 9–14 of [F-001](../../../specs/001-auth-roles-profile/tasks.md), under ADR-035. Closing an account that owns a circle or teaches or supervises in one stays switched off until T140
- Device token registration for FCM push notifications





---

### F-002: Circle Management

**Priority:** P0 | **Status:** 🟢 Done† | **Phase:** 1

#### Description

Circles are the core organizational unit. A circle is a Quran memorization group with a teacher, students, optional supervisors, and associated sessions, chat, and progress records.

**Status — 🟢 Done (built; Karim's closure of 2026-09-30):** No open tasks. The last
review task, T078, closed on 2026-12-23 on the agent reviews Karim accepted. See the
[F-002 task record](../../../specs/002-circle-management/tasks.md).

#### User Stories

- As a teacher, I can create a circle with a name, description, and rules so students know what to expect
- As a teacher, I can generate an invite code/link to share with students
- As a teacher or supervisor, I can invite a teacher or student; as a student, I can invite another student
- As a student, I can join multiple circles simultaneously with different teachers
- As a teacher or supervisor, I can assign the Supervisor role to a trusted member at any time
- As a teacher, I can set circle privacy (public/discoverable vs private/invite-only)

#### Acceptance Criteria

- Create circle: name (required, max 100 chars), description (optional, max 500 chars), circle rules (optional, max 1000 chars), max capacity (at most **30 students**, default 30; approved 2026-12-20, built in F-002 T094)
- Auto-generate a unique invite code on creation: `HLQ-` followed by 12 characters
- Shareable deep link: `halaqaty.app/join/{code}`
- In an active circle, teachers and supervisors can invite a person as teacher or student; students can invite a person as student only
- The selected role is bound to the invitation and cannot be changed during acceptance
- Invite code can be regenerated (old code invalidated) by teacher
- A user can be in up to **10 circles** (approved 2026-12-20, built in F-002 T093)
- Every member can leave a circle; the owner first transfers the circle to a teacher or supervisor of that circle who accepts, or archives it, and leaving never moves ownership; history is kept (OQ-067, OQ-006; built in F-002 T095; the app offers the transfer in the account-closure screens)
- Teacher or supervisor can assign the Supervisor role to another circle member at any time (before session, during session, after session)
- A teacher or another supervisor can revoke the Supervisor role at any time
- Circle privacy: **Public** (discoverable in explore/search) vs **Private** (invite-only)
- Circle settings: language and gender specification (male/female/mixed/unspecified); this describes the circle's student audience and does not restrict the teacher's gender
- Teacher can archive a circle (preserves all history, prevents new activity)
- Teacher can retire a circle by archiving it (with confirmation; history is retained and hard deletion is prohibited)
- Circle member list shows all members with roles, visible to all members





---

### F-003: Recitation Queue System

**Priority:** P0 | **Status:** 🟢 Done | **Phase:** 2

#### Description

The most unique and differentiating feature of Halaqaty. An intelligent, real-time ordered queue for student recitation during live sessions. This replaces the chaotic verbal ordering common in circles today.

**Status — 🟢 Done:** All F-003 implementation and verification tasks are
closed in the [F-003 task record](../../../specs/003-recitation-queue-system/tasks.md).

**Amended by [F-020](#f-020-live-circle-room) (2026-12-21):** the queue panels
become one next step for the teacher and a "Manage round" menu; a student may ask
to skip only before their recitation starts; a teacher may finish a round without
creating another. Amends F-003 FR-001, FR-004, FR-006, and OQ-007.

#### User Stories

- As a teacher, I can see all students in an ordered queue during a live session
- As a student, I can see my position in the queue and know when it's my turn
- As a teacher, I can start a new recitation round for a Surah, Juz, Hizb, Rub', or any start and end Ayah, in one Surah or across Surahs
- As a teacher, I can reset the queue to start a new round (e.g., switch from new memorization to revision)
- As a teacher/supervisor, I can reorder, skip, or move students in the queue
- As a student, I receive a notification when it's my turn to recite
- As a teacher, I can grade a student's recitation immediately after they finish

#### Why This is the Killer Feature

Current pain point: In a typical online Quran circle, the teacher verbally says "now it's Ali's turn, then Fatima, then Omar..." — this is unstructured, hard to track, and leaves no record. Halaqaty makes the queue visible, interactive, and fully logged.

#### Queue States

Each student has one entry per round. It starts as `waiting` and ends as `completed`, `skipped`, or `opted_out`; only one entry can be `reciting` at a time. These states are for display and never change audio. A new round creates new entries and keeps the old ones.

The allowed transitions are drawn once, in the [queue entry state machine](../../engineering/architecture/ARCHITECTURE.md#queue-entry-state-machine).

#### Round System — Detailed Specification

Each session consists of one or more **rounds**. A round defines:

- `round_number` — 1, 2, 3, ...
- `round_type` — `new_memorization` | `revision` | `old_revision` | `test`
- `surah_name` — e.g., "Al-Baqarah"
- `from_ayah` — integer, e.g., 1
- `to_ayah` — integer, e.g., 20

When teacher resets the queue:

1. All entries in current round are marked as final
2. A new round record is created with new Surah/Ayah range
3. All students' statuses reset to ⏳ Waiting
4. Queue ordering can be re-configured for the new round

#### Grading Scale

The following **5-grade scale** applies to all recitation entries. This is the canonical product definition; database enum values and Arabic display labels are in [ARCHITECTURE.md §4.0](../../engineering/architecture/ARCHITECTURE.md#40-domain-enumerations).

| Grade | DB Value | Arabic | Meaning |
|-------|----------|--------|---------|
| Excellent | `excellent` | ممتاز | Perfect recitation, excellent tajweed |
| Good | `good` | جيد | Minor errors, good tajweed |
| Acceptable | `acceptable` | مقبول | Notable errors, basic tajweed |
| Needs Review | `needs_review` | يحتاج مراجعة | Significant errors; review required before advancing |
| Repeat | `repeat` | إعادة | Teacher indicates that a full repeat is needed; this grade does not block manager controls |

#### Real-Time Sync Requirements

- Queue state must be visible to all session participants simultaneously
- Latency target: < 500ms from teacher action to all clients reflecting update
- Technology: WebSocket broadcast to all session participants
- Offline handling: client should show "Reconnecting..." and re-sync queue state on reconnect
- Idempotency: duplicate WebSocket events must not cause double-state changes

#### Acceptance Criteria

- Queue visible to all session participants in real-time via WebSocket
- Minimum 3 ordering modes: join order, teacher manual, supervisor manual
- Per-round metadata: Surah name, from Ayah, to Ayah, round type
- Queue can be reset unlimited times per session
- When student's turn starts: in-app and push notification sent immediately
- Teacher or supervisor can mute a participant or everyone, independently of queue turns; only the participant can open their own microphone
- Grading requirement remains configurable per round, with the circle policy as its default
- Queue turns never grant, revoke, or mute student audio; students may speak throughout an authorized session (OQ-054, ADR-020)
- Teacher notes field per grading entry (free text, max 500 chars)
- Full session log persisted after session ends
- Queue handles students who join late using the session policy; default is append to the active round
- Queue handles network disconnections gracefully (state preserved server-side)
- Student can request a temporary opt-out for the current turn; default requires teacher/supervisor approval and a session may enable automatic approval
- Teachers/supervisors can change the session's closed queue-policy settings prospectively, with defaults and audit history
- Queue processing and cleanup never block an authorized or automatic F-005 session end





#### Design Decisions

- **DD-020:** Queue state is stored server-side in PostgreSQL (not just in-memory). This ensures history is preserved and reconnecting clients can recover state.
- **DD-021:** WebSocket events are the delivery mechanism, but PostgreSQL is the source of truth.
- **DD-022:** Each round records whether grading is required. In the first version grading is optional by default and the teacher chooses per round; the circle default is a later improvement (Karim, 2026-12-22; `AFTER_PILOT.md`).
- **DD-023:** Temporary student opt-out is allowed for operational issues and is logged in queue history. Approval is required by default; a session manager may configure automatic approval.
- **DD-024:** Late-joining students append to the active round by default. Session managers may instead pre-populate all active students and preserve their pre-set positions.
- **DD-025:** A **5-grade** recitation scale was chosen to reflect the nuanced evaluation used in traditional Quranic teaching: `excellent / good / acceptable / needs_review / repeat`. The distinction between "needs targeted revision" (`needs_review`) and "must fully repeat" (`repeat`) is pedagogically significant in tajweed assessment, and aligns with established practice in Quran circles and the ijazah tradition. *(Updated from original 6-grade proposal — `very_good` was merged into `good` to reduce cognitive overhead for teachers while preserving all meaningful distinctions. Decision locked 2026-06-30.)*
- **DD-026:** Queue population, unfinished-entry finalization, opt-out approval, grade/note visibility, and grade/note correction use closed per-session policies with safe defaults. Changes are prospective and audited; safety and data-integrity invariants are not configurable. Students always see their own grades and notes (Karim, 2026-12-19). See ADR-018.
- **DD-027:** F-003 never blocks F-005 session end. Queue finalization and reciter-audio revocation are idempotent post-end convergence work.

#### Dependencies

- F-001 (User Auth)
- F-002 (Circle Management)
- F-005 (Live Sessions — queue exists within a session)
- F-008 (Notification System — turn notifications)

---

### F-004: Real-time Chat

**Priority:** P0 | **Status:** 🟢 Done | **Phase:** 1

#### Description

Full-featured messaging within circles, replacing WhatsApp/Telegram group chats and enabling structured communication between teachers and students.

**Status — 🟢 Done (built):** All tasks are closed in the
[F-004 task record](../../../specs/004-real-time-chat/tasks.md). Live messages used to stop about 60
seconds after a chat opened; this was found on two phones and fixed on 2026-12-23.

#### User Stories

- As a member, I can send messages in the circle group chat
- As a teacher, I can send a private message or voice note to a student
- As a teacher, I can pin important messages for all members to see
- As a student, I can record and send a voice note with my recitation for practice

#### Acceptance Criteria

- Group chat: one per circle, all members can participate
- Direct messages: teacher ↔ student (one-on-one); supervisor ↔ student
- **Voice messages** — record in-app, send, visualize waveform, playback; stored in RustFS
- Image attachments: JPEG, PNG; max 5MB per image
- File attachments: PDF only (for Mushaf pages, exercises); max 10MB
- Message delivery status: sent ✓ / delivered ✓✓ / read ✓✓ (blue)
- The sender can tap their own message to see who read it and when (OQ-068; app screen not built yet)
- Typing indicators ("Ali is typing...")
- Full-text message search within a circle's chat history
- Pin messages: teacher/supervisor only; max 5 pinned per circle; pinned bar shown above chat
- Reply to specific message (shows quoted preview)
- Delete own messages within 10 minutes; teachers can delete any message
- WebSocket delivery when app is open; F-008 owns all background/closed-state notifications and FCM delivery
- Offline mode: messages queued locally and sent when connection restored

> **F-005 transport dependency:** F-005 establishes the shared authenticated
> realtime ticket and topic-authorization transport. F-004 reuses it for
> circle-scoped chat topics and does not require a live session; F-005 does not
> implement chat messages, storage, events, attachments, or UI.





---

### F-005: Live Sessions (LiveKit)

**Priority:** P0 | **Status:** 🟢 Done† | **Phase:** 2

#### Description

Audio-only sessions powered by LiveKit (open-source, self-hosted WebRTC SFU). Halaqaty has no third-party 40-minute meeting limit, but caps each MVP session at 4 hours per OQ-016. This is the primary replacement for Zoom/Google Meet in MVP. Video is deferred to a separately approved post-MVP feature.

**Status — 🟢 Done (built; Karim's closure of 2026-09-30):** No open tasks; T047 and
T112–T116 were completed on 2026-12-22. Reconnecting after a sudden network
change still needs a check. See the
[F-005 task record](../../../specs/005-live-sessions-livekit/tasks.md).

**Amended by [F-020](#f-020-live-circle-room) (2026-12-21):** the session room
becomes a full-screen circle room with chat and people inside it. The microphone
may stay open in chat and closes before a voice message or when a call takes the
audio. A dropped realtime connection retries by itself (OQ-052).

#### User Stories

- As a teacher or supervisor, I can start and end an ad-hoc live session from the circle page
- As an active circle member, I can join an active session from its session card
- As a teacher or supervisor, I can mute participants, while only they can open their own microphones
- As a teacher or supervisor, I can lock the room to prevent new joiners mid-session while allowing eligible pre-lock reconnects
- As a participant, I can raise my hand to signal the teacher
- As a teacher, I can trust that live-session audio is not recorded in MVP

#### Why LiveKit?

- **Open-source:** No per-minute costs; self-hosted = full control
- **WebRTC-based:** Industry-standard, browser and mobile compatible
- **Official Flutter SDK:** `livekit_client` package with active maintenance
- **No third-party 40-minute limit:** Halaqaty controls the room lifecycle and caps MVP sessions at 4 hours
- **Audio quality control:** Can disable noise suppression, adjust bitrates — critical for Quran recitation

#### Audio Configuration (Critical)

Quran recitation requires preservation of specific phonetic qualities (tajweed) that voice-optimized audio processing can distort:

```yaml
# LiveKit room audio configuration
audio:
  codec: opus
  bitrate: 48000        # 48kbps minimum (vs Zoom's ~32kbps)
  noise_suppression: false   # OFF — preserves makhraj subtleties
  auto_gain_control: false   # OFF — consistent recitation volume
  echo_cancellation: false   # OFF where platform permits — preserves natural recitation voice
```

#### LiveKit Integration Flow

```
Step 1: Session Creation
  Teacher taps "Start Session" in Flutter app
       ↓
  Flutter → POST /api/v1/sessions/{id}/start → Go Backend
       ↓
  Go Backend calls SessionMediaGateway → LiveKit MVP adapter creates the stable opaque room derived from the session ID
       ↓
  Go Backend returns: { media_connection: { endpoint: "wss://...", credential: "opaque", expires_at: "..." } }

Step 2: Notify Circle Members
  Go Backend broadcasts WS session.started:
  { session_id: "...", circle_id: "..." }
  This event is notification metadata only. It never contains endpoint, credential, or room reference.
       ↓
  Student sees "Session started" and chooses Join
       ↓
  Flutter → POST /api/v1/sessions/{id}/join → Go Backend
       ↓
  Backend revalidates identity, active membership, session state, lock, removal, and capacity
       ↓
  Backend returns that caller's required participant-specific media_connection

Step 3: LiveKit Adapter Credential Mapping (Go Backend)
  Inside backend/internal/sessions/livekit only:
  at := auth.NewAccessToken(lkApiKey, lkApiSecret)
  grant := &auth.VideoGrant{RoomJoin: true, Room: roomName, CanPublishVideo: false} // MVP audio-only
  at.AddGrant(grant).SetIdentity(userID).SetValidFor(time.Hour)
  token, _ := at.ToJWT()

Step 4: Flutter Connects
  Session controller calls provider-neutral MediaSession.connect(mediaConnection)
       ↓
  LiveKitMediaSession privately maps endpoint + credential to livekit_client

Step 5: Media Routing
  LiveKit SFU routes audio streams between all participants
  Teacher controls (mute, remove) via Flutter → REST → Go session service → SessionMediaGateway → LiveKit adapter
```

> **Provider boundary:** LiveKit is the sole MVP session-media adapter. Session,
> queue, REST/WebSocket, and Flutter UI/state code use the provider-neutral
> boundary in [ADR-015](../../engineering/architecture/adr/ADR-015-session-media-provider-boundary.md)
> so a future approved provider can be introduced without redesigning those
> consumers. Multi-provider selection is not implemented until a second provider
> is approved. F-005 remains audio-only; a future approved video feature may
> extend the same boundary without changing the start/join connection envelope.

#### Acceptance Criteria

- Flutter package: `livekit_client` (official) integrated
- Token generation exclusively on Go backend (never client-side)
- Audio-only in MVP (no video toggle in app)
- Maximum session duration is 4 hours; a session empty for 5 minutes ends automatically (Karim, 2026-12-19)
- The last present teacher or supervisor who leaves chooses to end for everyone or leave only, and sees how many students are present (Karim, 2026-12-19)
- Teacher and supervisor controls: start/end, mute all, mute any participant, remove participant, lock/unlock room (no new joiners); F-003 queue actions never change publishing permission
- Everyone enters with the microphone off and controls their own microphone; teachers and supervisors can mute but never unmute another person (Karim, 2026-12-19; delivered by F-007)
- A teacher or supervisor can ask a participant to speak; only that participant sees the prompt and only they can open their microphone (Karim, 2026-12-19; delivered by F-007)
- Hand raise: any active participant taps 🤚 → appears in moderator UI as standalone F-005 session state; F-003 may consume it later without changing F-005 ownership
- Screen sharing is deferred to post-MVP (same feature-flag family as video)
- Session recording is disabled in MVP and deferred until a privacy consent/retention framework is approved
- Audio: Opus 48kbps+, noise suppression OFF, auto-gain OFF
- Maximum 50 participants (scalable with server resources)
- Graceful reconnection on network drop (LiveKit SDK handles this)
- `session.started` contains notification metadata only; each teacher/student receives their own `MediaConnection` exclusively through authorized start/join REST

> **F-006 attendance dependency:** F-005 persists live presence and standalone
> hand state in `session_participant_presence`; it does not classify attendance.
> F-006 owns `session_attendance`, attendance policy, and manual overrides.





---

### F-006: Schedule & Calendar

**Priority:** P0 | **Status:** 🟢 Done† | **Phase:** 2

#### Description

Owns circle recurring schedules, one-off planned sessions, each member's combined local-time calendar, and durable attendance classification/correction. Active teachers and supervisors may schedule and cancel unstarted planned occurrences and correct attendance, but never their own. Planned duration is 1–44,640 minutes (31 days), with no start-date or time-of-day scheduling cap. Attendance uses F-005 presence facts as evidence; joining a live session alone does not decide attendance. Push reminder delivery is owned by F-008. The approved F-006 product scope is recorded in [ADR-025](../../engineering/architecture/adr/ADR-025-schedule-policy-and-session-lifecycle-boundary.md) and [ADR-026](../../engineering/architecture/adr/ADR-026-schedule-occurrence-and-attendance-persistence.md).

**Status — 🟢 Done (built; Karim's closure of 2026-09-30):** T063 was completed on
2026-12-23. On 2027-01-01 schedules passed in English on a phone, and a person created a weekly one in
60 seconds. Open: reminders arriving on a real phone (T066, SC-009), and the rest of T067: a one-off
session timed by hand, and English with two circles and as a supervisor. They are not reported as passed.

**Gap-batch closure — 2026-09-27:** Karim marked the `019-gap-completion` shared batch done after its integration into `main` (`5231a49`, PR #23; branch-tip file contents match). F-006 continues in `006-schedule-calendar-attendance` using its existing Spec-Kit directory. This closes the shared branch batch, not the outstanding F-006/F-008 delivery criteria; F-019 remains Done.

#### User Stories

- As a teacher or supervisor, I can set recurring and one-off planned sessions for my circle
- As a student in multiple circles, I can see a unified calendar of all my sessions
- As a student, I receive configurable push notification reminders before sessions
- As a teacher, I can record manual attendance (override for students who called ahead)

#### Acceptance Criteria

- Multiple recurring entries per circle: selected weekdays on weekly/biweekly patterns, positive whole-number day/week intervals, or explicitly selected dates; local start time and duration, IANA planning timezone, and optional inclusive local end date
- A circle can have multiple schedule entries (e.g., Sun + Wed)
- Push notifications: configurable reminder intervals (1hr, 30min, 15min, 5min before session)
- Attendance policy consumes F-005 `session_participant_presence` facts; it classifies attendance rather than treating a join as an automatic final status
- Manual override: teacher or supervisor can mark Present / Late / Absent / Excused for any student (supervisor access approved 2026-12-19)
- Unified calendar: students in multiple circles see all sessions in one color-coded calendar view
- Overlap detection: warn the acting teacher or supervisor about same- or cross-circle commitments without blocking their choice; show eligible students their own calendar overlap warnings without restricting participation
- Planned-session lifecycle: F-005 `scheduled → active → ended` appears as Scheduled → Live → Completed; an authorized manager may separately cancel an unstarted planned occurrence. Cancelled occurrences cannot start or generate attendance; completed history remains intact

#### Circle Lifecycle State Machine

```mermaid
stateDiagram-v2
    direction LR
    [*] --> active : Teacher creates circle\n(POST /circles)

    active --> archived : Teacher archives circle\n(DELETE /circles/{id})\nAll members notified via FCM

    archived --> [*] : Data retained\n(read-only access for members)

    note right of active : Members can join/leave\nSessions can be created\nChat is live
    note right of archived : No new sessions\nNo new members\nHistory preserved
```





---

### F-007: Enhanced Student Progress Tracking

*(Enhancement of: Memorization Progress Tracking | Also delivers: F-010 student-side content)*

**Priority:** P1 | **Status:** 🟢 Done† | **Phase:** 3

**Status — 🟢 Done (built):** Merged in PR 35; Karim accepted its reviews on 2026-12-21. The phone checks were run in part on 2026-12-23, and Karim accepted the rest without a test. Locking the phone no longer closes the microphone (F-020 FR-017a). At the first deployment, migration `000026` runs before this backend. See the [validation report](../../../specs/007-student-progress-tracking/validation-report.md).

> **Technical specification:** [F-007 spec](../../../specs/007-student-progress-tracking/spec.md), [plan](../../../specs/007-student-progress-tracking/plan.md), and [ADR-029](../../engineering/architecture/adr/ADR-029-student-progress-access-and-history.md).

#### Description

Owns student session history, recitation history, the Quran Map, progress summaries, and teacher insights derived from F-003 completed turns and F-006 attendance. It distinguishes attendance from practice and preserves each completed pass and its Ayah range. F-010 was merged into F-007 and F-011 on 2026-12-23.

**Key insight — Attended ≠ Practiced:**
- **Attended (حضر):** effective F-006 attendance status is Present or Late, including after corrections; retain the visible Late label.
- **Attendance percentage (Karim, 2026-12-19):** Use eligible ended planned or ad hoc sessions with effective F-006 Present, Late, or Absent status as the denominator; count Excused only with a completed recitation, and keep its status visible either way. The percentage is unavailable when there are no eligible sessions.
- **Excuse requests (approved direction, Karim, 2026-12-19):** Students may submit a dedicated in-app request before or after a session. The reason is private to the student and current circle teachers and supervisors; reviewer notifications contain no sensitive details. One current teacher or supervisor may approve or reject; notify the student of the decision. Pending or rejected requests leave attendance unchanged; an approved absence becomes Excused, while actual Present or Late takes precedence. F-007 delivers the F-006 permission change and the F-008 notifications.
- **Practiced (تلا / راجع):** has ≥1 `recitation_queue_entries` with `status = 'completed'` in that session — including ungraded completed turns (skipped/opted_out do NOT count)
- **Attendance with recitation (Karim, 2026-12-19):** A session counts as attended when the student is Present or Late, or is Excused after a completed recitation (the Excused label stays visible). Excused without a completed recitation is excluded from the attendance percentage. A teacher or supervisor's explicit decision is final: an Absent decision is not attendance even if the student recited. A completed recitation is always kept and always resets the support-flag count, whatever the attendance status. Practice percentage counts only attended sessions and is unavailable when there are none. Attendance is secondary information: no penalty, no ranking, and no split between recitation and full-session attendance. This amends the Excused rules above where a recitation was completed. Current circle supervisors may correct attendance like teachers, with the actor, time, reason, and previous/new status recorded.
- **Attendance after leaving (Karim, 2026-12-19):** After leaving a circle, a student keeps read-only access to their own attendance from their membership period through My Progress. Other students' records and anything after they left stay hidden, and teachers of other circles still cannot see that attendance.
- **Excuse rules (Karim, 2026-12-19):** Excuse requests have no fixed deadline; reviewers see when a request was sent. Any current teacher or supervisor of the circle may change an earlier decision, with the reviewer and time recorded and the student notified. Between an excuse decision and a direct attendance correction, the latest human decision applies, except that approving an excuse never replaces Present or Late.
- **Final details (Karim, 2026-12-19):** A teacher's "needs revision" stays until a current teacher assesses the Surah again; the application only suggests it. A student may edit an excuse reason until a decision is made, and may send a new explanation after a rejection, which returns the request to review. Rejecting an approved excuse returns attendance to the status recorded before Excused: Present or Late when the student attended, otherwise Absent. Former teachers and supervisors do not see attendance-correction reasons, because they may contain private excuses. Nobody decides their own excuse or corrects their own attendance, whatever their role. Nobody gives or changes the grade or note of their own recitation either (Karim, 2026-12-20).
- **Teacher support flag (Karim, 2026-12-19):** Calculate per circle. Effective Present or Late without a completed recitation advances the count by one; unexcused absence or a completed recitation resets it. Excused pauses the count, cancellation leaves it unchanged, and corrections trigger recomputation. At ≥7, show the teacher a support flag with an explanation; there is no penalty.

**Recitation history and sharing (Karim, 2026-12-19):** Students retain their personal recitation history and Quran Map after leaving a circle. Current teachers may see cross-circle maps and recitations, including past passes; attendance and private excuses are excluded from cross-circle sharing. New memorization, revision, and different portions may progress in parallel across the same days, months, or years without overwriting passes or double-counting unique coverage or sessions. Former teachers and supervisors follow the circle access rule below.

**Granular grading for long Surahs:** Al-Baqarah and other long Surahs are graded by Ayah range (already stored in `from_ayah/to_ayah`). The Quran Map shows **coverage % per Surah** as a progress bar, not a single pass/fail grade.

**Teacher-controlled memorization (Karim, 2026-12-19):** The application tracks progress; the teacher decides mastery. A current teacher may approve a Surah as memorized at any recorded coverage, including below 100% (for example, learning completed offline), mark it as needing revision, defer, or reassess later. Record the teacher and assessment date, and show actual recorded coverage separately. When recorded coverage reaches 100%, suggest an assessment to the teacher; never require one. No grade or coverage threshold automatically grants, blocks, or removes memorized status; 30 days without revision only recommends revision. Every recitation and evaluation is preserved. When teachers disagree, the latest assessment sets the overall status; each circle's view shows its own latest assessment, and every assessment stays in history with its teacher and date. Assessment visibility follows the circle access rule below. Persistence and contracts require an ADR and alignment before implementation.

**Progress calculation (Karim, 2026-12-19):** Each recitation keeps its own grade and original date. The latest recitation represents current performance, earlier ones stay in history, and correcting an old grade does not make that recitation the latest. Completed `test` recitations count in recited-Ayah totals and unique coverage but do not change Surah status. Weeks start on Saturday for everyone, with days and weeks following the student's timezone. Rub', Hizb, and Juz divisions (Medina Mushaf), including well-known Juz names such as Juz Amma, are in scope alongside Ayah ranges.

**Circle access (Karim, 2026-12-19; supersedes the same-day supervisor-summary and former-teacher limits):** In their own circle, a current teacher (including a substitute added as a teacher) sees everything, including what happened before they joined. A current supervisor sees the same recitations, grades, attendance, statistics, and memorization assessments, but cannot assess memorization. A former teacher or supervisor keeps read-only access to everything that happened in the circle until they left, except private excuse reasons. If either the grade or the note changed after they left, both are withheld and labelled as updated later. Other circles' recitations and the cross-circle map are visible only to the student and the student's current teachers. For people who left before F-007 is released, access ends at their last recorded activity in the circle (a session they created, a turn they resolved, or an audited correction); with no recorded activity, historical access is denied.

**Grade history (Karim, 2026-12-19):** Every change to a recitation's grade or note is stored with the previous and new values, who changed it, and when. Only the latest value is shown and counted; the recitation keeps its original date. This replaces the earlier rule that grade versions are not stored.

#### Quran Map — 5 Status Colors

| Color | Status | Arabic | Rule |
|-------|--------|--------|------|
| 🟢 | `memorized` | محفوظ | A current teacher explicitly approved memorization; never derived from grades or coverage |
| 🟢⚠️ | `memorized_stale` | محفوظ · يحتاج مراجعة | `memorized` + no revision in last **30 days** |
| 🔵 | `in_revision` | قيد المراجعة | Not teacher-approved as memorized; latest record = `revision` or `old_revision` |
| 🟡 | `needs_recap` | يحتاج مراجعة | A current teacher marked needs revision (Karim, 2026-12-20); never derived from a grade |
| 🟠 | `in_progress` | جزئي / قيد الحفظ | Has records but none match above |
| ⚪ | `not_started` | لم يُبدأ | No records |

#### Acceptance Criteria

**Data Layer**
- **AC-001** `memorization_progress` auto-created on every `recitation_queue_entries` transition to `completed` (in the F-003 atomic completion transaction)
- **AC-002** Only `completed` turns generate a progress record — `skipped` and `opted_out` do NOT
- **AC-003** `memorization_progress` stores: `student_id`, `circle_id`, `session_id`, `queue_entry_id`, `surah_id` (FK), `from_ayah`, `to_ayah`, `type` (including `test`), `grade` (nullable), `notes`, `date`; `test` remains practice history but is excluded from Quran-map status derivation
- **AC-004** Quran Map and statistics read live data, so a completed turn, allowed correction, or assessment appears on the next read (proposed in ADR-029; replaces the materialized view)
- **AC-005** Grade enum updated to 5 values: `excellent / good / acceptable / needs_review / repeat` across all tables and the OpenAPI contract

**Student APIs**
- **AC-006** `GET /students/me/circles/history` — paginated list of all circles with sessions_attended, sessions_practiced, last_session_date
- **AC-007** `GET /students/me/progress` — 114-surah Quran Map (global, merged across all circles; most recent update wins for cross-circle status, subject to teacher assessments)
- **AC-008** `GET /students/me/progress?circle_id=X` — same map scoped to one circle (live query, not mat-view)
- **AC-009** `GET /students/me/sessions/history` — paginated session timeline with `attended` + `practiced` flags, completed turns with Ayah ranges and grades
- **AC-010** `GET /students/me/progress/stats` — Ayahs recited per week/month, attendance %, practice %, keyed by time bucket
- **AC-011** All student endpoints support `?circle_id=` filter; global (no filter) returns cross-circle aggregate
- **AC-012** Student cannot access another student's progress — 403 Forbidden

**Teacher APIs**
- **AC-013** `GET /circles/{id}/progress` — all students summary: attendance %, practice %, last practiced date, 🚩 teacher support flag at ≥7 under the per-circle rule above
- **AC-014** `GET /circles/{id}/progress/{userId}` — full student profile. Current teachers also get the cross-circle Surah map and recitation log; current supervisors get this circle only; former teachers and supervisors get this circle until they left
- **AC-015** `GET /circles/{id}/surah-insights` — Surahs ranked by weak grade frequency (last 30 days), with student count per Surah
- **AC-016** Teacher and supervisor access, current and former, follows the circle access rule above

**Mobile UI**
- **AC-017** Student "My Progress" section: 4 tabs — Attendance History / Quran Map / Recitation Log / Stats
- **AC-018** Attendance History: each session row shows distinct label `تلا / راجع` (practiced) vs `حضر فقط` (attended only) vs `غائب` (absent) — with icon, not color-only
- **AC-019** Quran Map: scrollable RTL grid of 114 tiles; each tile shows Surah number, Arabic name, coverage %, color badge
- **AC-020** Long Surahs (e.g., Al-Baqarah): Surah detail shows a segment bar with each recited range highlighted
- **AC-021** `memorized_stale` Surahs show ⚠️ badge — tapping it shows "Last revised X days ago"
- **AC-022** Teacher student list: 🚩 support flag visible on rows at ≥7 under the per-circle rule above; flag tooltip explains in Arabic, with no penalty
- **AC-023** All screens RTL-correct; all labels in Arabic (F-012 i18n strings)

**Quality Gates**
- **AC-024** All new API endpoints documented in `openapi.yaml` with request params, response schemas, error codes
- **AC-025** Unit tests: surah status derivation (all grade × type combinations), coverage % calculation, "practiced" flag JOIN logic
- **AC-026** Integration tests: RBAC (student isolation, teacher cross-circle access), pagination cursor correctness
- **AC-027** Query performance: all endpoints ≤500ms for a student with 500 memorization records (`EXPLAIN ANALYZE` verified)

#### New DB Objects (Summary)

| Object | Type | Purpose |
|--------|------|---------|
| `quran_divisions` | New table | Medina Mushaf 240 Rub' divisions — maps Surah+Ayah range to Juz/Hizb/Rub' |
| `circle_staff_periods`, `recitation_grade_changes`, `surah_assessments` | New tables (ADR-029) | Staff history, grade history, teacher assessments |
| `attendance_excuse_requests`, `attendance_excuse_decisions` | New tables (ADR-029) | Private excuse requests and decisions |
| `memorization_progress.surah_id` | New FK column | Normalizes surah reference (replaces `surah_name VARCHAR`) |
| `memorization_progress.updated_at` | New column | Tracks re-grades |
| Read indexes | Indexes | Live progress queries; no views (ADR-029) |

#### New API Endpoints

| Method | Path | Auth | Description |
|--------|------|------|-------------|
| GET | `/students/me/circles/history` | Student | Circle history with attendance + practice counts |
| GET | `/students/me/progress` | Student | Global 114-Surah Quran Map |
| GET | `/students/me/sessions/history` | Student | Session timeline (attended vs practiced) |
| GET | `/students/me/progress/stats` | Student | Ayahs/week charts, attendance %, practice % |
| GET | `/circles/{id}/progress` | Teacher, Supervisor (own circle) | All students summary + 🚩 flags |
| GET | `/circles/{id}/progress/{userId}` | Teacher; Supervisor and former staff (this circle only) | Student profile (cross-circle map for current teachers) |
| GET | `/circles/{id}/surah-insights` | Teacher, Supervisor (own circle) | Surahs ranked by weak grades |

#### Dependencies

| Dependency | Type |
|------------|------|
| F-003 Recitation Queue System | Hard prerequisite — progress flows from completed queue entries |
| F-005 Live Sessions | Hard prerequisite — `session_attendance` created during sessions |
| F-010 Student & Teacher Dashboards | Merged into F-007 and F-011 on 2026-12-23 |
| F-008 Notification System | Enhancement — "grade posted" notification should deep-link to recitation log |
| F-009 Digital Mushaf | Future consumer — will display `memorization_progress` data per Ayah |
| F-011 Session Summary & Follow-up Report | Reads the same progress data |

#### Out of Scope

| Item | Where |
|------|-------|
| Memorization planning | F-014 |
| AI tajweed error analysis | Rejected (F-013) |
| Follow-up report as a picture, and PDF reports | F-011 |
| Parent/guardian access | Post-MVP |
| Push notification on grade posted | F-008 |
| Student self-logging outside sessions | Decided No (OQ-020) |





---

### F-008: Notification System

**Priority:** P1 | **Status:** 🟢 Done (local scope) | **Phase:** 2

**Local completion — 2026-12-04:** All 55 top-level F-008 tasks are complete at their recorded scope. The full Android integration run recorded 38 passed and 10 skipped; the 10 skipped cases passed separately in adapted isolated journeys, which do not constitute a clean full-suite pass. iOS device validation is deferred. Remaining PR and release gates still apply; no deployment occurred. Manager deletion remains disabled and unwired pending its separate activation requirements. See [local evidence](../../engineering/development/F008-T053-LOCAL-EVIDENCE-2026-12-04.md) and the [F-008 task evidence](../../../specs/008-notification-system/tasks.md).

#### Description

Approved by Karim on 2026-09-30. Owns foreground notification history/preferences and background or closed-app delivery through FCM for approved product events, including notification obligations identified across F-001–F-007: session reminders, messages, grades, invitations, queue turns, circle/member notices, and other events already defined by their owning features. F-008 also owns circle-member notices required before manager-account deletion. The notification matrix, quiet hours, global per-type controls, 30-day history, unread behavior, and deletion-notice override are clarified in `specs/008-notification-system/spec.md`; technical design is in its plan and ADR-027. Source-feature eligibility and event authority stay with their owning features. The role-bound Circle invitation notification is active F-008 scope, including recipient history and delivery, and fires when the invitation is sent to its named recipient. The F-008 source integration follows OQ-036/ADR-010 and F-002 authorization; it will not infer a trigger from invite-code sharing or circle joining.

#### Notification Matrix

| Event | Push (FCM) | In-App (WS) | Configurable OFF? |
|-------|-----------|------------|------------------|
| Session reminder (1hr/30min/15min/5min) | ✅ | ✅ | ✅ |
| New group message | ✅ | ✅ | ✅ |
| New private message | ✅ | ✅ | ❌ (always on) |
| Grade posted | ✅ | ✅ | ✅ |
| Circle invitation (role-bound, addressed recipient) | ✅ | ✅ | ❌ |
| Queue: "You're next!" | ✅ | ✅ | ❌ |
| Queue: "Your turn!" | ✅ | ✅ | ❌ |
| Student joined circle (→ eligible teacher) | ✅ | ✅ | ✅ (default ON; global) |
| Circle archived (→ eligible members) | ✅ | ✅ | ✅ (default ON; global) |
| Session started (→ authorized subscribers) | ✅ | ✅ | ✅ (default ON; global) |
| Session ended (→ joined participants) | ✅ | ✅ | ✅ (default ON; global) |

#### Acceptance Criteria

- FCM integration for background/closed state
- WebSocket-based in-app notification bell for foreground state
- Configurable types default ON; turning one OFF mutes F-008 push and foreground alerts while retaining history/unread; always-on types cannot be disabled
- Quiet hours default to 10pm–7am in the profile IANA timezone; quiet hours suppress push/sound but retain in-app history and unread state
- Notification history shows the last 30 days; opening one notice marks only that item read, while opening the list does not
- Unread count is server-authoritative in the app; native app-icon badges synchronize where supported and enabled
- FCM registration supports Android, iOS, and web tokens; authenticated logout/account switch detaches only the current device token before local sign-out, and raw tokens are never returned or logged
- Manager-deletion notices are durably written with circle archival/account closure, bypass ordinary archive preference, and remain subject to quiet hours

---

### F-009: Built-in Digital Mushaf

**Priority:** P2 | **Status:** 🔵 Proposed, after the trial | **Phase:** 4

#### Description

Show the Ayahs of the current recitation (Uthmani script) to the teacher, and let the teacher mark a word or an Ayah where the student made a mistake, so the student can return to it later. This is not a general reading app.

Rewritten on 2026-12-23: the earlier scope was a full page-by-page Mushaf with screen sharing. The research found little demand for a shared live page, and some for saved mistakes. Ask the first teacher which Mushaf they follow in and how they record mistakes before approving it.

#### Acceptance Criteria

- The teacher sees the text of the recited range during the turn
- The teacher marks a mistake on a word or an Ayah; the student sees it in their record
- During a memorisation turn, the text is hidden from the reciting student unless the teacher shows it

---

### F-010: Student & Teacher Dashboards

**Status:** 🔴 Merged into F-007 and F-011 (Karim, 2026-12-23)

F-007 already built the student's progress screens and the teacher's circle progress screen. The missing session summary moved to F-011. One view of all a teacher's students across circles waits until a teacher with several circles asks for it. On 2026-12-31 Karim approved a Home with summaries across a teacher's circles ([F-024](#f-024-home-dashboard)); the full list of students still waits.

---

### F-011: Reports & Statistics

**Priority:** P1 | **Status:** 🟢 Done (first part, approved by Karim, 2026-12-23) | **Phase:** 3

#### Description

Give staff a summary when a session ends, and a report about one student that they share from their own phone, for example with a parent on WhatsApp. The report is a read-only picture with sections. The application sends nothing by itself and stores no parent contact.

**Specification:** [`specs/011-follow-up-message/`](../../../specs/011-follow-up-message/spec.md), with the approved look in the [sample](../../engineering/design/follow-up-message-sample.html). The independent review is done (T028). Karim shared it to WhatsApp from an Android phone in both languages on 2027-01-01 (T027).

#### Acceptance Criteria

**First part**

- After a session, the teacher or supervisor sees who recited, who did not, and the grades given
- For each current student, the application makes a picture about that one session: attendance, what was recited of each kind with its grade, the next assignment (F-021), and the teacher's word. A section with nothing in it is not shown
- Staff see the picture before they share it, and can add only a ready phrase or their own words

**Later, pending and not in this version**

- Automatic WhatsApp sending to a parent's registered number, if the parent asks for it: a paid service with a charge for each message
- A notification to the parent in the circle's name that opens the child's evaluation page: needs the family account, which is on hold

**Later, not approved**

- PDF of a student's progress over a chosen period

**Removed:** heatmaps, completion wheels, and "top performers", which conflicts with the no-ranking rule in F-007.

#### Settled with Karim (2026-12-23 and 2026-12-26)

- One report covers one session and one student of any age, chosen by the teacher or a supervisor. A weekly report comes later, if teachers ask
- A note is optional: a ready phrase or the sender's own words. It goes into the picture only and is not kept in the student's record
- The student is told by a fixed line on the circle page that the teacher or supervisor may share a session summary with their parent. There is no notice for each report
- The closed trial does not wait for it. Ask the first teacher what they really send to parents

---

### F-012: Multi-language Support

**Priority:** P3 | **Status:** 🔵 Proposed, when asked for | **Phase:** 4

#### Description

Arabic (default) and English already work, with the language saved per account. Another language (Urdu, Malay, Turkish or French) is added only when real users ask for it.

#### Acceptance Criteria

- Texts move from the code into translation files first; today both languages are written in the screens
- The new language is reviewed by a native speaker who knows Quran terms

---

### F-013: AI Tajweed Assessment

**Status:** 🔴 Rejected (Karim, 2026-12-23)

It needs session recording, which is off for privacy, and judging recitation belongs to the teacher. The number stays reserved.

---

### F-014: AI Memorization Planner

**Priority:** P2 | **Status:** 🔵 Proposed, after the trial | **Phase:** 4

#### Description

A simple memorisation plan with no AI: the teacher sets a goal and a pace for a student, and the application suggests each next assignment (F-021) from it. The teacher can always change it.

#### Acceptance Criteria

- The teacher sets the goal, the amount per session, and the revision amount
- The next assignment is filled in from the plan and stays editable
- A missed session moves the plan without blame

---

### F-015: Certificate System

**Priority:** P3 | **Status:** 🔵 Proposed, after the trial | **Phase:** 4

#### Description

A simple certificate picture the teacher shares when a student completes a Juz, the whole Quran, or another milestone. The research found no store reviews asking for certificates, so it waits for a teacher to ask.

#### Acceptance Criteria

- The teacher awards it; the application never awards it by itself
- Shareable as an image

**Removed:** digital signature and public QR verification, which would publish a student's name on a web page.

---

### F-016: Desktop App

**Status:** 🔴 Rejected (Karim, 2026-12-23)

No evidence was found that teachers need it, and it would add three platforms to test. The number stays reserved.

---

### F-017: Institutional Platform

**Priority:** P3 | **Status:** 🔵 Proposed, after the trial | **Phase:** 5

**Waits (Karim, 2026-12-23):** prove the application with individual teachers first. The scope below is the original proposal and is reviewed again before approval.

#### Description

Enables Quran memorization institutions to manage all their circles and teachers centrally.

#### Target Institutions

- Quran memorization schools (مدارس تحفيظ القرآن)
- Mosque-affiliated circles
- Islamic universities and colleges
- National Quran competition bodies
- Online Quran academies

#### Features

- Institution registration with approval process
- Centralized teacher onboarding (invite teachers, assign them circles)
- Centralized student enrollment (bulk import via CSV)
- Institution-wide analytics dashboard
- Custom branding (logo, color scheme, custom subdomain: `al-noor.halaqaty.app`)
- Academic year management (terms, exams, final assessments)
- Institution-level certificate templates

#### Business Impact

Serves the organizations that most need a solution. It is not for profit (see [PRD section 9](PRD.md#9-funding-model)).

---

### F-018: Provider Adapter Boundaries

**Priority:** P1 | **Status:** 🟢 Done | **Phase:** Platform

#### Description

Keep secure file attachments and live audio independent of the currently selected infrastructure. RustFS currently stores chat attachments (ADR-047) and LiveKit currently powers live audio. A development-time replacement should be confined to the provider integration and its configuration while preserving the user experience and security rules.

#### Acceptance Criteria

- Chat attachments preserve upload, renewable access, deletion, and recovery behavior through a replaceable storage integration.
- Live audio preserves connection, microphone, moderation, and recovery behavior through the existing replaceable media integration.
- Provider-specific dependencies remain confined to their integrations; application contracts and mobile screens remain provider-neutral.
- Deployment configuration retains the current enable/disable behavior and fails safely when incomplete.
- F-018 itself keeps the providers of its time, MinIO and LiveKit; replacement vendors and live switching require a separately approved feature.

**Approval:** Karim approved the reviewed scope and requested recording and execution on 2026-09-16 after F-004 completion. Follow Spec-Kit for specification, planning, tasks, and analysis; use Superpowers for test-first implementation, review, and current verification evidence.

**Completion:** All implementation and verification tasks passed, and Karim approved the mandatory storage/upload/deletion security review on 2026-09-16.

---

### F-019: Mobile App Shell and UI/UX Modernization

**Priority:** P0 | **Status:** 🟢 Done (implementation complete; production release tracked separately) | **Phase:** Mobile UX | **Completed:** 2026-09-24

#### Description

Define the production Flutter implementation of Halaqaty's approved Calm Contemporary visual direction. The work is governed by [UI_UX_GOVERNANCE.md](../../engineering/design/UI_UX_GOVERNANCE.md), [DESIGN.md](../../engineering/design/DESIGN.md), and, for Waves 0–5 only, [screen-samples-a-v2.html](../../engineering/design/screen-samples-a-v2.html). Karim retired that sample on 2026-12-19 as an old design; new work follows the references in UI_UX_GOVERNANCE.md. It is not executable product code and does not create or change backend behavior.

F-019 is the approved umbrella feature for Waves 0–5, preserving each wave as a coherent implementation and review batch within one Spec-Kit lifecycle.

**Amended by [F-020](#f-020-live-circle-room) (2026-12-21):** the main bar no longer shows inside a live session; the room covers the whole phone.

**Logo motion amendment (2026-12-24):** 🟢 Done ([evidence](../../../specs/019-mobile-app-shell-brand/evidence/logo-motion.md)). The logo is drawn by a pen when the app opens and while pages load ([specification](../../../specs/019-mobile-app-shell-brand/spec.md), FR-034 to FR-042).

#### Implemented Screens

The approved Waves 0–5 scope is implemented across these screen groups:

- App launch and shell: branded splash, welcome, home, bottom navigation, and chats list.
- Authentication and profile: login, registration and validation, profile view/edit, and account actions.
- Circles: discovery, circle detail, member and session sections, empty/loading/error/offline states, and join flows.
- Live sessions and recitation queue: upcoming session, session room, student turn, manager controls/grading, and reconnect states.
- Chat: group and direct conversations, composer and media affordances, moderation, and offline/access recovery states.
- Cross-app accessibility and responsive behavior: Arabic RTL and English LTR, light and dark themes, compact and tablet widths, 200% text scaling, keyboard focus, and screen-reader semantics.

This records completed implementation and acceptance work; it does not claim a production release or completion of the separately unverified real-account journeys. See the [F-019 final report](../../../specs/019-mobile-app-shell-brand/evidence/final-report.md), [wave evidence](../../../specs/019-mobile-app-shell-brand/evidence/), and [UI/UX governance](../../engineering/design/UI_UX_GOVERNANCE.md).

#### Delivered Scope

**Implemented within the approved boundary:**

- Production Flutter shell, brand, theme, navigation, and affected feature-screen modernization assigned to the selected wave boundary.
- Reuse of existing Material 3 theme tokens, shared components, routes, Riverpod controllers, API clients, widget keys, and localization patterns.
- Loading, empty, success, error, and offline/degraded states for affected screens.
- Arabic RTL and English LTR, light and dark themes, text scaling, screen-reader semantics, 48dp touch targets, and WCAG AA contrast.
- Preservation and audit of completed Wave 0 and Wave 1 work that already meets the approved design.
- A shared localized under-implementation notice for approved design actions that have no implemented behavior, with no API call, navigation, or state mutation.

**Out of scope:**

- New backend endpoints, database fields or tables, WebSocket events, roles, permissions, or provider capabilities.
- A unified direct-message inbox, provider controls, new UI frameworks, runtime theme/plugin systems, or speculative abstractions.
- Treating the HTML sample as executable code or as authority for product data, permissions, authentication, chat/media behavior, session state, or account actions.

#### Dependencies

- Approved F-001–F-005 behavior, specifications, and contracts remain unchanged.
- Existing Flutter theme, shared components, routes, Riverpod controllers, API clients, widget keys, and localization patterns.
- The approved design governance, token catalogue, and screen-sample visual reference linked above.
- The frozen decision that F-019 is the sole feature boundary for the complete Waves 0–5 modernization.

#### Frozen Numbering Decision

- **Selected — umbrella feature:** F-019 contains Waves 0–5. Each wave remains a coherent implementation and review batch inside F-019.
- **Not selected — separate features:** Waves 1–5 will not receive separate Spec-Kit feature lifecycles.

**Approval:** Karim approved the P0 registration and explicitly selected the Waves 0–5 umbrella boundary on 2026-09-22. The generated specification, plan, tasks, and consistency analysis were approved before implementation. All F-019 tasks were closed against the recorded evidence; T049's full integration run had an owner-approved closure while the `T052_*` and `T064_*` credential-dependent journeys remain explicitly unverified. Final implementation, review, and screen evidence are recorded in the linked report.

---

### F-020: Live Circle Room

**Priority:** P1 | **Status:** 🟠 In Progress | **Phase:** 3

The live session becomes a full-screen room without the main bar, with one next step for the teacher. Karim chose this direction on 2026-12-21 and approved its behaviour changes the same day, in the [specification](../../../specs/020-live-circle-room/spec.md). It amends the screens of F-003 and F-005 and the main-bar rule of F-019.

**Status — 🟠 In Progress:** Built and merged in PR 45, and used by a teacher and a student on two
Android phones on 2026-12-23. Karim accepted the pictures on 2027-01-02
(T045). It is not Done until the lock-screen steps are finished (T067).
Since 2026-12-23 locking an Android phone does not close the microphone (Karim's decision, FR-017a).
On 2026-12-24 a voice was heard from a locked Galaxy J7. The same day Karim approved a lock-screen notification that
shows the person's turn and opens or closes the microphone after the unlock. On 2027-01-01 opening from it passed on both phones; closing from it and the smaller
steps are open (T067).

---

### F-021: Next Assignment

**Priority:** P1 | **Status:** 🟢 Done† (closed by Karim, 2027-01-02) | **Phase:** 3

**Status — 🟢 Done:** No open tasks. The main path passed on two phones in Arabic. Not run, and kept in
[Real tests left](TASK_TRACKER.md#real-tests-left): the smaller paths, English and large text on a phone.

#### Description

After a student recites, the teacher sets what that student prepares for next time: new memorisation and revision (واجب المرة الجاية). The student sees it in the application, and at the next session it is already filled in on the student's turn. Before this feature a round had one range for everyone, the teacher changed it for each student, and nothing recorded what comes next.

#### Acceptance Criteria

- While finishing a turn, or later, the teacher or supervisor sets the student's next assignment: new memorisation, revision, or both. It is optional and never blocks finishing the turn
- The student sees the current assignment for each circle
- From the next session, the matching part of the assignment is the suggested range on the student's turn; the teacher can change it
- An assignment is not a recitation: it never counts in progress, coverage, or grades

#### Settled with Karim (2026-12-23)

- Three optional parts: new memorisation, near revision, and far revision, matching the round types. Empty parts are not shown to the student
- Rounds stay as they are, one type each. In a round, each student's turn shows the matching part, ready and editable. Reciting several kinds in one turn is a question for the trial
- An assignment stays open until it is recited or changed, also when the student is absent. When only part was recited, the application suggests the rest and the teacher or supervisor accepts or changes it
- The teacher or a supervisor sets it. Approving a Surah as memorised stays with the teacher
- It reaches the student with the existing grade notification. Without a grade, or when it is set later, the student sees it in My progress
- Agreed on 2026-12-24: no date; it applies from the next session; the teacher sets it right after the grade; "Repeat" leaves it open; the rounds use the same names; a round without grades asks for a short confirmation when the student has a matching part; after "Not now" the rest is ready

**Specification:** [approved 2026-12-24](../../../specs/021-next-assignment/spec.md), with a [plan](../../../specs/021-next-assignment/plan.md) and [tasks](../../../specs/021-next-assignment/tasks.md). Storage: [ADR-044](../../engineering/architecture/adr/ADR-044-next-assignment-storage.md).

**Built in the first part:** staff set, change, and clear the assignment on the student's progress page and are offered what is left of a part; the student sees it in My progress and under the grade. It was tried on the emulator on 2026-12-24.

**Built in the second part, the live room:** the student's turn starts from the matching part, or from what is left of it; the student sees their own; a round without grades asks to confirm the range when there is a matching part; the step that sets the next assignment opens right after the turn; and revision rounds are named near and far revision. It was tried on the emulator on 2026-12-24, and its main path on two phones on 2027-01-01 ([results](../../engineering/development/phone-tests-2027-01-01/README.md)).

**Added on 2027-01-01, in the app and on the web:** the range pickers open where the student stopped, and a new round after the circle's last round of its kind, instead of at Al-Fatihah every time. The rule is in [JOURNEY.md](JOURNEY.md), T-13 step 4. Tests only; not tried on a phone.

---

### F-022: Report Review and Account Moderation

**Priority:** P0 | **Status:** 🟢 Done (closed by Karim, 2027-01-02) | **Phase:** 3

App staff review reports inside the application and decide: dismiss, warn the person, or close the account. Every decision is stored with its reason and can be reversed. A closed account stays closed. The rules are in OQ-080 of the [decision register](MVP_DECISION_REGISTER.md); the behaviour is in the [specification](../../../specs/022-account-moderation/spec.md).

**Status — 🟢 Done:** No open tasks. Built on 2026-12-24; Karim approved the merge the same day. Tried on two phones in Arabic on 2027-01-01 ([results](../../engineering/development/phone-tests-2027-01-01/README.md)). Not tried in English on a phone. Before release it still needs its server key, the first app staff account and a support email address.

---

### F-023: Web App

**Priority:** P1 | **Status:** 🟠 In Progress (asked for by Karim, 2026-12-30) | **Phase:** 3

A website with what the mobile app does, on the same backend and accounts: sign-in, circles, live sessions with the recitation queue, chat, schedule, attendance, progress, notifications and report review. The mobile app decides behaviour and wording. Karim chose the technology and asked for it without the Spec-Kit pipeline; the decision is in [ADR-046](../../engineering/architecture/adr/ADR-046-web-app-stack.md) and the code in [`frontend/`](../../../frontend/README.md).

**Status — 🟠 In Progress:** Built on 2026-12-30 and tried in desktop Chrome on a local backend with a simulated microphone. Not tried in Safari, Firefox or on a real phone, and not published. Before publishing it needs a web app in the Firebase project, the site's address with HTTPS, and the server settings in the README. It sends no push notifications.

---

### F-024: Home Dashboard

**Priority:** P1 | **Status:** 🟠 In Progress (look, specification and plan approved by Karim, 2026-12-31) | **Phase:** 3

Home on the phone and on the web says what is next, what waits for the person, how they are doing, and what is new, and opens the existing page for each. A student sees the next session with its assignment, the nearest milestone, how a grade changed, and the memorised Surahs to revise. A teacher or supervisor sees which students have no assignment, what needs an answer in all circles, and who has not recited for long. It has no ranking, points or streaks. The closed trial does not wait for it.

**Built on 2027-01-01:** the server part is merged, and both apps show the new Home. Not tried yet on a real phone or a real server.

[Sample](../../engineering/design/home-dashboard-sample.html), [specification](../../../specs/024-home-dashboard/spec.md), [plan](../../../specs/024-home-dashboard/plan.md), [tasks](../../../specs/024-home-dashboard/tasks.md).

---

### F-025: Google Sign-In and Confirmed Email

**Priority:** P1 | **Status:** 🟡 Approved (specification and plan approved by Karim, 2027-01-02) | **Phase:** 3

"Continue with Google" becomes the first way in, on the Android app and the web. Email and password stay, and a person who uses them confirms the email once. One confirmed email is one account by either way. An account can be closed without a password, and a person can sign out of every device. Firebase stays, behind one boundary in each app. Google on iPhone comes with the iPhone release. The closed trial waits for it.

**Status — 🟡 Approved:** not built.

[Specification](../../../specs/025-google-sign-in/spec.md), [plan](../../../specs/025-google-sign-in/plan.md), [tasks](../../../specs/025-google-sign-in/tasks.md), [ADR-049](../../engineering/architecture/adr/ADR-049-google-sign-in-and-identity-boundary.md).

---

## Open Questions Log

Every answer is in the [MVP Decision Register](MVP_DECISION_REGISTER.md), under its `OQ-` number. OQ-004 (co-teacher role) is recorded there as PRD-4.

---

## Community Suggestions

*This section will be populated once the platform launches and user feedback comes in.*

Ideas from the broader community will be logged here for team review:

| # | Suggestion | Source | Date | Status |
|---|-----------|--------|------|--------|
| CS-001 | *(no suggestions yet — submit via GitHub Discussions after launch)* | — | — | — |

---

## Appendix: Competitor Analysis Alignment

The [Competitor Analysis](../business/QURAN_MEMORIZATION_COMPETITOR_ANALYSIS.md) recommends several immediate actions. This table maps each recommendation to the current feature backlog:

| Competitor Rec | Status in Halaqaty |
|---------------|-------------------|
| Hifz mode UX | Addressed by F-003 (Recitation Queue System, P0) — turn-based queue replaces ad-hoc verbal ordering |
| Script profile parity (Hafs, Warsh) | Not in current backlog — add as P2 item in F-009 (Digital Mushaf) if pilot teachers request |
| Free correction quota | MVP is fully free; correction/grading is unrestricted in all tiers |
| Audio quality for recitation | Addressed by F-005 LiveKit config (noise suppression OFF, Opus 48 kbps min) |

**Note:** The competitor analysis is treated as **strategic input**, not committed scope. Items not mapped above are deferred to the post-pilot backlog.

---

*This document is maintained alongside [arabic/FEATURES_AR.md](../arabic/FEATURES_AR.md). Any business-facing changes here must be mirrored there.*

*See [SYNC_GUIDE.md](../arabic/SYNC_GUIDE.md) for the documentation sync policy.*
