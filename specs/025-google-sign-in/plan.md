# Implementation Plan: Google Sign-In and Confirmed Email

**Branch**: `025-google-sign-in` | **Date**: 2027-01-02 | **Spec**: [spec.md](spec.md)
**Status**: Approved by Karim, 2027-01-02

## Summary

First, every use of Firebase sign-in moves behind one boundary in each app, with no change in
behaviour. Then the server can sign a person out everywhere and answers the new cases. Then
both apps get Google, the confirmation screen, and closing without a password. Then the server starts to refuse unconfirmed emails. Last, leaving
Firebase is rehearsed once with invented accounts. Choices are in [research.md](research.md).

## Technical Context

**Language/Version**: Go 1.27; Flutter 3.47.4; TypeScript and React as in `frontend/package.json`
**Primary Dependencies**: existing ones, and `google_sign_in` 7 on the phone. Nothing new on the web or the server
**Storage**: PostgreSQL 18; no migration ([data-model.md](data-model.md))
**Testing**: Go unit, contract, integration; Flutter unit, widget, `integration_test/`, visual; Vitest; the Firebase Auth emulator
**Target Platform**: Android and the web. iPhone keeps email and password until its own release
**Performance Goals**: the server adds one call to Firebase when a session is stored; nothing on other requests
**Constraints**: plain Firebase, not Identity Platform; no SMS
**Scale/Scope**: about 30 phone files and 5 web files move behind the boundary; three new screens in each app

## Constitution Check

| Gate | Before design | After design |
|---|---|---|
| I. Approved spec before code | Pass | Pass: approved 2027-01-02 |
| II. Mission, no dark patterns | Pass | Pass: the email is shown before anything is created |
| III. Stack: Firebase for identity only | Pass | Pass: no passwords on our server |
| IV. Roles from PostgreSQL | Pass | Pass: untouched |
| VI. Tests first, 80% Go coverage | Required | In [tasks.md](tasks.md) |
| VII. YAGNI | Required | Pass: one interface because a second provider is a real option; no second implementation, no registry, no switch |
| No phone-only accounts | Pass | Pass |
| ADR for the decision | Required | ADR-049 (T002) |
| Contract before endpoint | Required | [proposal](contracts/auth.md), T005 first |

## Design: boundary

One small neutral interface for each app. The phone's, in `mobile/lib/core/identity/identity_provider.dart`:

