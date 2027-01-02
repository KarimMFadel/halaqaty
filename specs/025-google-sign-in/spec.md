# Feature Specification: Google Sign-In and Confirmed Email

**Feature Branch**: `025-google-sign-in`
**Created**: 2027-01-02
**Status**: Approved by Karim, 2027-01-02
**Input**: Sign in with Google as the main way, keep email and password, confirm every email, close an account without a password, sign out everywhere, and keep the sign-in provider in one place so that it can be replaced.

## Scope

Google becomes the main way in. Email and password stay as the second way, and a person must
confirm the email before the account opens. The phone app (Android) and the web app get the
same behaviour in the same release.

Firebase stays the sign-in provider, on its plain version. Each app and the server talk to it
through one boundary, so that a later move touches few places. Push notifications stay on
Firebase whatever happens to sign-in.

**Words used here**

| Word | Meaning |
|---|---|
| Sign-in identity | What Firebase knows: an ID, an email, and the ways to sign in |
| Halaqaty account | The person's record on our server. It is made only when the person presses "Create account" |
| Confirmed email | Google vouches for it, or the person opened the link we sent |

**Not included:** SMS or phone sign-in (OQ-001 stays), Facebook, Google or Apple sign-in on
iPhone (that comes with the iPhone release, which also needs "Sign in with Apple"), changing
the email of an account, a list of signed-in devices, accounts for children under 13, moving to
another provider, a "shared computer" mode on the web, and opening an invitation link straight in the phone app: today it opens the web only, and a phone user pastes the link.

## Clarifications

### Settled with Karim, 2027-01-02

- Q: Remove passwords entirely? → A: No. Google first, email and password kept.
- Q: SMS or Facebook? → A: No. Cost, numbers that change hands, siblings sharing one number.
- Q: Firebase or Supabase? → A: Stay on plain Firebase, isolated. Supabase is the way out if prices or the place of the data become a problem.

### Answered by Karim, 2027-01-02

He approved the plan and all three recommendations ("موافق على الكل").

| # | Question | Answer and reason |
|---|---|---|
| Q1 | Must a person who chose email and password confirm the email before using the app? | **Yes.** Otherwise someone can open an account with another person's email. That person could later sign in with Google and land in it. Google users never see this step |
| Q2 | Does the closed trial wait for this feature? | **Yes.** The server is not rented yet, so it delays nothing now, and the first sign-in is one of the things the trial should test |
| Q3 | This is sign-in code, which needs Karim's own deep review. May the independent attack review replace it, for the whole feature? | **Yes**, as for [PR 150](https://github.com/KarimMFadel/halaqaty/pull/150), if every role gives 90% or more and no must-fix point is open |

## User Scenarios & Testing

### User Story 1 - Enter with Google (Priority: P1)

A new person presses "Continue with Google", chooses an account, sees which email will be used,
checks the name, and creates the account. Next time, choosing the account is enough.

**Why this priority**: It removes the password for most people, which is the reason for the feature.

**Independent Test**: On a phone and on the web, create an account with Google, sign out, and sign in again.

**Acceptance Scenarios**:

1. **Given** no Halaqaty account for that Google account, **When** the person chooses it, **Then** the app says "No Halaqaty account for this email", shows the email, fills in the name from Google, and offers "Create account" and "Use another account". Nothing is created on our server before "Create account".
2. **Given** an existing account, **When** the person chooses it, **Then** the app opens with no further question.
3. **Given** "Use another account", **When** it is pressed, **Then** the Google chooser shows every account again, and nothing is left on our server.
4. **Given** the chooser was closed, **When** the person returns, **Then** the sign-in screen shows no error.
5. **Given** no internet, a phone without Google services, or a pop-up blocked by the browser, **When** the press fails, **Then** a clear message says so and points everyone to email and password, with "Forgot password" for anyone who never set one. On the web, a page opened inside another app also says to open it in the browser.
6. **Given** an invitation link was opened on the web, **When** the person finishes signing in by either way in that tab, **Then** the invitation opens.
7. **Given** a child uses a parent's phone, **When** the parent's Google account was chosen, **Then** the "Create account" screen shows that email, says that the account is for the person who will use the app, and offers another account.

