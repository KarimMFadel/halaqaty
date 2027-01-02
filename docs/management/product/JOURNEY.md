# User Journey: Halaqaty

> Teacher-first, student-aware. Every screen a student sees is downstream of a teacher decision.

**Related Documents:** [PRD.md](./PRD.md) · [FEATURES.md](./FEATURES.md) · [../../../DEVELOPMENT.md](../../../DEVELOPMENT.md)

**Scope:** MVP only. Post-MVP features (recording, AI Tajweed, video) are noted but not detailed.  
**Status:** This is the approved journey, not delivery status. For status, see [FEATURES.md](./FEATURES.md) and the feature's `tasks.md`. Rules live in the [decision register](./MVP_DECISION_REGISTER.md); if a step here disagrees with it, the register wins.  
**Format:** `[Screen / Event] → Actor: action → System: response → Outcome`

---

## Journey Map Overview

```
T-01  App Install & Onboarding
T-02  Registration
T-03  Email Verification
T-04  Teacher Profile Setup
T-05  Create a Circle
T-06  Invite Members
T-07  Student Joins Circle (Student side)
T-08  Schedule a Session
T-09  Pre-Session: Build Queue
T-10  Start a Live Session
T-11  Student Joins Live Session
T-12  Queue: Mark Student Reciting
T-13  Queue: Rate / Complete Recitation
T-14  Queue: Advance Queue
T-15  Chat During Session
T-16  Voice Note in Chat
T-17  End Session
T-18  Post-Session: Progress Review
T-19  Circle Management (ongoing)
T-20  Assess Memorization
T-21  Review Excuses & Correct Attendance
T-22  Settle Circles & Take Over a Circle

Student Journey (abbreviated)
S-01  App Install & Join Circle
S-02  View My Progress
S-03  Join a Live Session (Student)
S-04  Request an Excuse
S-05  Leave a Circle
S-06  Deactivate or Delete My Account

Cross-Cutting: Error States
Cross-Cutting: Offline Behavior
```

---

## T-01 — App Install & Onboarding

**Actor:** New user (teacher or student)  
**Entry:** App opens for the first time

1. **Splash screen** — Halaqaty logo, 2s, then navigate to Onboarding.
2. **Onboarding carousel** — 3 screens (circles, queue, progress). Skip button visible on all.
3. **"Get Started"** button → navigate to T-02 (Register) or login screen.
4. **Forgot password** on the login screen (OQ-079, built 2026-12-23): the person enters their email, already filled in if they typed it, and gets a link in the app's language. They choose the new password on the page it opens, then come back and sign in. The screen gives the same answer whether or not the email has an account. An account waiting for deletion reaches its restore screen after signing in. Signing in with the new password signs out the devices that were signed in before the reset and stops their notifications; they sign in again (decided 2026-12-24).
5. **Login screen** shows "Continue with Google" first, then email and password (OQ-081, approved 2027-01-02, not built yet: today only email and password). "Continue with Apple" and Google on iPhone come with the iPhone release.

**Decision from MVP Register:** No phone-only accounts (OQ-001). Apple Sign-In required on iOS (App Store rule).

---

## T-02 — Registration

**Actor:** New user (teacher or student)  
**Entry:** "Get Started" → "Create Account"

1. Fills: full name, email, password (8+ chars, 1 uppercase, 1 digit), and date of birth (OQ-069; approved 2026-12-22; checked to the day, only the year is kept). In the app today, registration takes the display name, email, password and language; full name, country (chosen by name from a searchable list) and date of birth (day, month and year lists) are asked right after sign-up, before anything else, on the profile completion screen, whose first save completes sign-up (F-001 T150, ADR-040). The form also shows the phone's time zone, which is saved unless the person picks another (OQ-062). Before that form the person accepts short terms of use (no abuse, no inappropriate content; Arabic and English); accounts made before the terms are asked once (OQ-078, ADR-043). Since 2026-12-24: a summary with the full terms and privacy policy, and a separate tick for personal data (F-001 T171). Until it is saved the app opens nothing else (only closing the account and signing out stay available) and the server refuses creating, joining or accepting a place in any circle.
2. Taps **"Create Account"**.
3. **System:** Creates Firebase account → calls `POST /api/v1/auth/register` with the verified Firebase token and display name → creates the user without a role.
4. Navigate to T-03 (Email Verification). In the app today, the next screen is the profile completion screen; saving it opens Home.

