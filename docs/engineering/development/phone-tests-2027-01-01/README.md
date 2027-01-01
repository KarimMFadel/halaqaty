# Tests on real phones, 2027-01-01

Two phones on USB against a disposable local backend: its own PostgreSQL, LiveKit and RustFS, and
synthetic Firebase accounts, except for the password reset, which used a real mailbox.

| | |
|---|---|
| A52 | Samsung SM-A525F, Android 14, 64-bit |
| J7 | Samsung SM-J730F, Android 9, 32-bit |
| App | Profile build of `0ac03163`; after the crash below, the same with `livekit_client` 2.16.0 |
| Server | `0ac03163`, then `0bead6ac` from about 16:30 |

**Who did it.** "Karim" means Karim pressed by hand. "Script" means a script pressed over the cable and
the screen, the phone's log or the server was read afterwards. No second person listened to the sound
in these tests: "microphone open" means that the phone reported it was recording.

Merged after this build and so **not tried on a phone**: the refused sign-in message and saved
addresses (PR 152), the new schedule form (PR 153), pinning for staff only and the unread label
(PR 154), and the new Home (PR 156).

## Results

| Test | Phones | By | Result |
|---|---|---|---|
| Terms of use (F-001): refused without the tick, still there after a restart, not asked again once accepted | J7, and A52 by Karim | Script, Karim | Passed, Arabic |
| Blocking (F-004): group messages hidden, direct messages refused on both sides, unblocking | Both | Script | Passed, Arabic |
| Reports (F-022): report a message, notice without names, refusal to close on a first ordinary breach, warning with its end date, closure after a repeat, leaving the live room within 25 seconds, the closed person's page, reversal and signing in again | Both | Script | Passed, Arabic |
| Serious closure of a circle owner, then a supervisor takes the archived circle over (F-022, F-001) | Both | Script | Passed, Arabic |
| Start appears by itself at the start time (F-006): absent at 14:47:55, there in the reading begun at 14:47:59 for 14:48 | A52 | Script | Passed |
| Schedules in English, left to right (F-006 T067): weekly on two days, one-off session, calendar, attendance corrected with a note | A52, student on J7 | Script | Passed, with one circle and as the teacher |
| A person creates a weekly schedule (F-006 SC-001, limit two minutes) | A52 | Karim | Passed: 60 seconds, 81 with one change |
| Next assignment (F-021): set after the grade, the rest suggested after a partial recitation, used from the next session, seen by the student under the grade and in My progress | Both | Script | Passed, Arabic. See what is left below |
| Sharing the follow-up report to WhatsApp (F-011 T027), Arabic and English | A52 | Karim | Passed: both received pictures read, "very clear" (900 x 1352) |
| Password reset, then the restore screen after a real sign-in with the new password, restoring, and the terms page (F-001 T163) | A52 | Karim | Passed. The waiting-for-deletion state was set in the test database, not by a request in the app |
| The reset email | A52 | Karim | Arabic, like the app. It arrived **in spam** and shows the test project's name and a `firebaseapp.com` link |
| Connection paused for 74 seconds with the microphone open | J7 | Script | The same connection resumed, so the microphone stayed as it was (FR-019) |
| Connection lost for 74 seconds, microphone closed | J7 | Script | Entered again by itself 3 seconds after the link; microphone closed |
| Connection lost for 78 seconds, microphone open, phone unlocked (OQ-052) | A52 | Script | Passed: entered again by itself 16 seconds after the link, microphone closed |
| Connection lost for 83 seconds, microphone open, phone locked (OQ-052) | J7 | Script | First half only: it did not enter again while locked. **Entering after the unlock was not seen** |

![Ten pages from these tests](pictures.png)

## The lock-screen notification (F-020 T067)

The steps are those of the [quickstart](../../../../specs/020-live-circle-room/quickstart.md). T067 stays open.

| Step | J7, Android 9 | A52, Android 14 |
|---|---|---|
| 1 Shows on the lock screen | Karim: yes | Karim: yes |
| 2 Open from it: unlock, session page, microphone | Karim: yes, recording began at once | Karim: yes |
| 2 Lock again, then close from it | Not tried | Not tried |
| 3 Cancelling the unlock changes nothing | Karim: yes | Karim: yes |
| 4 Returning from the recent apps repeats nothing | Not tried | Script: yes, twice |
| 4 Swiping it away | Not tried | Not tried |
| 5 Ten minutes locked with the microphone open; the turn changes | About 9 minutes, recording in every 30-second reading; the text changed to "your turn is now" and the microphone stayed open | About 7 minutes |
| 7 The "your turn" push beside it | Seen in the phone's notification list | Not tried |
| 6, 7 (the rest), 9, 10, 11 | Not tried | Not tried |
| 8 During calls | Not repeated: Karim wants no more call tests | |

A second phone hearing the voice was not checked in steps 2 and 5.

## Faults

| Fault | State |
|---|---|
| **The app closed by itself on the 32-bit J7 each time a live session opened.** Crash in LiveKit's native library 0.16.0 | Fixed in PR 148 (`livekit_client` 2.16.0); the J7 entered the same room afterwards |
| A refused sign-in returned to the form without a message, on an account that Firebase knows and the server does not | Fixed in PR 152 |
| A student saw the pin button in the group chat, which then refused them | Fixed in PR 154 |
| "1 unread notifications" in English | Fixed in PR 154 |
| The notification shows a headphones sign instead of the app's logo (Karim) | Being fixed on `fix/notification-app-icon` |
| Without internet, sign-in says "Unable to safely clear the previous device notification token" | Open |
| After the update, the A52's first start said "Could not finish signing out on this device", left from an old deleted test account. A new sign-in worked | Open |
| After a closure, a circle page said that the sessions could not be loaded until the app was restarted | Open |
| A one-off planned session never shows Start in the calendar; only recurring ones do | Open: confirm whether it is meant |
| Ending a session through the API answered `ERR_CONFLICT` once | Open: cause not checked |

## Not tested, and why

The phones were not available at the end: the A52 was unplugged and the J7 was locked, and nobody goes
around a phone's lock.

- The J7 entering the session again after the unlock, and closing the microphone from the notification.
- Lock-screen steps marked "not tried" above. Steps 7, 9 and 10 change phone settings, so they need Karim's yes first.
- The page that asks for an update (PR 145), and everything merged after this build.
- F-021: leaving the step with "Not now", a round without grades, the map and statistics before and after, removing and adding the student, and English, dark mode and large text.
- F-006: a person timing a one-off session, and English with two circles or as a supervisor.
- F-022 in English.
- Reminders (F-006 T066), and a 10 to 15 minute session with chat, a removed member and Wi-Fi switched to mobile data. These wait for the real server.