- `ready`, `changes`: the first answer after start, and sign-in changes, as both apps listen today
- `current`: the ID today; email, confirmed or not, and connected ways come with Google; or nobody
- `token({fresh})`: the bearer for our API
- `signInWithPassword`, `registerWithPassword`, `signInWithGoogle`, `connectGoogle`, `forgetPendingGoogle`
- `sendConfirmation(language)`, `reload`, `sendPasswordReset(email, language)`
- `confirmWithPassword`, `confirmWithGoogle`: a fresh sign-in of the same identity
- `signOut`: ends the sign-in here; clearing Google's choice is a separate best effort inside it
- `IdentityFailure` with a neutral kind, by the table in [research 6](research.md#6-the-boundary)

A Google credential that waits for a password stays inside the boundary, with the email it is for.
It is used only for that email, and dropped on leaving, on any other sign-in, and after one use.

`firebase_identity.dart` is the only file that imports `firebase_auth` and `google_sign_in`. Features
read `identityProvider`; the many places that only need a token use one shared helper instead of
repeating the lookup. Tests use one fake in place of today's separate Firebase fakes. `firebase_core`
stays in `main.dart`, and `firebase_messaging` stays with notifications.

The web has the same names in `frontend/src/auth/identity.ts`, which takes over `lib/firebase.ts`.

The checks of FR-041 cover imports and provider error codes. ESLint: one combined `no-restricted-imports` list, since a second
block would silently replace the LiveKit rule of ADR-015, and a rule for dynamic `import()`. A Dart test reads `lib/`, where
`FirebaseException` stays allowed for the two push messaging controllers, the push token part of `auth_controller.dart`, and `main.dart` only. And a Go test beside the existing boundary tests in `backend/tests/contract/`.

## Design: server

- `DecodedToken` and `AuthPrincipal` gain `EmailVerified`, read in `firebase_verifier.go`. Missing means false. `Claims` goes, since nothing uses it.
- `VerifyAndCheckRevoked` already reads the Firebase user. It also returns whether the way used is still connected and whether the Google email matches (FR-022). It refuses nothing new by itself, because the deletion of a closed account uses it too.
- The same three paths refuse, with `401` and before anything is written, a sign-in whose `auth_time` is before `TokensValidAfter`. Today only `IssuedAt` is compared, and a refreshed token has a new one ([research 10](research.md#10-what-the-emulator-showed-2027-01-02)).
- `Register`, `CreateSession` and `Reactivate` refuse those two, and an unconfirmed email with `ERR_EMAIL_NOT_VERIFIED`, after the request is read and before any lookup, in one shared helper.
- "No row" in `lockAccountForSignIn` gets its own error that **wraps** `ErrAccountDeleted`, so that the closed-account deletion and reactivation, which share it, keep their `401`. Only `CreateSession` turns it into `404 ERR_ACCOUNT_NOT_REGISTERED`, after the check of closed emails.
- After a session is stored, a second read of the revocation time. If the sign-in is older, the session is revoked: `401`. If Firebase cannot answer, it is revoked too: `503`. A restore is already stored by then, so the apps go on with a normal session request after that answer.
- `LogoutAll`, behind `Require`: a one-method interface `RevokeRefreshTokens(ctx, uid)` on the existing Firebase client, then one transaction that locks the identity and the account, revokes all sessions and deletes all push tokens. It runs with `context.WithoutCancel` and a time limit, and tries the transaction again a few times. `204` only after both.
- `hub.go` checks the session before a command, as it does before a delivery (FR-034).
- Registration and session start are limited by address only, as today: no user is known yet.
- Tests first, with each step failing, and a sign-in racing with it.

## Design: both apps

| Screen | Content |
|---|---|
| Welcome and sign-in | "المتابعة بحساب Google" as the large button, by Google's rules for its look; under it "الدخول بالبريد وكلمة المرور", which opens today's form with the reset; the notice about the email and the legal links |
| Confirm your email | The email, "أكدتُ بريدي", "إعادة الإرسال" with a one-minute wait, "استخدام بريد آخر", the spam hint, the advice about the newest message |
| Password to connect | The email, the password, "نسيت كلمة المرور؟", "استخدام حساب آخر" |
| Create account | The email, "هذا الحساب لمن سيستخدم التطبيق بنفسه", the name (from Google or empty), language, both notices, the legal links, "إنشاء الحساب", "استخدام حساب آخر" |
| Close account, last step | The heading "تأكيد هويتك", then the password or "المتابعة بحساب Google", by the connected ways |
| Profile | "تسجيل الخروج من كل الأجهزة", with a confirmation that says this device is included, and what to do about a lost phone |

- The name leaves the registration form, because both ways now meet in "Create account".
- Three new states: not confirmed, password needed, no account. They are separate from the existing held ones, with their own routes: the router sends those away from the legal pages, and these must allow them. The states, and the ID each one holds, are in [data-model.md](data-model.md).
- **Restart**: while registration is unfinished, the ID of the identity is kept on the device. On start, the same ID without a session asks the server again and opens the right step. Without that note, the app shows the visitor pages and leaves the Firebase sign-in alone, as today, since another tab may be restoring a closed account. "Password to connect" is not kept: it starts again at sign-in.
- The confirmation screen reloads the identity on return to the app, then asks for a fresh token, since the old one still says "not confirmed".
- The app never deletes an identity ([research 7](research.md#7-sign-in-identities-without-an-account)). "Use another account" signs out here and clears Google's choice.
- **Invitation**: the web carries `from` through the new states and back; `guards.tsx` drops it today.
- On the web, the message about the browser's Google account appears after signing out, for people with Google connected.
- **Closing**: the Google press only confirms who the person is. A separate last button closes or deletes, so that "المتابعة بحساب Google" never deletes an account by itself.
- Errors on these screens stay beside what caused them, not in a message that disappears.
- Look and words: a sample page with every screen and every state of FR-008, Arabic and English, phone and web, is approved by Karim before the screens are built (T004).

## Security

This is sign-in code. The constitution asks for Karim's own deep review, or an independent review
that he names in its place, for pull requests 1 to 4. He chose the independent attack review on 2027-01-02 (Q3): every role at 90% or more, and no must-fix point open. The review must answer: can an unconfirmed email open anything,
can any order of steps give one person another's account, can a lost phone or a sign-in at the same moment come back after signing
out everywhere, does any message reveal an account, and is any token or email logged.

## Test accounts

Registration makes unconfirmed accounts, which the server will refuse. Confirm them in
`frontend/tool/seed.mjs` and the emulator runs through the emulator's own interface. On the real project,
`mobile/integration_test/helpers/disposable_accounts.dart` and `account_deletion_live_test.dart` run **on the phone**, where
no service key may ever be: a step on the computer confirms them, only for the IDs that the run made.
`backend/tests/load/` writes to the database and needs nothing. The store reviewers' account is email and password, confirmed beforehand.

## Rollout

The specification and the decisions (T001 to T005) are the first pull request, without code. Then:

1. **Boundary** (T006 to T011), after the secure storage change ([PR 150](https://github.com/KarimMFadel/halaqaty/pull/150)) is merged, since both touch `auth_controller.dart`. Nobody sees a difference.
2. **Server additions** (T012 to T015): signing out everywhere, the `404`, the safer checks. The present apps keep working.
3. **Both apps** (T016 to T028). Each part works with and without the refusal.
4. **Refusal of unconfirmed emails**, with the test accounts (T029, T030). Small, and the last switch. Nothing is released to people before it.
5. **Release parts** (T032 to T036).

The privacy text (T031) has its own, since it waits for the lawyer. T038 is a request to Google, without code.

The exit rehearsal (T037) has its own, and must be done before the public launch.

Going back: the server alone can go back to before step 4. Going back to apps without Google means that people
with only Google cannot enter or close their account until they set a password with "Forgot password", if T003
proves that it works. After the trial starts, repair forward instead.

## Complexity Tracking

| Extra | Why | Simpler option rejected because |
|---|---|---|
| A boundary with one implementation | Karim wants to be able to leave Firebase, and about 30 files use it directly | Leaving it as it is makes every new screen a cost of moving |
| A new library on the phone | Google sign-in on Android needs it | The web page in a browser tab is not what Firebase documents for Google on Android |
