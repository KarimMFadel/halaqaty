# Feature Specification: Authentication, Roles, and User Profile

**Feature Branch**: `[001-auth-roles-profile]`  
**Created**: 2026-07-25  
**Status**: Approved  
**Account-deletion amendment (2026-09-26)**: Implemented for student accounts; erases at once
**Account-closure amendment (2026-12-20)**: Specified, not implemented. Covers deactivation, a 30-day deletion period, circle transfer, and erasure (US4–US8, FR-014–FR-053)
**Input**: User description: "Authentication, Roles, and User Profile"

## Clarifications

### Session 2026-07-25

- Q: Which fields are required for first-time profile completion? → A: full_name + country.
- Q: Which roles can be selected during self-registration? → A: None. Self-registration does not create circle roles; circle roles are assigned through circle creation, invites, and authorized circle-role management.
- Q: What is the token policy? → A: Firebase ID tokens (1-hour lifecycle with SDK auto-refresh) and backend-enforced 30-day inactivity logout.

### Session 2026-07-31

- Q: Which component owns registration and sign-in? → A: The Flutter Firebase SDK owns password validation, identity creation, sign-in, and Firebase ID-token refresh. The Go API verifies Firebase ID tokens and creates or revokes durable per-device backend sessions; it never accepts passwords or returns Firebase tokens.
- Q: How are initial circle roles assigned? → A: A creator may assign existing registered users as one or more teachers and an optional backup supervisor. Invite acceptance creates a student membership. Without a selected teacher, the creator becomes teacher; otherwise the creator becomes supervisor.
- Q: Who may later change teacher or supervisor assignments? → A: A teacher or supervisor may change another member between student, supervisor, and teacher. Managers cannot change their own role or leave the circle with no teacher; students cannot manage roles.

### Session 2026-09-26 — account deletion

- Q: Which identity remains on retained teaching, chat, and recitation history? → A: Display name only; erase full name, email, phone, avatar reference, and other non-retained profile fields.
- Q: How recent must reauthentication be? → A: The verified Firebase `auth_time`, not the ID token issue time, must be within five minutes of confirmation.
- Q: What is the deletion order? → A: Reauthenticate immediately before confirmation, close backend access and revoke all sessions, then remove the Firebase identity.
- Q: Can teacher-owned circles be archived and members notified now? → A: Wait for F-008 delivery; teacher-account deletion stays unavailable until then.
- Implementation boundary for the student-only slice: accounts with an active teacher or supervisor membership or an owned active circle are excluded until the F-008-dependent manager path is specified and delivered.
- Q: Does this batch include other unchecked F-001 account controls? → A: No; implement deletion and directly related privacy controls only.

### Session 2026-12-20 — account closure

Karim's decisions, recorded in OQ-006 and OQ-056:

- Q: Which feature owns this work? → A: F-001, as an amendment.
- Q: What can a person choose? → A: Deactivate (paused with no time limit, nothing erased) or delete (30 days to change their mind, then erasure). Uninstalling the app changes nothing.
- Q: What happens to chat messages after final deletion? → A: The person's messages and attachments, including voice notes, are erased in circles and private chats.
- Q: What identity stays on recitation, grade, and attendance history after final deletion? → A: None. The display name is erased too, and the person appears as "deleted user". This replaces the 2026-09-26 answer.
- Q: What about a teacher's name, which is part of the isnad? → A: The app asks at deletion whether the name may stay, says why, and explains it at sign-up.
- Q: What happens to notes? → A: Notes a deleted teacher wrote stay with their students. Notes staff wrote about a deleted student are erased, unless that person also taught others and left their name.
- Q: What do members see while an account is closed? → A: The person disappears from member lists and search. Older history keeps the display name. Nobody is told that the account was closed.
- Q: How long does a transfer request wait? → A: 7 days. The owner can cancel it earlier.
- Q: What does a returning owner get back? → A: Their membership as an ordinary teacher. A transferred circle stays with its new owner, and an archived circle stays archived.
- Q: What happens when someone signs in during the 30 days? → A: The app shows the erasure date and asks whether to restore the account. A deactivated account is restored by signing in.
- Q: May an owner of active circles deactivate? → A: Only after settling them, by the same rule as deletion.
- Q: Is the web page for deletion requests part of this work? → A: No. It is a release condition for Google Play.
- Q: How is the final erasure confirmed? → A: The app shows the exact date when the account is closed and again at sign-in. A confirmation email is a release condition for the App Store.

Derived from existing decisions, without a new question:

- One acceptance covers both ownership and the teacher role. A supervisor who accepts becomes a teacher, and the app says so before they accept (OQ-036).
- A teacher or supervisor who owns no active circle has nothing to settle. The circle keeps its owner, who is always a teacher.
- Circles marked for archiving are archived together with the closure, not before, so a person who changes their mind loses nothing.
- The question about the name is for anyone whose grade, note, or assessment is on another person's record, whatever their role today.
- An attendance-correction reason follows the same rule as a note.

