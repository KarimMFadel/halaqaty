# Implementation Plan: Google Sign-In and Confirmed Email

**Branch**: `025-google-sign-in` | **Date**: 2027-01-02 | **Spec**: [spec.md](spec.md)
**Status**: Draft, waiting for Karim's approval. No code before it.

## Summary

First, every use of Firebase sign-in moves behind one boundary in each app, with no change in
behaviour. Then the server refuses unconfirmed emails and can sign a person out everywhere. Then
both apps get Google, the confirmation screen, and closing without a password. Last, leaving
Firebase is rehearsed once with invented accounts. Choices are in [research.md](research.md).

## Technical Context

**Language/Version**: Go 1.27; Flutter 3.47.4; TypeScript and React as in `frontend/package.json`
**Primary Dependencies**: existing ones, and `google_sign_in` 7 on the phone. Nothing new on the web or the server
**Storage**: PostgreSQL 18; no migration ([data-model.md](data-model.md))
**Testing**: Go unit, contract, integration; Flutter unit, widget, `integration_test/`, visual; Vitest; the Firebase Auth emulator
**Target Platform**: Android and the web. iPhone keeps email and password until its own release
**Performance Goals**: none new; the server adds no call to Firebase at sign-in
**Constraints**: plain Firebase, not Identity Platform; no SMS
**Scale/Scope**: about 30 phone files and 5 web files move behind the boundary; two new screens in each app

## Constitution Check

| Gate | Before design | After design |
|---|---|---|
| I. Approved spec before code | Waiting | Waiting: T001 |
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

- `current`: ID, email, confirmed or not, connected ways; or nobody
- `token({fresh})`: the bearer for our API
- `signInWithPassword`, `registerWithPassword`, `signInWithGoogle`, `connectGoogle`
- `sendConfirmation`, `reload`, `sendPasswordReset`
- `confirmWithPassword`, `confirmWithGoogle`: a fresh sign-in of the same identity
- `deleteUnused`, `signOut`
- `IdentityFailure` with a neutral kind: cancelled, offline, wrong credentials, email in use, needs password to connect, other account, too many requests, ended, unavailable, unknown

`firebase_identity.dart` is the only file that imports `firebase_auth` and `google_sign_in`. Features
read `identityProvider`; the many places that only need a token use one shared helper instead of
repeating the lookup. Tests use one fake in place of today's separate Firebase fakes. `firebase_core`
stays in `main.dart`, and `firebase_messaging` stays with notifications.

The web has the same names in `frontend/src/auth/identity.ts`, which takes over `lib/firebase.ts`.

The checks of FR-041: an ESLint `no-restricted-imports` rule, a Dart test that reads the imports of
`lib/`, and a Go test beside the existing boundary tests in `backend/tests/contract/`.

## Design: server

- `DecodedToken` and `AuthPrincipal` gain `EmailVerified`, read in `firebase_verifier.go`. Missing means false. `Claims` goes, since nothing uses it.
- `Register`, `CreateSession` and `Reactivate` refuse with `ERR_EMAIL_NOT_VERIFIED` before any lookup, in one shared helper.
- `StartSession` already separates "no row" from "gone" in `lockAccountForSignIn` and `mayStart`. "No row" gets its own error, after the check of closed emails, and becomes `404 ERR_ACCOUNT_NOT_REGISTERED`. Everything else keeps its answer. Registration uses the same path, and never sees it because it made the row.
- `LogoutAll`: a one-method interface `RevokeRefreshTokens(ctx, uid)` on the existing Firebase client, then one transaction that locks the account, revokes all sessions and deletes all push tokens. It answers `204` only after both.
- Tests first, with the revocation failing, the transaction failing, and a sign-in racing with it.

## Design: both apps

| Screen | Content |
|---|---|
| Sign-in (welcome, sign-in and register lead here) | "المتابعة بحساب Google" as the large button with Google's own mark; under it "الدخول بالبريد وكلمة المرور", which opens today's form with the reset |
| Confirm your email | The email, "أكدتُ بريدي", "إعادة الإرسال" with a one-minute wait, "استخدام بريد آخر", the spam hint |
| Create account | The email, the name (from Google or empty), language, the legal links, "إنشاء الحساب", "استخدام حساب آخر" |
| Close account, last step | Password or "التأكيد بحساب Google", by the connected ways |
| Profile | "تسجيل الخروج من كل الأجهزة", with a confirmation that says this device is included |

- The name leaves the registration form, because both ways now meet in "Create account". So an interrupted registration needs no stored state: signing in again leads to the step that is missing.
- The state machine is the one in [data-model.md](data-model.md): two new held states beside the existing restore and staff-closed ones, in `AuthController` and `store.ts`. The router treats them like those, and keeps the waiting invitation.
- The confirmation screen reloads the identity on return to the app, then asks for a fresh token, since the old one still says "not confirmed".
- `deleteUnused` runs only when the identity was made in this visit, or the server just answered `ERR_ACCOUNT_NOT_REGISTERED`. Never after `ERR_EMAIL_NOT_VERIFIED` alone, and never on a doubt.
- After "Use another account" or a sign-out on the phone, Google's remembered choice is cleared.
- On the web, the message about the browser's Google account appears after signing out, for people with Google connected.
- Look: a sample page for the five screens, Arabic and English, phone and web, is approved by Karim before they are built (T004).

## Security

This is sign-in code. The constitution asks for Karim's own deep review, or an independent review
that he names in its place (T034). The review must answer: can an unconfirmed email open anything,
can any order of steps give one person another's account, can a lost phone come back after signing
out everywhere, does any message reveal an account, and is any token or email logged.

## Test accounts

`accounts:signUp` makes unconfirmed accounts, which the server will refuse. The helpers
`mobile/integration_test/helpers/disposable_accounts.dart`, `frontend/tool/seed.mjs`,
`backend/tests/load/` and the four schedule and attendance tests must confirm them: through the
emulator's own interface locally, and through the Admin SDK on the real project, only for accounts
the run itself made. The store reviewers' account is email and password, confirmed beforehand.

## Rollout

Four pull requests:

1. **Boundary** (T006 to T011), after the secure storage change ([PR 150](https://github.com/KarimMFadel/halaqaty/pull/150)) is merged, since both touch `auth_controller.dart`. Nobody sees a difference.
2. **Server and test accounts** (T012 to T017). The apps on `main` cannot register new people until the third one, so the two are merged together.
3. **Both apps** (T018 to T035).
4. **Exit rehearsal** (T036, T037). It blocks nothing but the public launch.

Going back: release the earlier apps and server together. No data changes, and confirmed accounts keep working.

## Complexity Tracking

| Extra | Why | Simpler option rejected because |
|---|---|---|
| A boundary with one implementation | Karim wants to be able to leave Firebase, and about 30 files use it directly | Leaving it as it is makes every new screen a cost of moving |
| A new library on the phone | Google sign-in on Android needs it | The web page in a browser tab is not what Firebase documents for Google on Android |
