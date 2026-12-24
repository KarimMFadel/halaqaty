# ADR-043: Terms of Use Acceptance

**Status:** Accepted and built by F-001 T161 on 2026-12-23 (migration `000042_terms_acceptance`).
**Date:** 2026-12-23
**Decision reference:** OQ-078 in [MVP_DECISION_REGISTER.md](../../../management/product/MVP_DECISION_REGISTER.md); SP-012 in [STORE_POLICY_REVIEW.md](../../compliance/STORE_POLICY_REVIEW.md)
**Amends:** ADR-024 and ADR-035 only by adding two `users` columns that erasure clears.

## Context

Google Play's user-generated content policy asks apps with chat to have users accept terms that define and forbid objectionable content before they create it; Apple 1.2 asks for a way to act on such content. Halaqaty had no terms screen (SP-012). Karim decided on 2026-12-23 ("اعملها طبعا"): short terms (no abuse, no inappropriate content) accepted at sign-up, like most apps; Arabic and English; the acceptance (version and time) stored on the account; existing accounts asked once.

## Decision

1. **Columns.** `users.terms_version VARCHAR(20)` and `users.terms_accepted_at TIMESTAMPTZ`, both null until the first acceptance, with a check that they are null or set together. No new table: only the latest acceptance is kept, which is what the stores ask for.
2. **Version.** A date string, `2026-12-23` today, held in two constants that must match: `profile.CurrentTermsVersion` on the server and `currentTermsVersion` in the app. The text lives in the app, beside its constant (`terms_of_use_screen.dart`).
3. **Route.** `PUT /auth/me/terms` with `{"version": "..."}`, behind authentication and the per-user rate limit. It stores the version and the time when the version is the current one and differs from the stored one, and answers `204`. A repeat keeps the first time. Any other version answers `422 ERR_TERMS_VERSION_UNKNOWN` and stores nothing, so an old app cannot record terms the person never saw. A closed account answers `401`. A change writes the profile-update audit event with `terms_version` as the changed field, and no value.
4. **Read.** `GET /auth/me` and the session responses return `terms_version` to the account owner.
5. **App gate.** While `terms_version` is not the app's version, a signed-in person sees only the terms screen, with "I agree to the terms", sign out, and "deactivate or delete account", which opens account closure as the profile gate does (ADR-040). It comes before the profile form, so at sign-up the person accepts the terms first. Accounts made before the terms, and everyone after a new version, see it once.
6. **Erasure.** Erasing an account clears both columns.

## Consequences

- No server gate: the server records acceptance but does not refuse chat or circles to an account without it. Every account goes through the app, which holds it on the terms screen. Adding the terms to the profile gate (ADR-040) would refuse circles to existing members' fixtures and accounts at once, and was left out to keep the change small; it can be added if review asks.
- Changing the terms means changing both constants and the text together. Since the server accepts only its own version, a new app on an old server would get `422` for everyone, and store review delays any app release: deploy the server first and release the app after. Until the new app is installed, people on the old app see the gate, get `422` and are told to try again; they must update the app. A clearer "update the app" message, or the server accepting the previous version for a while, is left for the first change of the terms.
- The erasure inventory lists the two columns as erased.

## Amendment 2026-12-24: full terms, privacy policy and data consent

**Status:** Approved by Karim on 2026-12-24 (OQ-078). The agreement screen is built (F-001 T170–T173).

1. **One version covers one screen.** `terms_version` names what the person agreed to on that screen: the terms, the privacy policy and the required tick for personal data. The app sends the version only when the tick is set. The git history of the texts and the screen shows what each version said. No new column, migration or route; only the constants, the texts and the OpenAPI description change.
2. **A change to either text asks everyone again.** This is accepted: changes are rare, and a separate privacy version would need two more columns.
3. **Texts.** Four Markdown files in `mobile/assets/legal/` are the only copy (terms and policy, Arabic and English). The app reads them without a connection, before and after sign-in. The public web page is made from the same files.
4. **Outdated app.** `422 ERR_TERMS_VERSION_UNKNOWN` shows "Update the app to continue", with try again, sign out and account closure. It no longer looks like a failed save. The server is still deployed before the app.
5. **Withdrawal.** A person withdraws consent by deleting the account or writing to us. There is no switch, because the app cannot work without this data.
6. **Start without the account.** When the app starts and cannot read the account (no connection, or a server error), it opens without the agreement screen, which keeps people from being locked out offline. It reads the account again when the app comes back on screen or when a request works, at most once in 30 seconds for the latter, and then shows the agreement screen if it is due. While a session room is open it waits until the room closes, so a call is not interrupted. Until 2026-12-24 it waited for the next start.

**To confirm with a lawyer:** whether a tick recorded this way is valid written consent for sensitive data in Egypt. If a separate record is needed, two columns on `users` (version and time of the data consent) are added then, by a new ADR amendment.

| Option | Rejected because |
|---|---|
| Separate columns for the privacy version now | A migration and an API change before anyone has said it is needed |
| Texts served by the server | A second source, and nothing to read without a connection |
| A Markdown package | The texts use headings, lists, bold and tables only; a small reader covers them |

## Alternatives considered

| Option | Rejected because |
|---|---|
| An acceptance history table | The stores ask for acceptance, not a history; one row per account is enough |
| A checkbox in the profile form | Existing accounts, which already completed the profile, would not be asked |
| Terms text served by the server | A second source of copy; the app already holds all its text in both languages |
| Refusing circles and chat on the server without acceptance | Larger change; see Consequences |