### Session 2026-12-23 — password reset

- Q: Does the first version need password reset? → A: Yes, by email, before the closed trial (OQ-079, Karim).

Derived from OQ-079, the approved scope and Firebase's documented behaviour, without a new question:

- The app asks Firebase to send the email, and the person chooses the new password on Firebase's page. The backend takes no part, so there is no new endpoint, table or email service.
- The email uses the app's language, Arabic or English.
- An account that is deactivated or waiting for erasure resets its password like any other. Signing in then follows US5 and US6.
- Q: Must a reset sign the other devices out? → A: Yes, at the person's next sign-in with the new password; the other devices then sign in again (Karim, 2026-12-24). See FR-063 to FR-065 and "Limits" below them.
- Tried on 2026-12-24: Karim reset a password on a Galaxy J7 through a real email and signed in with the new one. With a synthetic account on the live test project, the old password was refused, and an account waiting for deletion got `403 ERR_ACCOUNT_PENDING_DELETION` after a reset and was then restored through the API. On 2027-01-01 the restore screen opened on an A52 after a reset, and the email was in Arabic but arrived in spam (T163).

### Session 2026-12-24 — full terms and privacy policy

Karim approved the sample and four rules (OQ-078, Amendment Log 2026-12-24):

- Q: How much does the agreement screen show? → A: A short summary in six points, with the full terms and the privacy policy one tap away.
- Q: Is agreeing to the terms enough for personal data? → A: No. A separate tick, never ticked in advance, is required to continue.
- Q: Does the app collect a guardian's consent? → A: Not now. The terms ask for it. The closed trial is 18 and over, and people of 13 to 17 join only after a lawyer says how consent is taken (T178).
- Q: May people record a session? → A: Only with the permission of everyone whose voice is heard. Halaqaty does not record, and does not block other apps from recording.

Journey steps affected: T-02 and the student's sign-up (agreement), the first microphone use in a live room, and the profile page.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Secure Account Access (Priority: P1)

As a new or returning user, I can register or sign in with email and password so I can securely access the platform and start a session.

**Why this priority**: Account access is the entry point to all other product value and must be reliable and secure before any downstream feature can be used.

**Independent Test**: Register a new user, sign in with valid credentials through Firebase, verify protected routes require both a Firebase ID token and the matching backend session ID, and verify logout/session-expiration behavior.

**Acceptance Scenarios**:

1. **Given** a new email, **When** the user registers with a valid password through the Flutter Firebase SDK and provisions their profile with the API, **Then** the account and local user record are created and a current-device backend session is returned.
   - **Given** a re-registration with the **same** Firebase UID, **When** the Flutter client re-sends provisioning, **Then** the API returns HTTP 409 with a valid `BackendSessionResponse` and the mobile client stores it as a fresh session.
   - **Given** a registration with a **different** Firebase UID but an email already bound to a local user, **When** the Flutter client sends provisioning, **Then** the API returns HTTP 409 with `ERR_CONFLICT` and no session body.
2. **Given** valid credentials, **When** the user signs in through the Flutter Firebase SDK and creates a backend session, **Then** the mobile session becomes active.
3. **Given** an authenticated user, **When** the user logs out from the current device/session, **Then** only that session is invalidated and protected backend access is rejected until sign-in.
4. **Given** a person who forgot the password, **When** they open "Forgot password?" from sign-in and send their email, **Then** the email they typed is already there, and the answer is the same whether or not it has an account.
5. **Given** a reset request that cannot be sent (bad email, no internet, too many requests), **When** the app shows the reason, **Then** the email stays in place for another try.
6. **Given** an account waiting for erasure whose password was reset, **When** the person signs in with the new password, **Then** the restore screen opens (US6).

---

### User Story 2 - Complete Basic Profile (Priority: P2)

As an authenticated user, I can create, view, and update my basic profile from the mobile app so my identity information is available across platform experiences.

**Why this priority**: Profile completion is required for onboarding quality and personalized user presence, but depends on core authentication being in place.

**Independent Test**: Login on mobile, open profile details, update editable fields, and verify saved profile is returned consistently.

**Acceptance Scenarios**:

1. **Given** an authenticated user, **When** the user views profile details, **Then** the latest saved profile data is returned.
2. **Given** an authenticated user, **When** the user updates allowed profile fields, **Then** the changes persist and are returned by subsequent profile reads.
3. **Given** a first-time profile completion, **When** full_name or country is missing, **Then** the update is rejected with validation errors using the standard error envelope.

---

### User Story 3 - Enforce Circle Role-Based Access (Priority: P3)

As a system owner, I need protected endpoints to enforce per-circle authorization so only authorized members can perform restricted actions.