**From F-025 (OQ-081, approved 2027-01-02, not built yet):** the person uses Google, or an email and password that they confirm (T-03). Both reach "Create account", which shows the email, asks for the name (filled in from Google) and says that the account is for the person who will use the app. Only that button creates the account. The same confirmed email always reaches the same account.

**Decision from MVP Register:** Roles belong to a circle, not to an account (OQ-005, OQ-036). The same person may teach in one circle and study in another. Halaqaty is for 13 and over for now (OQ-069).

**Error cases:**
- Date of birth makes the person under 13 on that day (UTC) → a gentle message that Halaqaty is for 13 and over for now; nothing is saved, the person stays on the completion screen and cannot reach Home or any circle. The sign-in account itself stays until they close it.
- Email already registered → "This email is already in use. Sign in instead?" with link.
- Weak password → inline field error, not a toast.
- Network error → retry banner (not modal), state preserved.

---

## T-03 — Email Verification

**Actor:** New user (teacher or student) who chose email and password. Google users skip it.  
**Entry:** After the email and password of T-02, before the account is created (OQ-081, approved 2027-01-02, not built yet)

1. Screen: "Confirm your email" with the email address, "I confirmed it", "Send again" and "Use another email".
2. "Send again" works once a minute.
3. **System:** Firebase sends verification email.
4. User taps link in email → Firebase marks email verified.
5. When the person returns, the app goes on by itself to "Create account" (T-02).
6. If the app is closed before confirming, it opens on the same screen on that device; on another device the person signs in and reaches it. The server refuses an account or a session until the email is confirmed.

---

## T-04 — Teacher Profile Setup

**Actor:** Teacher  
**Entry:** First-time after email verification

1. **Optional fields:** Display name (pre-filled from registration), profile photo, city, teaching style (dropdown: Traditional / Modern / Mixed).
2. "Continue" button → navigate to Dashboard (empty state).
3. Profile setup is skippable — user lands on Dashboard with a banner "Complete your profile".

---

## T-05 — Create a Circle

**Actor:** Teacher  
**Entry:** Dashboard → "Create Circle" button (or empty state CTA)

1. **Circle creation form:**
   - Circle name (required, 2–100 chars)
   - Description (optional, max 500 chars)
   - Curriculum (dropdown: Quran memorization / Revision / Tajweed rules / Custom)
   - Max students (up to 30)
   - Discovery: Public (listed in discovery) / Private (link or named invitation only); both keep the circle link
   - Joining: Open (join at once) / Approval (a teacher or supervisor accepts each request), separate from discovery (OQ-070)
   - Backup supervisor (optional, an existing registered user)
2. Tap **"Create Circle"**.
3. **System:** `POST /api/v1/circles` → creates `circles` row + `circle_members` row (teacher role) → returns circle with invite code.
4. Navigate to Circle Dashboard (empty member list, invite code displayed prominently).

**Error cases:**
- Name already used by this teacher → inline error.
- Circle limit (10) reached → message that the limit is reached. No upgrade is sold.

---

## T-06 — Invite Members

**Actor:** Any member may share the circle link (OQ-070). Named invitations follow step 5  
**Entry:** Circle Dashboard → "Invite" button

1. The member sees the **circle link** (halaqaty.app/join/[code]) and **QR code**, and may share it anywhere. Public circles are also discoverable and joinable without an invite.
   - Teachers and supervisors set how the link works: **open** (anyone with it joins at once) or **approval** (they accept or decline each request). A new circle is open unless the teacher turns approval on (OQ-070).
2. "Copy link" and "Share" (native share sheet) buttons.
3. Optionally: "Send invite by email" (enters email → system sends invite email).
4. Teacher can revoke and regenerate the invite code at any time.
5. **Named invitation:** the inviter picks a registered person and a role. Teachers and supervisors may invite a teacher or a student; students may invite a student only.
6. The recipient is notified, opens **My Invitations**, and accepts. The role cannot change on acceptance, and nobody becomes a teacher without accepting.

**Decision from MVP Register:** Named invitations do not expire; a current teacher or supervisor may revoke a pending one (OQ-036).

---

