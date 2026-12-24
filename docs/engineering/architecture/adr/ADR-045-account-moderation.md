# ADR-045: Report Review, Warnings and Accounts Closed by Staff

**Status:** Accepted (Karim, 2026-12-24). Built by F-022 (migration `000044_account_moderation`).
**Date:** 2026-12-24
**Decision reference:** OQ-080 in [MVP_DECISION_REGISTER.md](../../../management/product/MVP_DECISION_REGISTER.md); [F-022 specification](../../../../specs/022-account-moderation/spec.md)
**Amends:** ADR-042 (reports are reviewed in the app, not on the server), ADR-035 (a third kind of closure), ADR-041 (takeover also when staff closed the owner)

## Context

Reports were read and marked on the server with SQL, and nothing recorded what was decided or why. Staff could not close an account so that it stayed closed: `deleted_at` alone is a deactivation, and the next fresh sign-in opens it again. Disabling the Firebase identity would stop sign-in, but the person would get no reason, could not ask for deletion, and the record would live outside our database.

## Decision

1. **App staff** are accounts with `users.is_staff`. The mark is set on the server only; no route grants it. It is read on every staff request.
2. **`deleted_at` keeps its meaning,** "access is closed", so every existing check applies to an account closed by staff. A new column, `closed_by_staff_at`, says that the person may not open it. Only sign-in, restore and register read it. A check constraint keeps the second from being set without the first.
3. **`account_actions`** stores each warning and closure: the person, the reason, the explanation they see, who decided, the report, and a reversal when there is one. A warning expires after 90 days and stays in the history. A closure keeps the circles it archived, so a reversal opens those and no others.
4. **Reports** gain `outcome`, `reviewed_by`, and `reporter_role`: the reporter's role at that time, because a teacher may remove the person from the circle before staff look.
5. **Rule for closing.** Sexual content, threats and child safety close an account the first time. Any other reason needs a warning that counted when the reported event happened. The server enforces it.
6. **Circles** of a closed owner are archived in the same transaction. A current teacher or supervisor may take one over at once, without waiting for erasure.
7. **Deletion while closed.** The person may ask for it from the closed page with a bearer token only, from a sign-in in the last five minutes because they cannot cancel it. The 30 days run and the account stays closed.
8. **Email fingerprint.** When an account closed by staff is erased, an HMAC-SHA-256 of its email is kept for one year, with a key held outside the database (`CLOSED_EMAIL_KEY`). It has no link to a user. A registration with that email is refused.

## Consequences

- No Firebase change. A closed person still holds a Firebase identity, and every API route refuses it.
- The live room ends right after the commit. If that step is lost, the presence sweep removes the person.
- The app does not check that an email is verified. Someone who signs up with another person's address can learn that it belonged to a closed account, and a closed account can block an address that is not theirs for a year. The page says only that the email cannot be used, and staff can delete a fingerprint (DEPLOYMENT.md 7.7).
- A closed person who still holds a live-room credential can reconnect for up to an hour; the 30-second sweep removes them each time.
- Another email address is not stopped. The fingerprint raises the cost of coming back; it does not prevent it.
- A fingerprint is still personal data while the key exists, so the privacy policy must name it, its purpose, and the one year.
- A file removed from a message, by staff or by its sender, cannot be seen during review. The text can, until erasure.
- A database restore can lose a closure made after the dump. DEPLOYMENT.md section 8 says how to repeat it.
- The down migration refuses to run while an account is closed by staff, because it would open that account.

## Alternatives considered

| Option | Rejected because |
|---|---|
| A server command and a disabled Firebase identity | No history, no reason shown, no review inside the app; Karim asked for a complete process |
| A status column that replaces `deleted_at` | Every existing check would change, and a missed one would let a closed person in |
| Keeping the email itself after erasure | More personal data than the purpose needs |
| Automatic warnings or closures from a number of reports | A group could close someone's account by reporting together |
| A public mark on a warned person | Shames people in a teaching community; staff see the history, nobody else |