**Why this priority**: Role enforcement protects sensitive operations and governance, but builds on authentication and token validation foundations.

**Independent Test**: Call a role-management endpoint with teacher, supervisor, student, and non-member sessions and confirm only authorized managers may update another member without self-changing or removing the final teacher.

**Acceptance Scenarios**:

1. **Given** a role-management endpoint, **When** a student or non-member uses it, **Then** the request is rejected with an authorization error.
2. **Given** a protected endpoint, **When** a request has a missing, invalid, revoked, or mismatched Firebase token or backend session ID, **Then** the request is rejected.
3. **Given** a circle-role-management endpoint, **When** a teacher or supervisor updates another member without removing the final teacher, **Then** access is granted.

---

### User Story 4 - Delete My Account (Priority: P1)

As a user, I can ask for my account to be deleted, lose access at once, and know the exact date when my personal data will be erased.

**Why this priority**: Both app stores require in-app deletion, and today's deletion cannot be undone.

**Independent Test**: A student reauthenticates, reads what will be erased and kept, and confirms. Every device loses access, the app shows the erasure date, and the stored data is unchanged.

**Acceptance Scenarios**:

1. **Given** a user who owns no active circle and reauthenticated within five minutes, **When** they confirm deletion, **Then** every session ends, the erasure date is 30 days later, and the app shows that date.
2. **Given** a missing or stale reauthentication, **When** deletion is requested, **Then** nothing changes and the user is asked to reauthenticate.
3. **Given** the user is present in an active live session, **When** deletion is requested, **Then** it is refused and nothing changes.
4. **Given** a closed account, **When** a member opens the member list or searches, **Then** the person is absent, and older recitation and chat history still shows the display name.
5. **Given** a closed account, **When** an old session, token, or media credential is used, **Then** access is refused.

---

### User Story 5 - Deactivate My Account (Priority: P2)

As a user, I can pause my account for as long as I want without losing anything, and return by signing in.

**Why this priority**: People leave for long periods and come back. Without this choice they would delete an account they want to keep.

**Independent Test**: Deactivate, move the clock forward one year, run every background job, sign in, and find the account as it was.

**Acceptance Scenarios**:

1. **Given** a user who owns no active circle, **When** they confirm deactivation, **Then** access ends on every device and no erasure date is set.
2. **Given** an account deactivated for any length of time, **When** background jobs run, **Then** no personal data and no sign-in identity is erased.
3. **Given** a deactivated account, **When** the person signs in with their credentials, **Then** the account is restored and they enter the app.
4. **Given** a device that stayed signed in to the identity provider, **When** the app opens after deactivation, **Then** the account is not restored until the person signs in again.

---

### User Story 6 - Return Within 30 Days (Priority: P1)

As a person who asked for deletion, I can restore my account before the erasure date.

**Why this priority**: This is the reason for the 30-day period.

**Independent Test**: Delete an account, sign in on day 29, confirm, and compare the profile, memberships, messages, and excuse reasons with their earlier state.

**Acceptance Scenarios**:

1. **Given** an account waiting for erasure, **When** the person signs in, **Then** the app shows the erasure date and offers "Restore account" and "Sign out". Nothing changes until they choose.
2. **Given** that screen, **When** they choose to restore, **Then** the erasure date is removed, a new session starts, and the profile, remaining memberships, messages, settings, and excuse reasons are as before.
3. **Given** circles transferred or archived at closure, **When** the former owner returns, **Then** they are an ordinary teacher in the transferred circles and the archived circles stay archived.
4. **Given** the erasure date has passed, **When** the person tries to restore, **Then** it is refused, even if erasure has not run yet.
5. **Given** restore and erasure happen at the same moment, **When** both finish, **Then** exactly one took effect and no account is partly erased and active.

---

### User Story 7 - Settle My Circles First (Priority: P1)

As the owner of active circles, I hand each one to someone who accepts, or archive it, and then close my account.

**Why this priority**: An owner cannot close their account today, and a circle must not lose its responsible person.

**Independent Test**: An owner of two circles transfers one and marks the other for archiving. Closure succeeds only after the transfer is accepted. Members of the archived circle receive one notice.

**Acceptance Scenarios**:

1. **Given** an owner of active circles, **When** they choose to deactivate or delete, **Then** the app lists every owned active circle with its state and the choices for it.
2. **Given** an owned circle with an active session, **When** closure is confirmed, **Then** it is refused, whoever leads the session, and nothing changes.
3. **Given** a current teacher or supervisor chosen as the new owner, **When** they accept within 7 days, **Then** they own the circle at once and are a teacher in it. The former owner stays a teacher.
4. **Given** a request that was refused, cancelled, or expired, **When** the owner returns, **Then** the circle is unsettled again and they can choose someone else or archive it.
5. **Given** a recipient who left the circle, became a student, or closed their account, **When** the request is viewed or accepted, **Then** it is no longer valid and the owner must choose again.
6. **Given** every owned circle is transferred or marked for archiving, **When** closure is confirmed, **Then** the marked circles are archived, their members are notified, and the account closes, all together or not at all.
7. **Given** the set of owned circles changed after the owner confirmed, **When** closure runs, **Then** it is refused and the app shows the current list.

