# Account deletion web page (proposal, deferred)

Google Play requires a web link where a person can ask to delete their account
and its data without the app. The link goes in the Data safety form
(SP-006 in `docs/engineering/compliance/STORE_POLICY_REVIEW.md`, OQ-071 in
`docs/management/product/MVP_DECISION_REGISTER.md`).

**Status.** Approved by Karim on 2026-12-22 and deferred: "دوكومنت الموضوع ده
وقول اقتراحاتك وخليها على جنب". Nothing is built. It is built together with the
erasure confirmation email (SP-007), once the core features are ready for
testing and before store submission (F-001 T153). This folder holds only this
proposal; no page code yet.

## Proposal: the simplest static page

One static HTML page, in Arabic and English, with no sign-in and no scripts.
It says:

1. **How to delete in the app.** Profile, then "Deactivate or delete account",
   then "Delete". Access ends at once; the data is erased 30 days later.
   Signing in before then offers to restore the account.
2. **How to ask without the app.** A request route (a monitored address or a
   simple form). Staff verify that the person owns the account, then start the
   same 30-day deletion as the app. Nothing is erased by hand.
3. **What is kept and for how long.**
   - Circles and their teaching, attendance and recitation history stay without
     identity, shown as "deleted user".
   - A teacher's display name stays only if they chose so at deletion; they
     can ask through this same route to remove it later (SP-009).
   - Notes a teacher wrote about students stay with those students.
   - Backups: the data is gone from backups about 5 weeks after erasure
     (daily copies 7 days, weekly copies 4 weeks). Archived logs, which hold
     account IDs and no names, are kept 90 days (SP-001).
   - For an account closed by app staff, a keyed fingerprint of the email is
     kept for one year, so that the email cannot register again (OQ-080).
4. **A link to the privacy policy** (SP-008).

The text must match the deletion screen and the privacy policy.

## Open questions for later

- **Domain.** Which domain serves the page (for example `halaqaty.app`), and
  whether it is the same domain as the privacy policy.
- **Hosting.** Suggestion: the same server's nginx serves this one static file,
  so nothing new runs. Alternative: a free static host. It must be public and
  not geofenced.
- **Requests.** Who receives and handles requests, how fast, and where they
  are recorded.
- **Identity check.** How staff confirm that the requester owns the account
  (for example a reply from the account's email address), without collecting
  more personal data.
- **Kept-name removal.** The same route handles requests to remove a kept
  teacher name after erasure; who does the removal and how.
