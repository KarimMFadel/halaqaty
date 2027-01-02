# ADR-049: Google Sign-In, Confirmed Email, and the Identity Boundary

**Status:** Accepted; the boundary is built, the rest is not
**Date:** 2027-01-02
**Decider:** Karim (product owner)
**Decision reference:** OQ-081, [F-025](../../../../specs/025-google-sign-in/spec.md)
**Extends:** [ADR-009](ADR-009-firebase-device-sessions.md)

## Context

Email and password is the only way in, and nobody confirms the email. People forget passwords, and someone can open an account with another person's email. Firebase sign-in is used directly in about 30 files of the phone app and 5 of the web app, so leaving Firebase would touch all of them.

## Decision

1. **Google first, email and password second**, on Android and the web. No SMS, no Facebook. iPhone keeps email and password until its own release, which also needs Sign in with Apple.
2. **Plain Firebase Authentication stays**, not upgraded to Identity Platform. The server still never sees a password.
3. **The server requires a confirmed email** to create, open or restore an account. It reads this from the verified token. Deleting a closed account never requires it.
4. **An old or foreign sign-in is refused** in the same places: one made before Firebase last ended the account's sign-ins, one by a way that is no longer connected, and a Google account whose email is not the identity's email.
5. **One boundary in each app** holds the provider's sign-in library and its error codes. Automated checks fail when another file uses them. There is one implementation: no registry, no switch. Push messaging is outside.
6. **Signing out everywhere** ends the Firebase sign-ins first, then all sessions and push tokens in one transaction. It reports success only after both, and is safe to repeat. Right after that, the person is taken out of any live room. Known limit: the room knows people, not devices, so once the person signs in again, someone who copied a media credential out of the lost phone could use it until it expires, at most an hour (ADR-024).
7. **The apps never delete a sign-in identity**, since they cannot be sure that no account was made with it.

## Consequences

- No new table or column. One new library, on the phone. One more call to Firebase when a session is stored.
- Firebase processes sign-in data in the United States and may keep deleted data for up to 180 days. The privacy policy must say so.
- Registrations that were never finished stay in Firebase until the person asks.
- Someone who opens a confirmation link they did not ask for confirms another person's registration. The message says to ignore it, and a password reset ends the other person's access.

## When to look at Supabase again

If plain Firebase gets a price per user, or if data in the United States becomes a legal problem. Before the public launch, a move is rehearsed once with invented accounts (F-025 T037) and the result is written here.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Google only, no passwords | People of 13 and 14 in Egypt cannot manage their own Google Account, and some phones have no Google services |
| Phone number with SMS | Costs money for each message; numbers change hands, and siblings share one |
| Supabase now | 25 dollars a month for a project that does not pause, its own email sender, and Firebase would stay for push anyway |
| Our own sign-in server | Memory, updates and passwords become our work |
| Confirming the email later, inside the app | The owner of the email could land in an account that someone else opened |