---

### User Story 8 - Erase After 30 Days (Priority: P1)

As a person who asked for deletion, my personal data is really erased after the 30 days, even if a step fails the first time.

**Why this priority**: Deletion that never finishes breaks the promise to the person and the store rules.

**Independent Test**: Move the clock past the erasure date with the identity provider and file storage failing. Data in the database is erased, the failed steps are retried until they succeed, and nothing is erased early.

**Acceptance Scenarios**:

1. **Given** the erasure date has passed, **When** the job runs, **Then** the personal data listed in FR-045 is erased, and recitation, grade, and attendance history remains under "deleted user".
2. **Given** the person sent messages or voice notes, **When** erasure completes, **Then** their text and files no longer exist, and the conversation shows them as it shows any deleted message.
3. **Given** the identity provider or file storage is unavailable, **When** the job runs, **Then** the remaining steps are retried and the account stays closed.
4. **Given** one account fails repeatedly, **When** the job runs, **Then** other due accounts are still erased and the overdue account is visible to the operator.
5. **Given** a person who graded others agreed to leave their name, **When** erasure completes, **Then** their students still see that name on their grades and notes, and every other personal item is erased.
6. **Given** a person who graded others did not agree, **When** erasure completes, **Then** their students keep the grades and notes, given by "deleted user".
7. **Given** erasure is complete, **When** the person signs up again with the same email, **Then** they get a new, empty account with no link to the old one.

---

### Edge Cases

