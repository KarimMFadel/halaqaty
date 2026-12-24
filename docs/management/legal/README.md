# Terms of use and privacy policy (drafts)

**Status:** draft, written 2026-12-24. Karim approved the sample and the new rules the same day; the plan is F-001 T170–T178. Not legal advice, not reviewed by a lawyer, and not published. The app shows them as drafts, with the placeholders marked, since version `2026-12-24` (OQ-078, ADR-043).

| Text | Arabic | English |
|---|---|---|
| Terms of use | [terms_ar.md](../../../mobile/assets/legal/terms_ar.md) | [terms_en.md](../../../mobile/assets/legal/terms_en.md) |
| Privacy policy (F-001 T155, SP-008) | [privacy_ar.md](../../../mobile/assets/legal/privacy_ar.md) | [privacy_en.md](../../../mobile/assets/legal/privacy_en.md) |

Screen sample: [terms-screen-sample.html](../../engineering/design/terms-screen-sample.html).
Store rules and their sources: [STORE_POLICY_REVIEW.md](../../engineering/compliance/STORE_POLICY_REVIEW.md).

These files are the only copy. Change the Arabic and English texts together, and the version with them (ADR-043). The app reads headings, bold, bullets and tables only. Use the final app name once it is chosen; the drafts use the working name.

## Placeholders to fill

| Placeholder | Waits for |
|---|---|
| `{controller_name}` | Karim Fadel for now, or a charity later (OQ-071); the store listing must show the same name |
| `{contact_email}`, `{web_deletion_url}` | App name and domain (T153, T155) |
| `{postal_address}` | Karim and the lawyer. Apple's custom licence terms ask for a name, address, phone and email |
| `{hosting_provider}`, `{hosting_country}`, `{network_provider}` | The server choice. DEPLOYMENT.md plans Hetzner in Germany and Cloudflare |
| `{log_retention}` | The server setup. DEPLOYMENT.md 7.5 keeps logs 30 days, then in an archive deleted "after 90 days"; confirm the total |
| `{governing_law}`, `{courts}`, `{transfer_basis}`, `{request_response_time}` | The lawyer |
| `{effective_date}` | Publication |

## Promises the app or team cannot keep yet

These must be solved, or the sentence removed, before publishing.

| Text | Gap |
|---|---|
| The privacy policy names all the data we keep | Two facts from F-022 are missing (ADR-045): warnings and closures are recorded, and after a closed account is erased, a coded fingerprint of its email is kept for one year to refuse a new registration |
| Objecting to a decision within 30 days (terms 10) | Approved by Karim 2026-12-24; the steps are in DEPLOYMENT.md 7.7; needs the contact email and someone to answer |
| Everyone can deactivate or delete their account in the app (terms 13, privacy 9) | The server still refuses circle owners, teachers and supervisors until T140 is approved and turned on |
| Web deletion page (privacy 9) | T153, deferred |
| Child-abuse evidence and reporting to the authorities (terms 6, 10) | DEPLOYMENT.md 7.8 has only temporary steps for the closed trial; the rest waits for question 7 |
| Copy, correction or guardian requests (privacy 10, 11) | The steps are in DEPLOYMENT.md 7.8; needs the contact email, the time limit, and what proves a guardian (question 3) |
| Guardian consent under 18 (terms 2) | The app does not ask for it or record it. The closed trial is 18 and over only (OQ-069, 2026-12-24) |

## Facts checked in the code (main `5d277324`)

| Statement | Evidence |
|---|---|
| What erasure clears and keeps | `backend/internal/auth/erasure_inventory_integration_test.go` |
| Any signed-in user finds a display name, or the full name when there is none | `searchUsersQuery` in `backend/internal/rbac/queries.go` |
| Deleting a message hides it and does not erase it | `softDeleteMessageQuery` in `backend/internal/chat/queries.go` |
| Unsent uploads about 24 hours; notifications 30 days | `backend/internal/chat/media_cleanup.go`; `backend/internal/notifications/cleanup_queries.go` |
| Blocking is one way in groups, two ways in private messages | ADR-042 |
| Who sees progress, also after leaving | "F-007 circle access" and "F-007 final details" in `MVP_DECISION_REGISTER.md` |
| IP address in logs | `log_format no_query` in DEPLOYMENT.md |

## Questions for the lawyer

1. Does Halaqaty need a licence or permit in Egypt under Law 151 of 2020, as an individual or a charity, and what does it cost?
2. Is Quran learning data "religious belief" data, and is a tick in the app a valid written consent?
3. What consent is needed at 13 to 14 and at 15 to 17, and how must it be recorded?
4. What is needed to keep data with Google in the United States and on a server in Germany?
5. Is a data protection officer needed?
6. Which law and courts should apply to users outside Egypt, and is the liability section valid?
7. How long must abuse evidence be kept, and who must it be reported to?
8. The app sends the identifier for notifications right after sign-up, before the agreement screen. Must it wait for the consent?

## Before the texts are published

The decision is recorded (OQ-078, Amendment Log 2026-12-24; ADR-043 amendment). T176 fills the placeholders and publishes them.
