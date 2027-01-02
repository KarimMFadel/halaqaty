# Quickstart: Google Sign-In and Confirmed Email

## Karim's steps in the consoles

Claude does not change the Firebase project or make keys.

1. Done for `halaqaty-test` on 2027-01-02: the plain version, free plan. Do not press "Upgrade to enable".
2. Same page, "User account linking": "Link accounts that use the same email" is chosen.
3. Sign-in method: enable Google, with the support email, and disable Phone, which we do not use.
4. Templates: the app's name, and the confirmation and reset messages in Arabic and English. Firebase may not allow editing the body of the confirmation message; T003 checks it, and its standard text is used then.
5. Authorized domains: the web app's domain, when it exists. User actions: email enumeration protection is on.
6. Google Cloud, consent screen: name, and publishing status "In production". The privacy link is added with T038, before the public launch. We ask for the email and basic profile only, which need no review. Until Google verifies our name, people see our web address in place of "Halaqaty". That needs our own domain, a published home page and privacy policy (T038).
7. Make the release key with the command in the guide of T032, keep it and its password outside the repository with a second copy. Losing it may stop updates.
8. Project settings, Android app: add the SHA-1 and SHA-256 of the debug key, the release key, and later Play's key. Download the new `google-services.json`.

## Checks

Against the emulator (`frontend/tool/backend.sh up`), with invented accounts:

1. Google, new: email shown, name filled, nothing in `users` before "Create account".
2. "Use another account": nothing on our server, and the chooser shows again. Close the app on "Confirm your email" and on "Create account" and open it: the same step. On "Password to connect": the sign-in screen.
3. Password, new: the server refuses register, sessions and reactivation with `ERR_EMAIL_NOT_VERIFIED`. Open the link, return: it goes on.
4. The four orders in [research 1](research.md#1-what-firebase-does-with-the-same-email): one row in `users` each time.
5. Close, restore and delete a Google-only account on both apps; choose another Google account in the confirmation.
6. Two devices: sign out everywhere; the second gets `401` and cannot open a new session with its old sign-in.
7. Stop the emulator, sign out everywhere: `503`. Start it, repeat: `204`.
8. An invitation link on the web, by both ways.
9. Register a Gmail address with a password and keep that sign-in. Continue with Google as the owner. The kept sign-in cannot open a session, before or after refreshing it.
10. Two tabs with two people: each step acts for the email it shows, or starts again.

With the real project, on a phone, with Karim's agreement and a throwaway Google account: 1, 3 (the
Arabic message, and whether it lands in spam), 5, signing out and the chooser, a build signed with
the release key, and a supervised account of a 13-year-old if one is available.