- Same-Firebase-UID re-registration returns HTTP 409 with a valid `BackendSessionResponse` (idempotent session replay — treated as success by mobile). Different-Firebase-UID registration with an already-bound email returns HTTP 409 with `ERR_CONFLICT` and no session body; Firebase Auth prevents this at the identity layer but the API enforces a safety net.
- Missing or malformed Firebase ID token is rejected.
- A missing, revoked, unknown, inactive, or user-mismatched backend session ID is rejected on a protected request.
- Backend session inactivity beyond 30 days forces re-authentication.
- Missing full_name or country during first-time profile completion blocks completion until both are provided.
- A password reset asked for an email with no account, or a disabled one, shows the same answer as for any other email.
- Backend authentication endpoints never accept passwords or return Firebase ID or refresh tokens.
- A deleted account must not be able to create a new backend session using an old token, even if Firebase identity removal is delayed or fails.
- Retained teaching, chat, and recitation history must remain accessible only to users who were already authorized for that history.
- Recitation, grade, attendance, and correction records written by or about the person remain after erasure. Their own chat messages and attachments do not.
- A circle's name and description, and other people's messages, are kept even if they mention the person.
- A person who leaves their name and later wants it removed must use the support contact in the privacy policy.
- A restored account forgets the earlier answer about the name. The question is asked again at the next deletion.
- A student who returns keeps their place even if the circle is full. New joins are refused until the count falls below capacity.
- A closed account does not count toward circle capacity and is not added to new attendance rosters, queues, or reminders.
- A person removed from a circle while closed is not returned to it.
- Deleting again after a return starts a new 30-day period.
- A request to transfer a circle to its own owner, to a student, or to a non-member is refused.
- If the owner of a circle changes while a request is pending, the request is no longer valid.
- Two owners closing at the same time, each a member of the other's circle, must both finish or be told to retry. Neither may hang.
- A restored backup may contain data that was already erased. It must be erased again before the service returns to use.
- Accounts deleted before this amendment cannot be restored. Their remaining messages are erased by the same job.
- Account closure is blocked without mutation while the user has an active participant record in an active live session; an already-issued media credential must not remain usable after deletion.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The Flutter client MUST allow account registration with email/password through Firebase Auth. Firebase Auth MUST reject any registration attempt that uses the same email under a different Firebase identity before the request reaches the API. The API MUST provision the corresponding local user from a verified Firebase ID token and MUST apply the following idempotency rules: (a) if the Firebase UID is already provisioned, the API MUST return HTTP 409 with a valid `BackendSessionResponse` body (a fresh session is issued and stored by the mobile client — treated as success); (b) if a different Firebase UID attempts to register with an email already bound to an existing local user, the API MUST return HTTP 409 with `{ "error": { "code": "ERR_CONFLICT", "message": "..." } }` and MUST NOT create or return a session.
- **FR-002**: System MUST securely store passwords in non-plaintext form (via Firebase credential handling) and MUST never return passwords in API responses.
- **FR-003**: The Flutter Firebase SDK MUST authenticate credentials, create identities, and refresh Firebase ID tokens. The API MUST verify Firebase ID tokens and return only an opaque current-device backend session identifier, never Firebase tokens.
- **FR-004**: System MUST enforce backend session inactivity logout at 30 days and require re-authentication after inactivity expiration.
- **FR-005**: System MUST invalidate only the current device/session on logout and reject subsequent protected access for that revoked session until re-authentication.
- **FR-006** *(amended by ADR-010, 2026-11-22: the creator becomes teacher; another person becomes teacher only by accepting a named teacher invitation. Read the direct-assignment wording below through ADR-010.)*: System MUST not assign any circle role during self-registration. Circle creation MUST let the creator assign existing registered users as one or more teachers and one optional backup supervisor; if no teacher is selected, the creator MUST become teacher, otherwise the creator MUST become supervisor. Invite acceptance MUST create a student membership. A teacher or supervisor may change another member between student, supervisor, and teacher, but MUST NOT change their own role or leave the circle without a teacher.
- **FR-007**: After backend-session creation, system MUST enforce both Firebase ID-token and `X-Halaqaty-Session-ID` validation on every protected route, rejecting missing, malformed, expired, revoked, unknown, inactive, or user-mismatched credentials. Registration and backend-session creation require only the Firebase ID token.
- **FR-008**: System MUST enforce authorization using PostgreSQL `circle_members` roles per circle for protected endpoints.
- **FR-009**: System MUST allow authenticated users to create, read, and update their own basic profile.
- **FR-010**: System MUST provide mobile flows for register, login, logout, profile view, and profile edit.
- **FR-011**: System MUST return standardized error responses as `{ "error": { "code", "message", "fields?" } }` with documented codes for auth/profile/authorization failures.
- **FR-012**: System MUST require `full_name` and `country` for first-time profile completion. **Amendment (Karim, 2026-12-21):** a request that changes only `preferred_language` is a preference, not a completion. It MUST be accepted without `full_name` and `country`, and MUST NOT mark the profile complete. The app saves the language as soon as it is chosen, switches after the server confirms, and keeps unsaved edits; on failure it returns to the previous language and says so. **Amendment (Karim, 2026-12-22, OQ-069, ADR-040):** first completion also requires `birth_date`, a real date (`YYYY-MM-DD`) from 1900-01-01 to the current UTC day. **Amendment (Karim, 2026-12-22, "أكيد باليوم", "أيوه، طريقة أ"):** the age is checked to the day: if the person has not completed 13 years on the current UTC day (a 29 February birthday counts from 1 March in years without it), the system MUST refuse with `ERR_BELOW_MINIMUM_AGE` (422), store nothing from the request, and the app MUST show a gentle message that Halaqaty is for people aged 13 and over for now. The column stays nullable. Existing accounts are all test accounts and get a birth year by a one-off data update, not by code (Karim, 2026-12-22). A later change of `birth_date` follows the same rule. **Amendment (2026-12-22, PR 51 security review M1, ADR-040 decision 7):** completion is required before anything else. While the signed-in user has no `birth_year`, the app MUST lead every authenticated route to the profile completion screen, where only completing the profile, closing the account and signing out are available; a successful completion opens home, and an under-13 refusal keeps the person there. The server MUST refuse creating a circle, joining one by code, link or discovery, and accepting a circle invitation with `403 ERR_PROFILE_INCOMPLETE` until `completed_at` and `birth_year` are both set; every other way to reach people (circle chat, direct messages, live sessions) requires circle membership. Only the year is stored, as `birth_year`; the full date MUST NOT be stored, logged or returned. `birth_year` is returned only to its owner. **Amendment (Karim, 2026-12-24):** the app MUST offer the date of birth as three lists (day, month, year), always side by side in one row, and the country as a searchable list of names in the app's language. The days follow the chosen month and year; a chosen day that no longer exists is cleared with a message, never changed silently. Every year from 1900 to the current one is offered, so an age under 13 is refused with the message above, not hidden. The search finds Arabic and English names in either language. The API still carries the two-letter code, which the person never sees; a saved code outside the list is kept until the person chooses another country.
- **FR-013**: System MUST enforce rate limits for REST requests per IP and per user, and WebSocket limits of max 3 active connections per user and max 30 messages/min/user/circle.
#### Account closure (amended 2026-12-20)

FR-014 to FR-021 are rewritten here. The 2026-09-26 versions describe the running code until this amendment is implemented.

**Closing**