## T-07 — Student Joins Circle (Student side)

**Actor:** Student  
**Entry:** Taps invite link or scans QR code

1. If not logged in: App opens → "Join [Circle Name]" screen → Login/Register.
2. If logged in: "Join [Circle Name]?" confirmation screen with circle details.
3. Tap **"Join"**.
4. **System:** `POST /api/v1/circles/:id/join` → creates `circle_members` row (student role) → sends notification to teacher.
   - If the circle needs approval, the button says **"Ask to join"**. The request waits under My circles, where the student may withdraw it, until a current teacher or supervisor accepts or declines it from the circle's **Join requests** list. Staff get a push for each request and the student is told the result. After a decline the student may ask again 24 hours later (OQ-070). Withdrawing and asking again has no limit (OQ-076).
5. Student lands on Circle view (member list, upcoming sessions). A fixed line there says that the teacher or supervisor may share a summary of the student's sessions with their parent (F-011).
6. Teacher receives a push notification that a new member joined. It names neither the student nor the circle.

**Error cases:**
- Invalid or expired invite code → "This invite link is not valid or has expired."
- Circle is full → "This circle has reached its maximum capacity. Please contact your teacher."

---

## T-08 — Schedule a Session

**Actor:** Teacher or supervisor
**Entry:** Circle Dashboard → "Schedule Session"

