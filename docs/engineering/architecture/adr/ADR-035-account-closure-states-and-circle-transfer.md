# ADR-035: Account Closure States and Circle Ownership Transfer

**Status:** Accepted by Karim on 2026-12-20, with the constitution change (1.5.0). The schema is built (migration `000030`); the behavior is not.
**Date:** 2026-12-20
**Amends:** ADR-024, ADR-027, ADR-011, ADR-021, ADR-029, and one frozen rule in the constitution
**Amended:** 2026-12-24 by [ADR-045](ADR-045-account-moderation.md): accounts closed by app staff

## Context

Closing an account erases personal data at once and cannot be undone. Owners cannot close at all. The approved rules add deactivation with no time limit, 30 days to undo a deletion, erasure of the person's messages and name, and circle transfer by acceptance. A teacher may choose to leave their name, because it is part of their students' isnad.

## Decision

1. `users.deleted_at` keeps meaning "access is closed". Add `erase_after` and `erased_at`, with a check constraint that allows four states: open, deactivated, waiting for erasure, and erased.
2. Add `circle_ownership_transfers`, with a 7-day expiry and one pending request per circle.
3. Add `chat_uploads.purged_at`, and allow null text in a deleted message. Erasure removes every stored version of a file. This is the account retention policy that F-004 left for later.
4. Move excuse-reason erasure from `deleted_at` to `erased_at`.
5. One closing transaction serves every account. It takes the archive advisory locks in circle ID order, then the user `FOR NO KEY UPDATE`, then the circles, and upgrades the user lock to `FOR UPDATE` last. This replaces the order that can deadlock with session start (ADR-011).
6. An account is restored only by a sign-in later than its closure.
7. Firebase identities are deleted only after `erased_at` is set.
8. After erasure, history has no identity unless the person chose to leave their name:
   - Add `users.keep_name`, set from the person's answer at deletion. Delete the whole profile row, or keep only `display_name` when it is true.
   - Drop `users.deleted_firebase_uid_hash`. A digest of the UID can link a record back to a person. Old tokens are refused without it, because creating an account checks the token with Firebase and the local UID is cleared only on a later run than the one that deleted the identity.
   - Keep the random `users.id`, because history tables reference it. The API no longer returns it for a nameless erased person, and per-student pages and lists leave that person out.
   - Erase staff free text about the person. `attendance_corrections.reason` becomes nullable, and `recitation_grade_changes.notes_erased` lets a note-only change survive without its text.
9. Owner and staff closure stays unwired until a new independent security review is recorded and Karim approves it.

The [F-001 plan](../../../../specs/001-auth-roles-profile/plan.md) and [data model](../../../../specs/001-auth-roles-profile/data-model.md) hold the details.

## Constitution change

The frozen rule "Circle on account deletion: Archived. Members notified. Teacher must designate supervisor first." becomes: "Each owned active circle is transferred to a teacher or supervisor who accepts, or archived with its members notified. No closure while one has an active session." The constitution becomes version 1.5.0.

## Consequences

- Existing access guards stay correct without edits. Three member and roster paths that never checked `deleted_at` must start to.
- Going back to the old backend is unsafe after the first new closure, because its worker deletes the Firebase identity of every closed account.
- Deactivated accounts keep personal data for an unlimited time. The privacy policy must say so.
- Backups keep erased data until they expire, up to 12 months today. A restore must erase those accounts again.
- Until those backups expire, a user ID found in a log or in the history can be linked to a person by anyone who can read a backup. Logs hold IDs, never names. They are archived with no time limit today, so a limit is a release condition.
- Apple expects confirmation of completed deletion, which needs an email service and its own ADR. Google Play needs a web page. Both are release conditions.
- History without a name is not proved anonymous. Members may recognize someone from a date or a small circle, and a circle name or another member's message may mention them. The privacy policy must say so and must not promise anonymity.
- Neither store names isnad as a reason to keep a name. The kept name rests on the person's choice and may still be questioned, as may notes that a deleted teacher wrote.
- A future certificate or ijazah (F-015) is the student's document. Its own specification decides how the teacher's name and consent are recorded.

## Alternatives considered

| Option | Rejected because |
|---|---|
| A single status column | Every existing guard would have to learn it |
| Disable the Firebase user while closed | The person could not sign in to return |
| Store transfers as invitations | Different expiry, sender rules, and effect |
| Give the erased person a new user ID | About 35 foreign keys would change, and a backup could still link the history by session and time |
| Keep every teacher's name without asking | Higher store risk, and the person has no say |
| Archive circles before closing | Archiving cannot be undone if the person changes their mind |
| Weaken the closure user lock | Media credentials could be issued after closure |
| A job table | The state columns already show what is unfinished |