- **FR-014**: Deactivation and deletion MUST each require explicit confirmation and a verified Firebase `auth_time` no more than five minutes old. Token issue time MUST NOT substitute for it.
- **FR-015**: Closing MUST end access on every device at once: all backend sessions and device tokens are removed, and every authenticated entry point refuses the account.
- **FR-016**: Closing MUST NOT erase personal data, excuse reasons, messages, or the sign-in identity.
- **FR-017**: Historical circle, session, recitation, grade, and attendance records MUST never be hard-deleted by closure or erasure. A closed or erased person MUST NOT read or change them.
- **FR-018**: A person who owns an active circle MUST settle every one by an accepted transfer or by archiving before closing. A person who owns none may close, whatever their role in other circles.
- **FR-019**: A closure MUST take effect completely or not at all. Repeating a closure request MUST NOT move the erasure date.
- **FR-020**: The app MUST say that the account is closed and when data will be erased. It MUST NOT say that the account has been deleted before erasure completes.
- **FR-021**: Closure MUST be refused while the person is present in an active live session. Session admission and closure MUST serialize so that no media credential is issued after closure.
- **FR-022**: Before confirming, the app MUST show what will be erased, what will be kept and why, and the erasure date. Deactivation MUST state that nothing is erased.
- **FR-023**: Deletion MUST set the erasure date to exactly 30 days after closure, stored in UTC and shown in the person's time zone. Deactivation MUST NOT set one.
- **FR-024**: Deactivate and Delete MUST be separate, clearly named choices, with Delete as easy to find as Deactivate.

**While closed**

- **FR-025**: A closed account MUST be absent from member lists, people search, transfer recipients, new rosters, queues, reminders, and notifications, and MUST NOT count toward capacity.
- **FR-026**: Until erasure, existing history MUST keep the display name. The app MUST NOT tell members that an account was closed.
- **FR-027**: Nobody may send a private message to a closed account. Existing conversations stay readable for the other person under the F-004 rules.

**Returning**

- **FR-028**: Only a sign-in that happened after the closure may restore an account. An identity token or device that was signed in earlier MUST NOT.
- **FR-029**: A valid sign-in to a deactivated account MUST restore it and start a session in one step.
- **FR-030**: A valid sign-in to an account waiting for erasure MUST NOT restore it. It MUST report the erasure date, and restoring MUST need a separate confirmation.
- **FR-031**: Restoring MUST be refused at and after the erasure date.
- **FR-032**: Restoring MUST bring back the profile, messages, settings, excuse reasons, notification history still within its retention, and every membership that still exists with its current role. It MUST NOT bring back circle ownership, archived circles, old sessions, or old device tokens.
- **FR-033**: The closed state and erasure date MUST be reported only to a caller with a verified, unrevoked identity token for that account.

**Circle transfer**

- **FR-034**: The owner of an active circle MUST be able to ask one current teacher or supervisor of that circle, with an open account, to take ownership. A circle has at most one pending request.
- **FR-035**: A request MUST expire 7 days after it was sent. The owner may cancel it and the recipient may refuse it. The owner can then send a new one.
- **FR-036**: Only the named recipient may accept, once. Acceptance MUST recheck that the request is pending and unexpired, the circle is active, the sender still owns it, and the recipient is still an eligible teacher or supervisor.
- **FR-037**: Acceptance MUST move ownership at once and make the recipient a teacher if they were a supervisor. The former owner stays a teacher. The app MUST state both effects before the recipient accepts.
- **FR-038**: Ownership MUST NOT move without acceptance. An accepted transfer stands even if the former owner does not close the account.
- **FR-039**: The recipient MUST be notified of a request and the owner of its acceptance or refusal. Notification text MUST NOT name the circle or a person, or say that an account is closing.

**Owner closure**

- **FR-040**: Closure MUST be refused while any owned active circle has an active session, whoever leads it.
- **FR-041**: The closure request MUST name every owned active circle to be archived. If the list differs from the circles still owned, closure MUST be refused and change nothing.
- **FR-042**: Archiving, member notices, and closure MUST commit together. Notices bypass the ordinary circle-archive preference and follow quiet hours (OQ-064). A later push failure MUST NOT undo closure.
- **FR-043**: Each archived circle, each ownership change, and each account state change MUST produce an audit event without email, name, or token.
- **FR-044**: Closure for owners, teachers, and supervisors MUST stay unavailable until a new independent security review of this design's implementation is recorded and Karim approves enabling it.

**Erasure**

- **FR-045**: After the erasure date, the system MUST erase: email, full name, country, phone, bio, avatar reference, birth year, time zone and language choice, excuse reasons, notification history and preferences, pending invitations and transfer requests, the text of the person's messages, the files and file names of their uploads, and the sign-in identity. It MUST also erase the display name, recitation notes about the person, and attendance-correction reasons about the person, unless FR-055 applies.
- **FR-046**: Erased message text and files MUST NOT be recoverable through the app, the API, search, reply previews, or stored file versions.
- **FR-047**: Each erasure step MUST be repeatable and MUST be retried until it succeeds. A failure in one account MUST NOT delay others. The account stays closed throughout.
- **FR-048**: Erasure MUST NOT touch a deactivated, restored, or open account.
- **FR-049**: Restore and erasure MUST serialize so that only one takes effect.
- **FR-050**: An operator MUST be able to see how many accounts are overdue, the age of the oldest, and which step is failing, without personal data.
- **FR-051**: An old identity token MUST NOT recreate or reopen an erased account.
- **FR-052**: Accounts closed before this amendment MUST be treated as past their erasure date.
- **FR-053**: After a database restore, due erasures MUST run before the service accepts users. Accounts erased after the backup was taken MUST be erased again.

