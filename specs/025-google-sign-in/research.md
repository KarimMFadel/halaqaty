# Research: Google Sign-In and Confirmed Email

Checked 2027-01-02. "Try" means the documents are silent and T003 must prove it before building.

## 1. What Firebase does with the same email

Default setting: "Link accounts that use the same email" ([users](https://firebase.google.com/docs/auth/users)).

| Before | Then Google | Documented | Consequence |
|---|---|---|---|
| Password, not confirmed, Gmail | trusted over untrusted | Google **overwrites** the password | The server never gave that identity an account (FR-010). The ID may stay the same, so the first maker's old sign-in must die: try, and see below |
| Password, confirmed, Gmail | both trusted | Links | Password still works: try |
| Password, other domain | Google is trusted for `@gmail.com` only; the web page says Google-hosted addresses never raise the error | `account-exists-with-different-credential`, or a link | Handle both: sign in with the password, then link. Try, also with a Workspace address if one is available |
| Google, then register with a password | | `email-already-in-use` expected | Point to Google or the reset. Try whether the reset adds a password |

Firebase also documents a known problem with linking in some projects. If linking fails after the
password is right, the app opens the account with the password and says that Google could not be
connected.

**Decision**: confirm the email before our server creates or opens an account. It is the one rule
that removes the most danger, but not all of it. Three more checks use what the server already reads
from Firebase at registration and session start (`GetUser` in `VerifyAndCheckRevoked`):

- The person signed in (`auth_time`) after Firebase last ended the account's sign-ins. In the emulator, Google taking over an unconfirmed registration moves that time, so the maker's older sign-in is refused, also one made with their own Google.
- The way in the token (`sign_in_provider`) is still connected. An old password sign-in that refreshed its token after Google replaced the password is refused.
- For a Google token, the email of the connected Google account equals the email of the identity, ignoring letter case and spaces around it, and nothing else. Someone who registered a stranger's email and connected their own Google to it is refused.

The first two answer `401`, the third `403` with its own code, since a person whose Google address really
changed needs to know why. They use the password, or "Forgot password", or write to us. All are
refused only where an account is created, opened or restored: the same Firebase read also serves the
deletion of a closed account, which must never be stopped.

**Left over**: someone registers a stranger's email, and the stranger opens the confirmation link
without having asked. The maker then knows its password. The message says to ignore
it, and a password reset by the owner ends the access. Every email sign-up has this limit.

## 2. Google on the phone

**Decision**: `google_sign_in` 7 with Firebase's Google credential, as Firebase documents for
Flutter. It is one new library.

- It needs the SHA fingerprints of every key that signs a build people install: debug, our release key, and Play's own key later. The release build still uses the debug key (`mobile/android/app/build.gradle.kts`).
- A wrong fingerprint may be reported as "cancelled". FR-007 hides cancellations, so a build set up wrongly would look silent. In debug and profile builds the app logs the code, and T035 tries a build signed with the release key.
- `initialize` runs once for the life of the app and finishes before any other call, also before a `signOut` after a restart: one cached future in the boundary.
- `authenticate()` shows the chooser. Sign-out calls the library's `signOut()`, which may throw without Google services. It is best effort, with a short time limit, and never part of the "cleanup pending" state of `auth_controller.dart`, which would block the next sign-in. Whether the chooser always shows after that: try.
- A phone without a Google account may answer `unknownError`. The table of errors below sends it to "unavailable".
- Without Google services: expected to fail. The message leads to email and password.

## 3. Google on the web

**Decision**: Firebase's pop-up, with `prompt: 'select_account'`, in a second Firebase instance that
is made only when the sign-in or closing page opens. It has the pop-up resolver and keeps nothing
after the page. The Google credential it returns then signs in the main instance.
On the closing page it first gets a copy of the signed-in person (`updateCurrentUser`) and uses
`reauthenticateWithPopup`, so that a wrong account is refused and the signed-in person does not change (part 11).

- Browsers block a pop-up that opens too long after the press. Firebase prepares it early on Safari and phones only when the resolver was given at the start ([source](https://github.com/firebase/firebase-js-sdk/blob/main/packages/auth/src/platform_browser/popup_redirect.ts)). Giving it to the main instance would load Google's frame on every page and make the start wait for it, which `frontend/src/auth/identity.ts` avoids on purpose.
- Google refuses browsers inside other apps, where shared links often open. The page says to open it in the browser, or use the email.

- Redirect rejected: needs Firebase's pages on our own domain for browsers that block third-party storage.
- The content policy in `frontend/README.md` must allow `https://apis.google.com` in `script-src` and the sign-in domain in `frame-src`; `Cross-Origin-Opener-Policy` must not cut the pop-up off. The exact list comes from a run under the real policy (T033).
- T003 tries it on real Chrome, Safari on a Mac or iPhone if one can be borrowed, and Chrome on Android. The emulator alone is not proof. Without a Safari to try, this stays written as untested.

## 4. Where to enforce a confirmed email

On the server, in the two paths that create or open an account: registration and the start of a
session, which includes restore. Both already ask Firebase for a fresh check. Other requests need a
session, so they need no check.

Not on `POST /auth/closed-account/deletion`: a person asking for erasure must never be stopped.

## 5. Sign out everywhere

ADR-009 foresaw it. Ending only our sessions is not enough: a lost phone still holds a Firebase
sign-in and could open a new session. So Firebase ends its sign-ins first
(`RevokeRefreshTokens`), then our sessions and push tokens go in one transaction. If the second
step fails the answer is an error; the next sign-in ends the older sessions anyway through the
existing rule (F-001 FR-063).

A sign-in that Firebase checked just before, and that is stored just after, would survive. So after
storing any new session the server reads the revocation time again; if `auth_time` is before `TokensValidAfter`, as in F-001 FR-063, or
Firebase cannot answer, the new session is revoked and the request refused. This adds one call to Firebase
at sign-in. Reading inside the transaction was rejected: F-001 keeps network calls out of it.

The route uses the plain session check (`Require`), not the one that asks Firebase, so that the
same request can be repeated after Firebase ended the sign-ins. The app repeats it with the token it has, without
asking for a new one. The database step does not stop when the app disconnects.

Open WebSocket: deliveries check the session, but commands (`handleCommand` in `hub.go`) do not. The
same check goes before commands. This also closes the gap after a password reset.

Keeping the current device signed in was rejected: Firebase ends all sign-ins of the account at once.

## 6. The boundary

| Place | Today | After |
|---|---|---|
| Phone | `FirebaseAuth` or its provider in about 30 files of `lib/`, 27 test files; provider error codes also in `excuse_controllers.dart`, `moderation_failure.dart` and `progress_load_controller.dart` | `core/identity/identity_provider.dart` (neutral) and `core/identity/firebase_identity.dart` |
| Web | `firebase/auth` in 5 files; error codes also in `api/errors.ts` and `signInChecks.ts` | `src/auth/identity.ts` |
| Server | Interfaces exist; `firebase_verifier.go`, `account_erasure_worker.go` and `main.go` use the library | The same files; `DecodedToken` gains `EmailVerified`, and callers stop passing raw claims |

The column `firebase_uid` keeps its name. Renaming it touches the whole server and helps no one
until a move happens.

Error names, so that moving changes nothing (FR-042):

| Neutral | Today's codes |
|---|---|
| cancelled | Google's `canceled`, `popup-closed-by-user`, `cancelled-popup-request` |
| addressHeld | `provider-already-linked` at sign-in ([part 11](#11-what-the-real-project-showed-2027-01-02)) |
| popupBlocked | `popup-blocked` |
| offline | `network-request-failed` |
| wrongCredentials | `invalid-credential`, `invalid-login-credentials`, `wrong-password`, and `user-not-found` at sign-in |
| invalidEmail, weakPassword, emailInUse, tooManyRequests | the codes of the same name |
| disabled | `user-disabled`; the reset counts it as sent, sign-in has its own text, and a stored sign-in counts as ended |
| ended | `user-token-expired`, `invalid-user-token`, and `user-not-found` for a stored sign-in. The reset counts `user-not-found` as sent |
| needsPassword | `account-exists-with-different-credential` |
| otherAccount | `user-mismatch` |
| unavailable | Google's other errors, no Google services or account |
| unknown | the rest; the raw code goes to the debug log only |

Two rare messages on the phone change with this table, and both are better. `invalid-login-credentials`
now reads as a wrong password everywhere, also when closing an account. A token refused with
`user-not-found` gets the general message, since no password was typed. On the web, a failure of the
browser's storage during a request now reads as a lost connection and is tried again, instead of the general message.

## 7. Sign-in identities without an account

A person may register and never finish, which leaves an email in Firebase only. This exists today
too. Deleting it from the app was rejected: if the answer to "Create account" was lost, or another
device created the account, the app would delete a real person's sign-in, and that email could
never register again. A safe deletion needs a server path with a lock, and a cleaning job needs
listing all identities. Neither is worth its risk now. The privacy policy says it, and staff remove
one on request, after looking that no account exists. Someone who mistyped an email just registers the right one.

The opposite also exists: a row in `users` whose identity was removed by hand. The same email then
gets a new ID, and registration answers `409` without a session. The apps show "this email belongs to an
account that this sign-in cannot open" with the support address. Nothing is joined by email.

## 8. Price

Plain Firebase sign-in has no listed price or user limit; the 50,000 limit belongs to the upgraded
Identity Platform ([pricing](https://firebase.google.com/pricing), [docs](https://firebase.google.com/docs/auth)).
On the free plan: 1,000 confirmation and 150 reset messages a day, as the review of 2027-01-02 read it.
Enough for the trial. The limit is for the whole project, so someone who registers by script could use it up for
everyone. The app then says to use Google or come back tomorrow, and a move to the paid plan is the answer if it happens.

## 9. Supabase, compared 2027-01-02

25 dollars a month for a project that does not pause; its own email sender; no match found for
Firebase's time of last revocation. Better: confirmed email by default, a choice of region. Firebase
stays for push in every case. Look again if plain Firebase gets a price per user, or if data in the
United States becomes a legal problem.

## 10. What the emulator showed, 2027-01-02

Firebase CLI 15.28.2, invented accounts, calls straight to the sign-in API. The real project is in [part 11](#11-what-the-real-project-showed-2027-01-02).

| Case | Result |
|---|---|
| Password not confirmed, then Google with the same email | Same ID. The password is removed and the time of the last ended sign-ins moves |
| Password confirmed, then Google, Gmail or another domain | Same ID, both ways work, older sign-ins stay |
| Google, then register with a password | `EMAIL_EXISTS`; nothing changes |
| Password reset of a Google-only account | Same ID. Only the password is connected until the next Google sign-in, which connects Google again |
| Password reset of an email never confirmed | It becomes confirmed |
| Mixed case in the address | Same ID; stored in small letters |
| A used confirmation link | Refused |
| Someone registers a stranger's email, connects their own Google, then the owner enters with Google | Same ID; the other person's password and Google are replaced. Their older sign-in is refused only if `auth_time` is compared, hence the third check |
| The same, but the owner resets the password | The other person's Google then opens a different, new identity |
| The same, but the owner opens the confirmation link | The other person's Google is refused by its email; their password works (the "left over" of part 1) |

The emulator differs from the real service in several places, so the next part decides.

## 11. What the real project showed, 2027-01-02

`halaqaty-test`, two throwaway Gmail accounts of Karim (A owns the address, B is another person), through the pop-up in his browser on a computer. Everything the test made was deleted.

| Case | Result |
|---|---|
| A refreshed sign-in | Keeps its `auth_time`, so the third check of part 1 works |
| Password not confirmed, then Google A | Same ID. The password is removed, and the time of the last ended sign-ins moves |
| Password confirmed, then Google A | Same ID, both ways work, older sign-ins stay |
| Google A, then register with a password | `email-already-in-use` |
| Reset of a Google-only account | Same ID. Google stays and the password is added (the emulator removes Google) |
| B registers A's address, not confirmed, and connects their own Google | Google A is **refused** with `provider-already-linked`. Our server refuses every sign-in of B: not confirmed |
| The same, then A resets the password | B's Google is removed and their older sign-in ends. B's Google then opens a new, separate identity. Google A reaches the address's identity, with the password connected |
| Confirming A with B in the pop-up | `user-mismatch`, but Firebase **makes an identity for B** |
| Two confirmation messages within seconds | The second is refused with `too-many-requests`. The first link worked |

**Decisions from it**

- `provider-already-linked` at sign-in gets its own message: this address needs "Forgot password" first, then Google works. Karim approved it on 2027-01-02, and the sample has it: «هذا البريد مربوط بحساب Google آخر. اضغط «نسيت كلمة المرور؟» أولًا، ثم ادخل بحساب Google.» / "This email is connected to another Google account. Use "Forgot password?" first, then sign in with Google." Our apps never connect Google to an unconfirmed address, so only someone calling Firebase directly causes it.
- A wrong choice while closing leaves an identity without an account, like an unfinished registration (part 7). It opens nothing. The claim of part 3 that it creates nothing was wrong; the app does not delete it.

**Not tried:** entering with the new password itself after the last reset (it was mistyped in the test; the record shows the password connected); an address outside Gmail; an older confirmation link; Safari and phone browsers; the chooser on Android. They are checked with the work they belong to (T016, T017, T035).
