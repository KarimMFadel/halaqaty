# Account deletion web page

Google Play requires a web link where a person can ask to delete their account
and its data without the app. The link goes in the Data safety form
(SP-006 in `docs/engineering/compliance/STORE_POLICY_REVIEW.md`, OQ-071 in
`docs/management/product/MVP_DECISION_REGISTER.md`).

**Status.** Page built on 2026-12-24 at Karim's request, not published. F-001
T153 stays open until the page is online and requests can be handled. The
erasure confirmation email (SP-007) is still not built.

## How it works

One static page, in Arabic and English, with no sign-in and no scripts. The
person writes from the address registered on the account; staff reply to that
address and wait for a confirmation, because a sender address can be forged.
Staff also ask people who taught or graded others whether their name may stay
(OQ-056). Then staff start the same 30-day deletion as the app. No password is asked for.

The text follows OQ-056, OQ-071 and the app's closure screens. Change them
together, and keep the privacy policy the same.

## Open before publishing

- **Support email.** Created with the app name and domain. Replace every
  `{support-email}` in `index.html`.
- **Domain and hosting.** The page must be public and not geofenced.
- **Starting the deletion.** The backend has no staff command that closes an
  account for someone else, so a confirmed request cannot be carried out yet.
- **App name.** Google asks for the name shown in the store. This page says
  حلقاتي; the installed app is named حلقتي. Use one name everywhere.
- **Privacy policy.** Live and linked from both pages (F-001 T155).
- **Teachers and supervisors.** The page says that everyone can delete their
  account in the app. That is built, but the server refuses it for owners,
  teachers and supervisors until F-001 T140 turns it on (after the security
  review T137, with Karim's approval). Publish after T140.
- **Requests.** Who handles them, how fast, where they are recorded, and how
  long the emails are kept. They hold a name and an address, so the page or the
  privacy policy must say so.
- **Circle owners by email.** The page says that staff arrange the transfer or
  archiving first. Staff need a way to do that.
- **Lost email.** What to do when the person no longer has the registered
  address.
- **Kept-name removal.** After erasure the registered email is gone, so decide
  how the person proves who they are. An audited server command is decided (OQ-071); who
  runs it is not.