**Identity after erasure**

- **FR-054**: When a person whose grade, note, or assessment is on another person's record deletes their account, the app MUST ask whether their display name may stay. It MUST explain the isnad reason and what stays, with no answer preselected. Deletion MUST NOT depend on the answer, and the request MUST be refused if the answer is missing.
- **FR-055**: If they agree, only the display name and staff notes and correction reasons about them stay. Everything else in FR-045 is erased.
- **FR-056**: In every other case, including accounts closed before this amendment, the person MUST appear as "deleted user". Their former user ID MUST NOT be returned by the API, and they MUST NOT appear in per-student lists or pages.
- **FR-057**: Grades, notes, and correction reasons that the erased person wrote about others MUST stay on those people's records.
- **FR-058**: No stored digest of the sign-in identity may remain after erasure.
- **FR-059**: Sign-up MUST say that a person who teaches may be asked to leave their name on their students' records, and why. This notice does not replace the question in FR-054.

**Password reset (OQ-079)**

- **FR-060**: The sign-in screen MUST offer a password reset by email, sent by Firebase Auth from the app. The backend MUST NOT receive the request or the new password.
- **FR-061**: On the reset screen, the answer MUST be the same whether or not the email has an account, whatever Firebase reports. A bad email, no internet, too many requests and any other failure MUST each have a clear message in Arabic and English.
- **FR-062**: The email MUST be requested in the app's current language.

- **FR-063**: A sign-in, a restore, or a repeated registration after a password reset MUST sign out the person's older devices. The backend reads the account's `tokensValidAfter` time from Firebase before the database transaction, and refuses the request if that read fails. Under the account lock it then revokes the backend sessions created before that time, deletes the push tokens created before it, and deletes all of the account's push tokens if any session was revoked. The new session is stored last. A session counts from the moment the person entered the password (the token's `auth_time`, or the database time if it is missing), and a push token counts from its session, so that every compared time comes from Firebase's clock.
- **FR-064**: Registering a push token MUST ask Firebase whether the sign-in was revoked, and refuse with 401 if it was or if Firebase cannot answer, so an older device cannot add a token after the reset. The same query that stores the token MUST recheck that the device's session is still active, so a request already on its way cannot add one after its session was revoked.
- **FR-065**: A normal sign-in, an expired ID token, or a second device MUST NOT sign anyone out when there was no reset.

**Limits**:

- The older devices are signed out when the person signs in again, not at the reset. Until then Firebase refuses to refresh their sign-in, so their API requests stop within one hour, but an open live connection and push notifications go on.
- A person already in an audio room on an older device can stay until the room's 4-hour limit.
- The time comes from Firebase, not from the reset itself. By Firebase's documentation, other major account changes, such as a new email address, also end its sign-ins, and an administrator can do the same. Each has the same effect at the next sign-in. Nothing in our own code moves it: signing out, closing and restoring an account do not.
- Firebase gives these times in whole seconds. A sign-in with the old password in the same second as the reset can survive.
- A sign-in with the old password that was in progress at the reset, and is stored after the owner's first new sign-in, lasts until the next sign-in. Its API use ends within an hour, and it cannot register for push notifications once Firebase reports the reset.
- If a token carries no `auth_time`, or for sessions and push tokens stored before this change, the database clock is compared with Firebase's, so a difference between the two clocks can matter there.
- Firebase limits resets for each account, so its "too many requests" answer may reveal that an email has an account; this was not tried on the live service.

**Full terms, privacy policy and consent (OQ-078, 2026-12-24)**

- **FR-070**: The app MUST show the full terms of use and the privacy policy in Arabic and English, without a connection, before sign-up, on the agreement screen and from the profile.
- **FR-071**: The agreement screen MUST show the approved summary, a link to each text, and a separate tick for the use of personal data that starts empty. Without the tick, the agree button MUST explain what is missing and MUST NOT send anything.
- **FR-072**: Accounts that agreed to an earlier version MUST be asked again, once. Sign out and account closure MUST stay available.
- **FR-073**: The registration screen MUST say that the email is used to create the account, and link to both texts, before the account is created.
- **FR-074**: When the server does not know the app's terms version, the app MUST ask the person to update the app, and MUST NOT describe it as a failed save.
- **FR-075**: The profile MUST have a "Terms and privacy" page with both texts, the date of the agreed version, and a way to open the phone's permission settings.
- **FR-076**: Before the first time a person opens the microphone in a live room, the app MUST say who hears them, that it keeps working while the phone is locked or another app is open, and that the session is not recorded. The phone's own permission request MUST come only after they agree. "Not now" MUST leave them listening. After a refused phone request it MUST come again before the next one.
- **FR-077**: The terms and the policy MUST NOT be published, and no release build MUST be made, while a text holds an unfilled placeholder.
- **FR-078**: Every promise in the texts about staff (closing an account, objections within 30 days, data and guardian requests, abuse evidence) MUST have a written staff procedure before publication, or be removed from the text.