1. **Session type:** One-off / Recurring (selected weekdays on weekly or biweekly patterns; a positive whole-number interval of days or weeks; or explicitly selected dates)
2. **Fields:**
   - Session title (optional, defaults to "Circle Session")
   - Date and start time
   - Timezone (pre-filled from the scheduling manager's profile, editable)
   - Duration beside the start time (30 min / 45 min / 1h / 1.5h / 2h / 3h / another number of minutes — informational only, no auto-end). The form shows the end time; nobody enters it (Karim, 2027-01-01)
   - Recurring: pattern or selected dates + optional inclusive local end date or "no end date"
3. Tap **"Schedule"**.
4. **System:** Warns about detected same- or cross-circle overlaps using only details the manager may view; the manager may still choose to save. F-006 creates the planned occurrence. F-005 ad-hoc creation remains separate; F-008 owns push reminder delivery.
5. The occurrence appears on the circle calendar and in each eligible member's unified calendar. The calendar initially shows the current month and allows navigation to earlier and later months; completed and cancelled occurrences remain visible to authorized members.

**Decision from MVP Register:** UTC stored in DB, IANA timezone per user for display (OQ-019). One-off sessions supported (OQ-018); teacher/supervisor planning, advisory overlaps, and separate cancellation recorded in OQ-060 and ADR-025.

---

## T-09 — Pre-Session: Build Queue

**Actor:** Teacher or Supervisor  
**Entry:** Upcoming session card → "Prepare Queue" (available up to 30 min before session start)

1. The teacher or supervisor sees the student list with drag handles.
2. Drag to reorder → saves the pre-set relative order automatically.
3. Long-press a student → options: "Remove from queue", "Move to top".
4. Tap **"Save Queue"**.
5. **System:** Saves the ordered list and the session's queue-policy defaults. Canonical F-003 REST operations are finalized during contract planning.

**Decision from MVP Register:** Pre-set queue allowed before session starts (OQ-009). One position per student per round (OQ-011).

---

## T-10 — Start a Live Session

**Actor:** Teacher or Supervisor
**Entry:** Ad-hoc session card → "Start Session", or a planned session's calendar card → "Start session". A planned session's Start shows from its start minute until its end, and the server refuses an earlier start (Karim, 2026-12-23).

1. Tap **"Start Session"**.
2. **System:**
   - Creates the session media room through `SessionMediaGateway` via `POST /api/v1/sessions/:id/start` (LiveKit-backed in MVP)
   - Backend returns the teacher's required participant-specific `MediaConnection`; the LiveKit MVP adapter maps it to `CanPublishAudio: true`, `CanPublishVideo: false`, `RoomAdmin: true`
   - Session status → `active`
   - Broadcasts metadata-only `session.started { session_id, circle_id }`; it never contains endpoint, credential, or room reference
3. Teacher or supervisor enters the **circle room**, which covers the whole phone with no main bar and no minimising (F-020). The top always shows the circle name, that it is live, how many are present, and the lock. The bottom bar holds the microphone, chat, people, and **More** (raise hand, mute everyone, lock).
4. The starting manager's microphone is **off** on entry; they turn it on themselves.

**Decision from MVP Register:** Audio-only, video disabled (OQ-015). Max session 4 hours (OQ-016). Participant media credentials come from the backend only; LiveKit is the MVP adapter (constitution security invariant).

---

## T-11 — Student Joins Live Session

**Actor:** Student or other active circle member
**Entry:** Session card → "Join"

1. Tap **"Join Session"**.
2. **System:**
   - `POST /api/v1/sessions/:id/join` → returns the student's required `MediaConnection`; the LiveKit MVP adapter maps it to `CanPublishAudio: true` and `CanSubscribe: true`
   - Student added to participant list
3. Participant enters the same full-screen circle room (F-020). The bottom bar holds the microphone, raise hand, chat, and people.
4. The student's microphone is **off** on entry. They can turn it on or off at any time; the queue does not control audio (ADR-020). A teacher or supervisor can mute any participant or everyone, but can never open someone else's microphone.

**Request to speak:** A teacher or supervisor can ask a participant to speak. Only that person sees the prompt, and only they can open their microphone. The queue does not change. On a locked Android phone the notification says it too, naming only the role.

**Leaving:** Leave and Back ask everyone once. Back first closes an open menu, then chat or people. The last teacher or supervisor present gets the end-or-leave question of T-17 instead (F-020).

**Phone locked or another app open:** The microphone stays as it was and listening goes on. On Android a silent notification says whether the microphone is open and, for a student, when they are next, chosen or reciting. Touching it opens the session page after the phone's unlock; its button also opens or closes the microphone there. A phone call closes the microphone (F-020 FR-017a).

**Connection:** A dropped connection reconnects by itself for as long as the person stays in the room. After three quick attempts Try again also shows, to try at once (OQ-052). Meanwhile the microphone stays as it was and can be closed, but cannot be opened, and queue actions are unavailable. If the audio was lost too, the person returns with the microphone off, once the app is on screen.

---

## T-12 — Queue: Mark Student Reciting

**Actor:** Teacher or Supervisor
**Entry:** Circle room → the one main button: **Next: *name*** chooses the student, then **Start recitation** (F-020)

1. The teacher sees one main button for the moment, and at most one beside it (Skip). Changing the order, choosing the next student without skipping the current one, preparing a round, finishing a round, and the queue policy are under one **Manage round** menu, open only to teachers.
2. **System:**
   - Executes the canonical F-003 start-turn operation defined during contract planning
   - Broadcasts queue state update to all session participants
   - Persists the queue entry's recitation start
3. No microphone changes: marking a student `reciting` only updates the displayed queue state (ADR-020).
4. No per-student timer is shown or enforced; the teacher manages timing verbally.
5. The student sees their own state and how many are before them.
6. If the student has an assignment for this kind of round, set before the session started, the teacher sees what is left of it by the student's name, and the student sees their own (F-021). Everyone still sees the round's range.

---

## T-13 — Queue: Rate / Complete Recitation

**Actor:** Teacher or Supervisor  
**Entry:** Circle room → main button **Finish recitation**

1. If the round needs a grade, grading opens in the same place; **Back** returns without finishing the turn. A round without grades completes the turn with no grading step (F-020), except that a student with a matching assignment gets a short confirmation of the range recited, with no grade (F-021). The grading panel has:
   - **Grade:** Excellent / Good / Acceptable / Needs Review / Repeat (optional unless the round requires it). When the range covers several Surahs: the grader chooses one grade for everything recited, or grades by Juz, Hizb, or selected Surahs; the application works out each Surah's result (approved 2026-12-20, not built yet)
   - **Surah + Ayah range** (from Mushaf picker or manual entry), filled in from the student's assignment (T-12), otherwise from the round
   - **Notes** (optional, free text, max 500 chars)
2. Tap **"Save grade"**.
3. **System:**
   - Executes the canonical F-003 grade-and-complete operation defined during contract planning
   - Creates or idempotently updates the completed turn's progress/practice record
   - Clears the current turn; nobody is called by itself. The teacher's main button becomes **Next: *name*** (T-12), and pressing it calls that student (F-020)
   - The student coming up soon gets "You're next" (`queue.next_soon`)
4. **Next assignment** (F-021): once the turn is saved, a step in the same place offers new memorisation, near revision and far revision for this student, each optional. After a partial recitation, the rest is filled in. **Save assignment** sets it from the next session; **Not now** changes nothing. It can also be set on the student's progress page. The range picker of a part opens at what is set, or at what is left of it; with nothing set, it goes on after what the student last recited of that kind in this circle.
   - **After a range:** the rest of the Surah, then the next Surah. A range that was exactly a Juz, Hizb or Rub' leads to the next one. In new memorisation, a student who goes from An-Nas upward (the Surah before this one was the one that follows it in the Mushaf) gets the previous Surah instead; revision stays in Mushaf order (Karim, 2027-01-01). After "Repeat" the picker opens at the same range. After An-Nas, or with nothing known, it opens at Al-Fatihah.
   - **A new round** has no single student, so its picker goes on after the circle's last round of the same kind: the one in this room, otherwise the range most students recited in the latest of the last five sessions that had that kind.
   - It is only where the picker starts. Nothing is set until the teacher confirms a range, and recording what was recited still starts from the assignment or the round.

**Decision from MVP Register:** Multiple passes allowed, full history retained (OQ-021). No self-logging (OQ-020). Five-grade scale (GRADE-ENUM, ADR-013).

---

## T-14 — Queue: Advance Queue (Skip / Opt-Out)

**Actor:** Teacher or Supervisor  
**Entry:** Circle room → **Skip** beside the main button, or a student's request to skip

1. Tap **"Skip"** (manager decision; skipping someone already reciting asks once, by name) or receive a durable student opt-out request. A student can ask only while waiting or chosen; starting the recitation closes a waiting request and keeps the turn (F-020).
2. If the session uses `approval_required`, a teacher or supervisor approves or declines beside the student's name, also when they join after the request; the student sees the answer. Under `auto_approve`, the request is accepted immediately.
3. **System:**
   - Executes the canonical F-003 skip or opt-out operation defined during contract planning
   - Logs the action and actor without creating a practice record
   - Advances queue to next student
4. `skipped` and `opted_out` are terminal for that round; neither student is moved back into its active order.

**Finishing a round early:** Under Manage round, the teacher finishes the running round without creating another. The question names the round and anyone reciting or being graded, gives how many are still waiting and what happens to them under the session's policy, and says grades are kept. With a round prepared, one button finishes this round and starts that one (F-020).

**Decision from MVP Register:** Opt-out approval is session-configurable with approval required by default, and every outcome is logged without penalty (OQ-007/OQ-053). No per-student timer (OQ-008).

---

## T-15 — Chat During Session

**Actor:** Any participant  
**Entry:** Circle room → **Chat** in the bottom bar

1. The chat opens in place of the turn, inside the room; the bottom bar stays, and a dot on Chat marks new messages. Messages are read only while the chat is visible. The microphone may stay open while reading or writing (F-020).
2. Text messages visible to all circle members (teacher, supervisor, students).
3. Compose area: text input + voice note button + send.
4. Messages sent via `POST /api/v1/circles/:id/messages`.
5. Real-time delivery via WebSocket subscription on the circle channel.
6. Sender taps their own message → sees who read it and when (OQ-068).
7. Long press on someone else's message, in group or direct chat → reply, report the message, report the person, or block the person (OQ-072). A report takes a reason from a short list and an optional note, and is stored for staff review inside the application (OQ-080). After a block the blocker no longer sees that person's group messages, and direct messages between them stop both ways; the blocked person is not told. Unblock from the same menu or the blocked list. The same report and block are in the menu beside each person in the circle member list and in the live room's people list (OQ-075). Staff handle every report within 48 hours (OQ-073). Teachers and supervisors keep removing members.

---

## T-16 — Voice Note in Chat

**Actor:** Any participant  
**Entry:** Chat panel → hold microphone icon

1. Hold: recording starts (system mic permission requested if not yet granted). In a live session, the room's microphone closes first, with the reason shown, and cannot open until the voice message ends; the same holds for playing one (F-020).
2. Release: recording stops.
3. Duration indicator visible during recording. Max 5 minutes (300s).
4. Preview playback before sending (user can discard or send).
5. Tap **"Send"** → `POST /api/v1/circles/:id/messages` with audio file upload.
6. **System:** Stores in RustFS, returns playback URL. Message appears in chat with play button.

**Decision from MVP Register:** Max 5 min / 20 MB per voice note (OQ-013).

---

## T-17 — End Session

**Actor:** Teacher or Supervisor  
**Entry:** Circle room → **Leave** → **End for everyone**

1. Confirmation dialog: "End the session for everyone?", with how many students are still present.
2. Tap **"End for everyone"**. (The last manager who chooses to leave is asked once, in the leave dialog.)
3. **System:**
   - `POST /api/v1/sessions/:id/end`
   - Persists session status → `ended` first, then closes the session media room through the configured adapter (LiveKit in MVP; all participants disconnected)
   - A provider-close failure does not undo the committed end; background reconciliation retries it
   - All joined participants receive the metadata-only `session.ended` event with `end_reason`; general push delivery belongs to F-008.
4. Everyone stays in the room, which shows that the session ended and why; **Leave** or Back returns to the page they came from. Teachers and supervisors also get **Session summary** (F-011), and students get **Review attendance** with their own record.
5. **Session summary** opens T-18.

**Leaving without ending:** The last present teacher or supervisor who leaves chooses "End for everyone" or "Leave only" and sees how many students are present. If they only leave, or lose connection, students continue.

**Automatic ending:** A session empty for 5 minutes, or that reaches 4 hours, ends by itself.

---

## T-18 — Post-Session: Progress Review

**Actor:** Teacher or Supervisor  
**Entry:** An ended session, in its room or in the circle's list → **Session summary** (F-011)

1. Screen shows, with no ranking and no order by grade:
   - How many recited, of how many students
   - Each student who recited: attendance, every range with its kind, and the grade when one was given
   - Each student who did not recite, with attendance only. No reason is shown
   - Attendance can be corrected here, with a reason
2. **Report** next to a current student → a picture about this session for that student: attendance, recitation with grades, next assignment, and the teacher's word. Empty sections are left out.
   - Staff see the picture first. They can add a ready phrase or their own words, and choose Arabic or English for this report
   - **Share** opens the phone's share list. The application sends nothing by itself, keeps no copy on the server, and deletes its temporary file
   - A mark shows that sharing was opened, until the summary is closed
3. Attendance and practice rates per student are in the circle's progress page, not here.

An archived circle, and a person who is no longer staff, get the attendance only.

**Decision from MVP Register:** Attendance and recitation are separate facts. A completed recitation is always kept, whatever the attendance status; §7 of the register holds the counting rules.

---

## T-19 — Circle Management (Ongoing)

**Actor:** Teacher  
**Entry:** Circle Dashboard → Settings gear. Home shows staff what waits for them in all their circles, which students have no assignment for the next session, and who has not recited for long (F-024); each opens its own page.

1. **Member management:**
   - Change another member's role to supervisor or student (teacher or supervisor). Making someone a teacher needs an accepted named invitation (T-06)
   - Remove member (confirmation + reason optional)
   - View join history
2. **Circle settings:**
   - Edit name, description, curriculum
   - Regenerate invite code
   - Archive circle (all sessions preserved as read-only); not possible while a session is active
3. **Notifications:**
   - Toggle: "Notify me when a student joins"
   - Toggle: "Notify students 15 min before session"

---

## T-20 — Assess Memorization

**Actor:** Current teacher of the student  
**Entry:** Circle Progress → student → Surah

1. Teacher sees recorded coverage, past recitations, and earlier assessments.
2. Teacher approves the Surah as memorized, marks it as needing revision, or defers.
3. **System:** Saves the assessment with the teacher and date. Recorded coverage does not change.

**Decision from MVP Register:** The teacher decides mastery, at any coverage; the application only suggests an assessment. Supervisors can see assessments but cannot make them (§7).

---

## T-21 — Review Excuses & Correct Attendance

**Actor:** Current teacher or supervisor  
**Entry:** Excuse notification, Circle Dashboard, or the session's attendance list

1. Reviewer opens a request and sees the private reason and when it was sent.
2. Reviewer approves or rejects. One decision is enough, and it can be changed later.
3. **System:** An approved absence becomes Excused. Present or Late never changes because of an approval. The student is notified.
4. Attendance can also be corrected directly, with a recorded reason.

**Decision from MVP Register:** The latest human decision applies, except that approving an excuse never replaces Present or Late. Nobody decides their own excuse, corrects their own attendance, or grades their own recitation (§7).

---

## T-22 — Settle Circles & Take Over a Circle

**Actor:** Circle owner, then the teacher or supervisor they ask
**Entry:** Profile → "Deactivate or delete account" (S-06)
**Status:** Approved 2026-12-20, not built yet

1. The owner sees each active circle they own and chooses for each: transfer it, or archive it when the account closes.
2. To transfer, the owner picks a current teacher or supervisor. The request waits 7 days and the owner can cancel it.
3. The recipient is notified, sees that they will own the circle and be a teacher in it, and accepts or refuses.
4. **System:** Acceptance moves ownership at once. After a refusal, a cancellation, or 7 days, the owner chooses again.
5. When every circle is settled and none has an active session, the owner confirms (S-06). The chosen circles are archived and their members are notified.
6. **Take over a circle whose owner is gone:** once the owner's account is erased, or at once when app staff closed it (OQ-080), a current teacher or supervisor of an archived circle they owned sees "Take over and reopen" on the circle. When the owner is erased, every current member of each archived circle they owned is told: teachers and supervisors that they can take it over, everyone else that it stays archived until one of them does. After a database restore, the restore archives the circles an erased person still owned and tells their teachers and supervisors.
7. **System:** The first to accept becomes the owner and a teacher, the circle reopens, and every current member is notified. The 10-circle limit does not stop it. Anyone else who tries later is told it was already taken over.

**Decision from MVP Register:** OQ-006, OQ-071, OQ-080.

---

## Student Journey (Abbreviated)

### S-01 — App Install & Join Circle

1. Download app → register (T-02; email or Google/Apple) → accept the terms of use (OQ-078) → complete the profile with the date of birth, before anything else.
2. Tap invite link, enter circle code manually, or accept a named invitation in My Invitations.
3. Land on Circle view: upcoming sessions, member list.

### S-02 — View My Progress

1. Home shows the next session with its assignment, the nearest milestone, how a grade changed, and the memorised Surahs to revise (F-024). Each opens its place in My Progress.
2. Four views: attendance history, Quran Map, recitation log, and statistics, for all circles or one.
3. Tap a session or Surah → see its recitations with their own grades and teacher notes.
4. **Cannot** edit own progress (no self-logging — OQ-020).
   The student also sees the next assignment for each circle (F-021), here and under the grade opened from a notification.
5. After leaving a circle, keeps read-only access to their own history from it.

### S-03 — Join a Live Session (Student)

1. Push notification or session card → "Join".
2. Completes T-11: authorized `POST /sessions/:id/join` returns only their participant-specific `MediaConnection`.
3. Enters the full-screen circle room with the microphone off, subscribed to audio (F-020).
4. Sees their own state and how many are before them.
5. When called (T-12): their queue entry shows as reciting, with their own assignment if they have one for this round (F-021); the microphone does not change.
6. When done (T-13): the entry shows as completed. They stay in the room and can still speak and hear others.

### S-04 — Request an Excuse

1. Calendar session or own attendance row → "Request excuse", before or after the session.
2. Writes a short reason, visible only to the student and the circle's current teachers and supervisors. It can be edited until a decision is made.
3. Is notified of the decision (T-21). After a rejection, can send a new explanation.
4. A pending or rejected request does not change attendance.

### S-05 — Leave a Circle

1. Any member: Circle → "Leave circle" → confirmation.
2. The circle's owner cannot leave yet: they transfer the circle to a current teacher or supervisor who accepts, or archive it (T-19). Nothing is transferred automatically, and nobody can demote or remove the owner (OQ-006). The app offers the transfer in the account-closure screens (T-22).
3. Recitation and attendance history is kept; the member keeps read-only access to their own (S-02).

**Decision from MVP Register:** OQ-067, OQ-006.

---

### S-06 — Deactivate or Delete My Account

Applies to every user. Owners settle their circles first (T-22). Approved 2026-12-20; today deletion erases at once and serves students only.

1. Profile → "Deactivate or delete account" → choose one.
   - **Deactivate:** no time limit, nothing is erased.
   - **Delete:** the app shows what is erased, what is kept, and the date, 30 days later. A person who graded others is also asked whether their name may stay on their students' records.
2. Enters the password and confirms. Access ends on every device. Not possible while in a live session. From F-025 (not built yet), a person who uses Google confirms with Google instead.
3. While closed, the person is absent from member lists and search. Old history keeps their display name until erasure.
4. **Return:** signing in, by either way, restores a deactivated account. After a delete request, the app shows the date and asks: "Restore account" or "Sign out".
5. **System:** After the date, personal data and the person's messages and voice notes are erased. Recitation and attendance history stays under "deleted user", or under the teacher's name if they chose to leave it.

**Decision from MVP Register:** OQ-056.

**Sign out of all devices** (F-025, OQ-081, not built yet): Profile → "Sign out of all devices" → confirm. Every device signs out, this one included, leaves any live room, and notifications stop. The screen also says how to stop someone who still holds the lost phone's Google account or the password.

---

### S-07 — Receive a Warning, or Find the Account Closed

1. App staff decide on a report (see "App Staff: Review a Report"). For a warning, the person gets a notification that names nobody and gives no reason.
2. The application shows the warning once with its reason, the explanation, how long it counts, and what a repeat means. A circle owner is told that closure would archive their circles. The person confirms reading it.
3. If the account is closed, the person is signed out everywhere. The next sign-in, by either way, shows the reason, how to object by email within 30 days, and a way to ask for deletion. Signing in again does not open the account.

---

## App Staff: Review a Report

App staff are the people responsible for the application, not a circle's teachers (OQ-080).

1. A new report notifies every app staff member, except when it is about them.
2. Account → Reports → open reports, oldest first. A report from a teacher or supervisor is marked.
3. A report shows the message or person, the reporter, the note, and earlier decisions about the person.
4. Decide: dismiss, warn, or close the account, with a reason and an explanation the person will see. The reported message can be removed at the same time.
5. Closing asks for a second confirmation and names its effects. The person's circles are archived, their members are told, and a current teacher or supervisor may take a circle over at once (T-22).
6. If the decision was wrong, open the reviewed report and reverse it with a note. The account opens, with the circles the closure archived that the person still owns.

---

## Cross-Cutting: Error States

| Scenario | User-facing response |
|---|---|
| Firebase token expired (silent refresh fails) | Soft logout → login screen with "Your session expired, please sign in again." |
| Session media service unreachable (LiveKit in MVP) | HTTP `503 ERR_MEDIA_UNAVAILABLE`; "Could not connect to the session. Check your network." + Retry and Leave buttons. No automatic retry on a first entry; someone already inside is brought back automatically (OQ-052). |
| WebSocket disconnected mid-session | Reconnection attempts go on with growing waits of at most 30 seconds. Notice: "Reconnecting...", with Retry beside it after three failed attempts. It disappears when the room is back (OQ-052). |
| API 500 / unexpected server error | Generic error toast: "Something went wrong. Please try again." Do not expose error details. |
| API 4xx validation error | Inline field error where possible; toast for non-form contexts. |
| Invite code expired | "This invite link has expired. Ask your teacher to share a new one." |
| Circle capacity full | "This circle is full. Contact your teacher." |
| File upload fails (voice note, photo) | "Upload failed. Check your connection and try again." Discard button available. |
| Push notification permission denied | App functions fully. Gentle prompt after first session ends: "Enable notifications to know when sessions start." |

---

## Cross-Cutting: Offline Behavior

| Action | Offline behavior |
|---|---|
| View circle member list | Shown from local cache (Hive / local storage). Stale indicator visible if >24h old. |
| Send chat message | Queued locally. Sent when connection restores. Banner: "Waiting for connection…" |
| Join live session | Blocked. Error: "You need an internet connection to join a live session." |
| View progress history | Shown from local cache. Read-only. |
| Schedule a session | Blocked. Error shown inline. |
| App launch offline | Shows cached home screen with an offline banner. All read actions available; write actions blocked with inline errors. |

---

*This document describes the MVP journey. Features marked (P2) are planned but not in scope for the initial release. See [FEATURES.md](./FEATURES.md) for the full feature status board.*