---

### User Story 2 - Email and password with a confirmed email (Priority: P1)

A person without a usable Google account registers with an email and a password, opens the link
in the email, and then creates the account.

**Why this priority**: People aged 13 and 14 in Egypt cannot manage their own Google Account, and some phones have no Google services.

**Independent Test**: Register with a new email, try to go on before confirming, confirm, and go on.

**Acceptance Scenarios**:

1. **Given** a new email and password, **When** the person registers, **Then** a screen says which email got the message, in the language of the app, with "I confirmed it", "Send again" and "Use another email".
2. **Given** the email is not confirmed, **When** the person presses "I confirmed it" or signs in again later, **Then** the app stays on this screen and our server refuses to open or create an account.
3. **Given** the link was opened, on any device, **When** the person returns to the app, **Then** it goes on by itself to the name step of User Story 1.
4. **Given** the message did not arrive, **When** the person looks for help, **Then** the screen mentions the spam folder, and "Send again" works once a minute.
5. **Given** the app or the page was closed in between, **When** the person opens it again on the same device, **Then** the same step shows; on another device they sign in and reach it.
6. **Given** the link has expired or was used, **When** it is opened, **Then** the page says so, and the screen in the app says to use the newest message, and if its link says it was used, to press "I confirmed it".
7. **Given** the email was mistyped, **When** the person presses "Use another email", also after a restart, **Then** they start again with an empty form.

---

### User Story 3 - One person, one account (Priority: P1)

Whoever uses Google one day and a password the next reaches the same account.

**Independent Test**: With one Gmail address, go password then Google, and Google then password.

**Acceptance Scenarios**:

1. **Given** an account with a confirmed Gmail address and a password, **When** the person continues with Google, **Then** they reach the same account and the password still works.
2. **Given** a Google account whose address is not Gmail, and a Halaqaty account with a password for it, **When** the person continues with Google, **Then** the app asks for the password once, connects the two, and opens the account. "Forgot password" is on that step, for an owner who never set one.
3. **Given** an account made with Google, **When** the person tries to register the same email with a password, **Then** the app says that the email is in use and offers Google or "Forgot password", without naming how the account was made.
4. **Given** someone registered another person's email and never confirmed it, **When** the owner of the email continues with Google, **Then** the owner gets a new, empty account, and the other person's password does not open it. If that person had also connected their own Google from outside our apps, the owner is told to use "Forgot password" first; after it, both ways work for the owner and neither works for the other person.

---

### User Story 4 - Close the account without a password (Priority: P1)

**Why this priority**: Google Play requires account deletion for everyone, and today it asks for a password that a Google user does not have.

**Independent Test**: Deactivate, restore and delete an account that has only Google.

**Acceptance Scenarios**:

1. **Given** an account with Google only, **When** the person closes it, **Then** the last step is "Confirm with Google" in place of the password.
2. **Given** an account with both ways, **When** the person closes it, **Then** they may use either.
3. **Given** another Google account was chosen in the confirmation, **When** it returns, **Then** nothing closes, and the app says which email is needed.
4. **Given** a closed account that can be restored, **When** the person signs in with Google, **Then** the existing restore screen opens.

---

### User Story 5 - Sign out of every device (Priority: P2)

A person who lost a phone, or used someone else's, signs out everywhere from the profile.

**Why this priority**: Today only a password reset does this, and a Google user has no password to reset.

**Independent Test**: Sign in on a phone and on the web, sign out everywhere from one, and use the other.

**Acceptance Scenarios**:

1. **Given** two signed-in devices, **When** the person confirms "Sign out of all devices", **Then** both must sign in again, the one in hand included, and notifications stop on both. The confirmation says that a lost phone which still holds the Google account, or a known password, can sign in again, and how to stop that.
2. **Given** the sign-in provider cannot be reached, **When** the person confirms, **Then** the app says that it could not be confirmed, and trying again is safe. It never says that nothing changed.

---

### User Story 6 - Ready to change the provider (Priority: P2)