### Key Entities *(include if feature involves data)*

- **User**: Authenticated account identity with Firebase UID, email, status, and audit timestamps.
- **Profile**: User-managed personal details including full_name, display_name, bio, country, avatar_url, and updated_at. `full_name` and `country` are mandatory on first completion.
- **CircleMember**: Per-circle authorization record mapping user_id + circle_id to role (student/teacher/supervisor) and membership status.
- **UserSession**: Backend session activity record used for inactivity timeout enforcement, including last_activity_at and revoked_at.
- **Account state**: One of open, deactivated, waiting for erasure (with a date), or erased.
- **Circle ownership transfer**: A request from a circle's owner to one teacher or supervisor. It is pending, accepted, refused, cancelled, or expired.
- **Erased account record**: A random reference that holds history together. It has a display name only if the person chose to leave it. It can never sign in.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: At least 95% of successful login attempts complete in under 2 seconds end-to-end.
- **SC-002**: 100% of requests to protected endpoints with missing, invalid, or unauthorized credentials are rejected.
- **SC-003**: At least 90% of users complete registration and first profile update without support assistance.
- **SC-004**: 0 confirmed cases of plaintext password exposure in stored records or API responses.
- **SC-005**: In acceptance tests, 100% of requests from a closed account are refused on every entry point except sign-in and restore.
- **SC-006**: In acceptance tests, every refused closure leaves all accounts, circles, transfers, and notices unchanged.
- **SC-007**: An account restored on day 29 matches its state before closure in every item of FR-032.
- **SC-008**: With all services available, every due account is fully erased within 24 hours of its erasure date, and none before it.
- **SC-009**: After erasure, a search of every user-linked stored field finds none of the test person's email, names, phone, message text, file names, excuse reasons, staff notes about them, or identity digest. If they left their name, only the items in FR-055 are found.
- **SC-010**: 100 concurrent runs each of closure against session start, membership change, transfer acceptance, restore, and another owner's closure end without a hang or a mixed state.
- **SC-011**: An owner can see what blocks closure, and act on it, without leaving the closure flow.

## Release Conditions

These are outside this implementation and must be complete before a public store release:

- **RC-001 (Google Play)**: A public web page where a person can ask for deletion without the app, named in the Data safety form. Deferred by Karim on 2026-12-20.
- **RC-002 (App Store)**: A confirmation to the person when erasure completes. This needs an email service and an ADR.
- **RC-003 (both)**: A published privacy policy that lists what is erased, what is kept and why, the 30 days, the isnad choice, and how long backups and logs keep data. It must not call the remaining history anonymous. Monthly database backups are kept for 12 months today and archived logs have no limit, so Karim must decide both periods. It also needs a contact for removing a name that was left.
- **RC-004 (App Store)**: When Sign in with Apple is added, erasure must also revoke the person's Apple tokens.
- **RC-005 (both)**: A name left by choice, notes written by a deleted teacher, and history without a name are a known review risk. Karim must confirm the published justification before submission.
- **RC-006 (both)**: **Email enumeration protection** is on in the Firebase project of the release (see the [setup guide](../../docs/engineering/guides/firebase-livekit-testing-setup.md)). Without it, sign-in can tell anyone whether an email has an account. It must be on before any real person's data, including the closed trial.

## Assumptions

- Email/password registration and login use Firebase Auth token issuance and verification model.
- Authorization decisions are based on per-circle roles in `circle_members`, not global role-only authorization.
- Basic profile fields are limited to onboarding-relevant identity data and exclude advanced settings.
- API changes remain backward-compatible and contract-first through `docs/contracts/openapi.yaml`.
- Full admin dashboard remains out of scope for this feature.
- F-008 stores and delivers the notices. Its 30-day history rule is unchanged.
- The 30 days are counted as 30 × 24 hours from closure.
- Ownership transfer is offered only inside the closure flow. A general "transfer my circle" screen is not part of this work.
- Email/password is the only sign-in method in the app, so reauthentication uses the password.
- Avatar upload does not exist. Whoever adds it must add its files to erasure. Until then the first version shows the first letter of the name and accepts no picture URL (Karim, 2026-12-22). When upload comes, any picture is allowed, not only a real face; the only rule is no inappropriate content.
- Avatar upload, email verification, and Google/Apple sign-in remain separate F-001 work.
