# Research: Google Sign-In and Confirmed Email

Checked 2027-01-02. "Try" means the documents are silent and T003 must prove it before building.

## 1. What Firebase does with the same email

Default setting: "Link accounts that use the same email" ([users](https://firebase.google.com/docs/auth/users)).

| Before | Then Google | Documented | Consequence |
|---|---|---|---|
| Password, not confirmed, Gmail | trusted over untrusted | Google **overwrites** the password | Safe only because the server never gave that identity an account (FR-010). Same ID or a new one: try |
| Password, confirmed, Gmail | both trusted | Links | Password still works: try |
| Password, other domain | Google is trusted for `@gmail.com` only; the web page says Google-hosted addresses never raise the error | `account-exists-with-different-credential`, or a link | Handle both: sign in with the password, then link. Try, also with a Workspace address if one is available |
| Google, then register with a password | | `email-already-in-use` expected | Point to Google or the reset. Try whether the reset adds a password |

Firebase also documents a known problem with linking in some projects. If linking fails after the
password is right, the app opens the account with the password and says that Google could not be
connected.

**Decision**: confirm the email before our server creates or opens an account. It is the one rule
that makes every row safe, and it does not depend on undocumented behaviour.

**Left over**: someone registers a stranger's email, and the stranger opens the confirmation link
without having asked. The maker of the account then knows its password. The message says to ignore
it, and a password reset by the owner ends the access. Every email sign-up has this limit.

## 2. Google on the phone

**Decision**: `google_sign_in` 7 with Firebase's Google credential, as Firebase documents for
Flutter. It is one new library.

- It needs the SHA fingerprints of every key that signs a build people install: debug, our release key, and Play's own key later. The release build still uses the debug key (`mobile/android/app/build.gradle.kts`).
- A wrong fingerprint may be reported as "cancelled". FR-007 hides cancellations, so a build set up wrongly would look silent. In debug and profile builds the app logs the code, and T033 tries a build signed with the release key.
- `authenticate()` shows the chooser. Sign-out calls the library's `signOut()`. Whether the chooser always shows after that: try.
- Without Google services: expected to fail. The message leads to email and password.

## 3. Google on the web

**Decision**: Firebase's pop-up, with `prompt: 'select_account'`, and the resolver passed at the
press, so that other pages load no Google script (today's rule in `frontend/src/lib/firebase.ts`).

- Redirect rejected: needs Firebase's pages on our own domain for browsers that block third-party storage.
- The content policy in `frontend/README.md` must allow `https://apis.google.com` in `script-src` and the sign-in domain in `frame-src`; `Cross-Origin-Opener-Policy` must not cut the pop-up off. The exact list comes from a run under the real policy (T032).
- Loading the resolver at the press may make some browsers block the pop-up. If T003 shows this, load it when the sign-in page opens, never elsewhere.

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

Keeping the current device signed in was rejected: Firebase ends all sign-ins of the account at once.

## 6. The boundary

| Place | Today | After |
|---|---|---|
| Phone | `FirebaseAuth` or its provider in about 30 files of `lib/`, 26 test files | `core/identity/identity_provider.dart` (neutral) and `core/identity/firebase_identity.dart` |
| Web | `firebase/auth` in 5 files | `src/auth/identity.ts` |
| Server | Interfaces exist; `firebase_verifier.go`, `account_erasure_worker.go` and `main.go` use the library | The same files; `DecodedToken` gains `EmailVerified`, and callers stop passing raw claims |

The column `firebase_uid` keeps its name. Renaming it touches the whole server and helps no one
until a move happens.

## 7. Sign-in identities without an account

A person may register and never return, which leaves an email in Firebase only. FR-006 covers
people who leave through the app. The rest exist today too. A cleaning job needs listing all
identities of the project, and a mistake there deletes real people, so it is not in this feature.
The privacy policy says it, and the person can write to us.

## 8. Price

Plain Firebase sign-in has no listed price or user limit; the 50,000 limit belongs to the upgraded
Identity Platform ([pricing](https://firebase.google.com/pricing), [docs](https://firebase.google.com/docs/auth)).
On the free plan: 1,000 confirmation and 150 reset messages a day, as the review of 2027-01-02 read it.
Enough for the trial.

## 9. Supabase, compared 2027-01-02

25 dollars a month for a project that does not pause; its own email sender; no match found for
Firebase's time of last revocation. Better: confirmed email by default, a choice of region. Firebase
stays for push in every case. Look again if plain Firebase gets a price per user, or if data in the
United States becomes a legal problem.