The project can leave Firebase sign-in without searching the whole code.

**Independent Test**: The boundary checks fail when a file outside the boundary uses the provider's library; the exit rehearsal is done once with invented accounts.

**Acceptance Scenarios**:

1. **Given** the phone app, the web app and the server, **When** the checks run, **Then** only the named boundary files use the provider's sign-in library.
2. **Given** invented accounts (password, Google, both), **When** they are exported and imported into a local Supabase, **Then** a written record says what worked, what did not, and what people would have to do again.

### Edge Cases

- The Google name is empty, one letter, or longer than our limit: the person corrects it in the name step; it is never cut silently.
- Google gives no email, or one it does not vouch for: the email must be confirmed like any other.
- Two presses, or a press in two tabs: one account and one session.
- The session ends while the Google chooser is open.
- The email belongs to an account closed by app staff: the existing closed page shows, for both ways.
- The account is waiting for deletion: the existing restore screen shows, for both ways.
- Someone other than the owner asked for the confirmation message: it says to ignore it if they did not ask.
- The email belongs to another Halaqaty account that this sign-in cannot open: the app says so and gives the support address. It never joins them by itself.
- Two browser tabs reach two different people's sign-in: each step acts only for the email it shows, otherwise it starts again.
- On a shared phone, signing out also clears Google's remembered choice, so the next person sees the chooser.
- On the web, signing out of Halaqaty does not sign out of Google in the browser; the signed-out screen says so to people who used Google.

## Requirements

### Functional Requirements

**Entering**

- **FR-001**: The welcome path of both apps MUST offer "Continue with Google" first, and email and password as a clear second choice. The iPhone app MUST NOT show Google until "Sign in with Apple" exists.
- **FR-002**: Every Google sign-in started by a press MUST show the account chooser, even if one account is remembered.
- **FR-003**: The app MUST ask Google for the email and basic profile only. It MUST NOT store the Google photo or send it to our server.
- **FR-004**: A Halaqaty account MUST be created only after the person saw the email and pressed "Create account". The notice that the email is used for the account and the links to both legal texts (F-001 FR-073) MUST be on the sign-in screen, before any email is sent, and again here, with the notice about a teacher's name on records (F-001 FR-059). Both texts MUST open from every step. Terms, privacy consent and profile completion stay as they are.
- **FR-005**: The server MUST tell an unknown sign-in identity apart from a refused one, without revealing anything about other emails.
- **FR-006**: Leaving before an account exists MUST sign the person out on the device and leave nothing on our server. The app MUST NOT delete the sign-in identity: it cannot be sure that no account was made in the meantime.
- **FR-007**: A cancelled chooser MUST NOT show an error. Every other failure MUST have a clear message in Arabic and English.
- **FR-008**: Every new or changed screen MUST cover the states in the table below. Touch targets are at least 48 by 48, every control has a label for a screen reader, results and errors are announced once, the waiting time is not read every second, focus returns to what was pressed, and the screens work right to left, left to right, and with text at 200%.

| Screen | Idle | Busy | Offline | Refused | Done |
|---|---|---|---|---|---|
| Sign-in | Two ways, legal links | Both ways locked | Message, try again | Message for its reason | Next step |
| Confirm your email | Email, actions | While checking or sending | Message, keeps the email | Not confirmed yet; too many requests; old link | Goes on by itself |
| Password to connect | Email, password, "Forgot password" | Locked | Message, keeps the email | Wrong password; could not connect, opens anyway | Opens |
| Create account | Email, name, notices | Locked | Message, keeps the name | Name too short or long; email in another account | Terms step |
| Sign out of all devices | What it does, and the lost-phone advice | Locked | Message, try again | Could not be confirmed, safe to repeat | Sign-in screen |
| Confirm closing | By the connected ways | Locked | Nothing closed, or not certain | Another account chosen | Existing result |

**Confirmed email**

- **FR-010**: The server MUST refuse to create an account, open a session, or restore an account when the email is not confirmed, and MUST have its own answer for it. It reads this from the verified sign-in, never from the app.
- **FR-011**: The confirmation message MUST be in the language of the app, and may be requested again once a minute. Too many requests, no internet and other failures MUST have their own messages.
- **FR-012**: The app MUST check again when the person returns to it and when they press "I confirmed it".
- **FR-013**: When this is released, sessions and push tokens that already exist MUST end once, and accounts whose email was never confirmed MUST be listed and removed, or confirmed by hand when the owner is known. They MUST NOT confirm by themselves at the next sign-in, since the owner of the email could then land in a stranger's account.

**One person, one account**

- **FR-020**: The same confirmed email MUST lead to the same Halaqaty account by either way.
- **FR-021**: Connecting Google to a password account whose address Google does not vouch for MUST need the password once.
- **FR-022**: An unconfirmed registration MUST NOT give its maker access to what the owner of the email later creates: not by the old password, and not by a sign-in obtained before. A Google sign-in whose own email differs from the email of the identity MUST be refused, and so MUST one by a way that is no longer connected. In the first case the person is told that the Google address no longer matches, with "Forgot password" and the support address.
- **FR-023**: Messages MUST NOT reveal to a visitor which way an email signs in. The password reset keeps its single answer (F-001 FR-061).

**Closing and leaving**

- **FR-030**: Closing an account MUST accept a fresh confirmation by any way connected to it, for the same identity. The five-minute rule (F-001 FR-014) is unchanged.
- **FR-031**: "Sign out of all devices" MUST, after a confirmation, end every session of the person, the current one included, delete all their push tokens, and make older sign-ins useless, including one a lost phone still holds.
- **FR-032**: If the provider does not confirm that older sign-ins ended, FR-031 MUST NOT report success.
- **FR-033**: Signing out on the phone MUST also try to clear Google's remembered account. A failure or a phone without Google services MUST NOT stop the sign-out or the next sign-in.
- **FR-034**: After its session ended, an open connection MUST NOT be able to act any more.

**Boundary**

- **FR-040**: In each app, one boundary MUST hold every use of the provider's sign-in library and its error codes; the rest sees neutral names. Push messaging is outside this rule.
- **FR-041**: Automated checks MUST fail when FR-040 is broken, on the phone, the web and the server.
- **FR-042**: Moving the existing use behind the boundary MUST NOT change behaviour, and MUST be merged before Google is added.

**Texts**

- **FR-050**: The privacy policy MUST say what we receive from Google, that Firebase processes sign-in data in the United States, including the network address and the kind of device, that a registration left unfinished stays with Firebase until the person asks us to remove it, and that Firebase may keep deleted sign-in data for up to 180 days. The "about 5 weeks" line stays for our own backups only.

### Key Entities

- **Sign-in identity**: ID, email, confirmed or not, connected ways. Kept by the provider.
- **Halaqaty account**: unchanged. No new table or column.

## Success Criteria

- **SC-001**: A new person with a Google account on the phone reaches the terms step in at most three presses in our app and Google's chooser, and no typing. An extra page that Google itself shows does not count.
- **SC-002**: A returning Google user is in Home after at most two presses.
- **SC-003**: In every order of the two ways, one person has exactly one account.
- **SC-004**: No unconfirmed email can create, open or restore an account, tested against the server directly.
- **SC-005**: An account with only Google can be deactivated, restored and deleted on both apps.
- **SC-006**: After "Sign out of all devices" reported success, no other device can use the API, act on an open connection, or start a new session without signing in again, also when it was signing in at that moment.
- **SC-007**: The provider's sign-in library is used in one file of each app's code, apart from start-up configuration.

## Assumptions

- The app has no real users yet; existing accounts are for tests.
- Karim does the steps in the Firebase and Google consoles and makes the release signing key. The [guide](quickstart.md) lists them.
- The Firebase project is on the plain version, not upgraded to Identity Platform. Seen in the console of the test project on 2027-01-02; the same check is needed if production gets its own project.
- An open call may last up to its existing limit after the sessions end, as decided for password reset on 2026-12-24.
- Google's rule is that a person in Egypt manages their own Google Account from 15. Whether a supervised account of 13 or 14 can sign in here is unknown, and email and password cover it.
