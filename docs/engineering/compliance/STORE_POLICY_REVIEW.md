# Store Policy Review

This file tracks open questions about the Google Play and Apple App Store rules for Halaqaty.
The `store-compliance` role owns it (brief: `.github/agents/store-compliance.agent.md`).

- Every rule below was read live from the official page on the date shown. Policies change, so read them again before release.
- Answers here are **advice**. A question is **Decided** only when Karim decides it, with his words quoted.
- Laws (GDPR, COPPA, Egypt's data protection law) are outside this role. Where one may apply, the question is routed to Karim.
- "Architect/SRE view" notes are the store-compliance reading of those roles' briefs and the repo evidence. They are not a review by those roles.

## Sources read on 2026-12-22

| Key | Page |
|---|---|
| A-GL | Apple App Review Guidelines, https://developer.apple.com/app-store/review/guidelines/ |
| A-DEL | Apple, 5.1.1(v) Offering account deletion in your app, https://developer.apple.com/support/offering-account-deletion-in-your-app/ |
| A-PRIV | Apple, App Privacy Details, https://developer.apple.com/app-store/app-privacy-details/ |
| A-KIDS | Apple, Design safe and age-appropriate experiences (Kids Category, age ratings), https://developer.apple.com/app-store/kids-apps/ |
| G-DEL | Google Play, Understanding app account deletion requirements, https://support.google.com/googleplay/android-developer/answer/13327111 |
| G-UD | Google Play, User Data policy, https://support.google.com/googleplay/android-developer/answer/10144311 |
| G-DS | Google Play, Data safety section, https://support.google.com/googleplay/android-developer/answer/10787469 |
| G-FAM | Google Play Families Policies, https://support.google.com/googleplay/android-developer/answer/9893335 |
| G-TA | Google Play, Manage target audience and app content settings, https://support.google.com/googleplay/android-developer/answer/9867159 |
| G-API | Google Play, Target API level requirements, https://support.google.com/googleplay/android-developer/answer/11926878 |

Read on 2026-12-23 for SP-013 (G-UD and G-DS were read again the same day):

| Key | Page |
|---|---|
| G-FGS | Google Play, Understanding foreground service and full-screen intent requirements, https://support.google.com/googleplay/android-developer/answer/13392821 |
| G-DNA | Google Play, Device and Network Abuse (foreground service permission policy), https://support.google.com/googleplay/android-developer/answer/16559646 |
| D-TYPE | Android, Foreground service types, https://developer.android.com/develop/background-work/services/fgs/service-types |
| D-NOTIF | Android, Notification runtime permission, https://developer.android.com/develop/ui/views/notifications/notification-permission |
| D-STOP | Android, Handle user stopping a foreground service, https://developer.android.com/develop/background-work/services/fgs/handle-user-stopping |
| D-MIC | Android, Explain access to sensitive information (microphone indicator), https://developer.android.com/training/permissions/explaining-access |
| D-A17 | Android 17, Background audio hardening, https://developer.android.com/about/versions/17/changes/bg-audio |
| D-WL | Android, Wake lock best practices, https://developer.android.com/develop/background-work/background-tasks/awake/wakelock/best-practices, and Identify wake locks, https://developer.android.com/develop/background-work/background-tasks/awake/wakelock/identify-wls |
| D-VIT | Android vitals, Excessive partial wake locks, https://developer.android.com/topic/performance/vitals/excessive-wakelock |

**Rules used by several questions:**

- **R1, delete the data (both stores).** Apple: offer to delete "the entire account record, along with associated personal data"; deactivation alone "is insufficient" (A-DEL). Google: "you must also delete the user data associated with that app account"; deactivation or freezing "does not qualify" (G-UD, G-DEL).
- **R2, say what is kept (both).** Apple: if you must keep some data, "let people know what information will and won't be retained" (A-DEL). Google: data may be kept "for legitimate reasons such as security, fraud prevention, or regulatory compliance", and users must be told clearly, for example in the privacy policy (G-UD).
- **R3, timing (both).** Apple: tell the person how long deletion takes "and provide a confirmation when the deletion is complete" (A-DEL). Google: complete requests "within a reasonably quick period of time" and tell users what to expect (G-DEL).
- **R4, privacy policy states retention (both).** Apple 5.1.1(i): the policy must "explain its data retention/deletion policies" (A-GL). Google: the policy must include "the developer's data retention and deletion policy" (G-UD).
- **No page mentions backups or logs.** Neither store sets a retention period. Backup and log retention is a disclosure duty under R2 and R4, and a legal question for Karim.

## Summary

| ID | Question | Status | Decision or recommendation in one line |
|---|---|---|---|
| SP-001 | Backup, snapshot and archived-log retention | Decided 2026-12-22 | Daily dumps 7 days, weekly 4 weeks, no monthly; archived logs 90 days (OQ-071) |
| SP-002 | Export the erased-account list every hour? | Decided 2026-12-22 | No new job: the hourly erasure worker writes the list only when it changed (OQ-071) |
| SP-003 | Pending deletion lost by a restore | Decided 2026-12-22 | The same list carries pending deletions; restore re-applies them with their original dates, and reopens people who cancelled after the dump (OQ-071, built 2026-12-23) |
| SP-004 | Circles still owned by an erased person after a restore | Decided 2026-12-22 | Archive them until a current teacher or supervisor takes responsibility and reopens; built 2026-12-23 (T149, ADR-041) |
| SP-005 | Startup check of the Firebase project | Decided 2026-12-22 | Check a known account before the first erasure run; stop erasure and alert if missing (OQ-071) |
| SP-006 | Google Play web deletion page | Page built 2026-12-24, not published | Simplest static page; what is left is in `web/account-deletion/README.md` (OQ-071) |
| SP-007 | Apple confirmation when erasure completes | Decided 2026-12-22, deferred | One short email after erasure, then the address is erased; ADR when built (OQ-071) |
| SP-008 | Privacy policy | Open; draft written 2026-12-24 | Drafts in `mobile/assets/legal/`, shown in the app; the legal review, contact and publication are open (F-001 T155, T176) |
| SP-009 | Kept teacher name (isnad) | Decided 2026-12-22 | Kept only on explicit choice, disclosed, removable on request (OQ-071) |
| SP-010 | Children: Families, Kids Category, age rating | Decided 2026-12-22 | 13 and over for now; sign-up asks the date of birth, checked to the day, and keeps only the year (OQ-069) |
| SP-011 | Any member shares a link that joins at once | Closed | Join approval built (F-002 T099, ADR-039); each circle may require it |
| SP-012 | Chat has no way to report or block a person | Built 2026-12-23; follow-ups decided 2026-12-23 | Report and block built (F-004 T102, ADR-042); 48-hour response with a 24-hour alert, report from the member list and live room, reports kept without the erased reporter, category Education; terms of use accepted at sign-up built (F-001 T161, ADR-043) (OQ-073 to OQ-078) |
| SP-013 | Microphone and listening while the phone is locked (Android) | Open | The two service types fit; the disclosure before the first microphone use is built (F-001 T174); before release complete the Play Console declaration with two videos |
| SP-014 | Staff share a report picture about a student | Built 2026-12-26 | Meets both stores: no new collection, no new permission, the person starts each share; the privacy text says it |

---

## SP-001: How long to keep backups, snapshots and archived logs

**Question.** How long should we keep database dumps, server snapshots and archived logs? After that period, the erased-account list can be pruned (DEPLOYMENT.md section 8).

**Rules found (2026-12-22).** R2 and R4. No store sets a number or mentions backups (A-DEL, G-DEL, G-UD, G-DS all checked). Google Data safety lets you claim deletion even when some data is kept "for legitimate reasons" (G-DS). Apple asks you to follow "local laws where your app is available" (A-DEL).

**Halaqaty today.** Daily dumps 7 days, weekly 4 weeks, monthly 12 months; 3 server snapshots; Loki logs 30 days, then archived to S3 with no end (DEPLOYMENT.md sections 7.5 and 8). Logs hold user IDs and no names; backups hold everything until they expire (specs/001-auth-roles-profile/plan.md, "Logs hold user IDs"). RC-003 in the F-001 spec already asks Karim to decide both periods. **Store status: Partly.** Keeping backups is allowed, but an unlimited log archive and a 12-month copy of erased people's data are hard to state honestly in a privacy policy.

**Options.**
1. Keep today's plan and publish it: "backups up to 12 months, logs kept indefinitely". Allowed by text; weak against R2 ("legitimate reasons") and a likely legal problem.
2. Short, finite periods: dumps at most about 5 weeks (daily 7 days + weekly 4 weeks, no monthly), snapshots as today, archived logs a fixed period (for example 90 days) or no archive. Easy to state: "erased within 30 days, gone from backups within about 5 more weeks".
3. Keep monthly dumps but give each a fixed end, and state it.

**Recommendation.** Option 2. Then prune the erased-account list as the runbook already describes.

**Architect/SRE view (my reading).** The SRE brief owns retention and recovery points. Dropping monthly dumps loses old restore points; that only matters for slow, unnoticed corruption, which a 4-week window still covers at pilot scale. The archived logs hold user IDs; together with the database they link back to a person, so they are personal data while kept.

**Input needed.** SRE: the shortest periods that still give a safe restore. Karim: the legal side and the final numbers.

**Status.** Decided 2026-12-22. Karim chose option 2 ("أ"): daily database dumps kept 7 days, weekly dumps kept 4 weeks, no monthly dumps; archived logs kept 90 days, then deleted; server snapshots as today (3). Users are told: erased 30 days after the request, and gone from backups about 5 weeks later. Recorded as OQ-071. **Applied 2026-12-22 (F-001 T147):** `backup.sh` in DEPLOYMENT.md section 8 makes the weekly dump, prunes dumps by date on the server and in object storage, limits the erased list to 35 days, and deletes archived logs after 90 days; the pruning was rehearsed locally. It runs once the server exists. The legal side stays with Karim.

## SP-002: Export the erased-account list every hour?

**Question.** Erasures after the newest backup are re-applied only if the damaged database can still be read (DEPLOYMENT.md section 8, restore runbook step 2). Should the list be exported every hour?

**Rules found (2026-12-22).** R1 and R3. No store mentions restores. A restore that brings back an erased person's data, and lets it stay, means the deletion was not done.

**Halaqaty today.** The list is written once a day, right after the dump. Erasures from the rest of the day depend on the old database. **Store status: Partly.**

**Options.**
1. Hourly export of the list (IDs and `keep_name` only) to object storage. Cheap; the gap shrinks from 24 hours to 1.
2. Export after every erasure run (the worker already runs hourly).
3. Keep daily and accept the risk.

**Recommendation.** Option 1 or 2, and include pending deletions (SP-003) in the same export.

**Architect/SRE view (my reading).** The list holds no personal data beyond account IDs, so copying it often adds little risk. Phase 2 WAL archiving (DEPLOYMENT.md section 8) would close the gap further.

**Input needed.** SRE: cron or worker, and where the file goes. Architect: whether one export serves SP-002 and SP-003.

**Status.** Decided 2026-12-22, together with SP-003. Karim approved the export but not a frequent job that loads the server: "موافق، بس ما يبقاش ... schedule job كل شوية ... عشان بس ميبقاش لود على السيرفر". Decision: no new scheduled job. The existing hourly erasure worker writes the list (account ID, erasure date, `keep_name` only) at the end of a run, and only when the list changed since the last export, so most runs write nothing. The daily list beside each dump stays. Data-loss window: a change reaches the export within about one hour. If review rejects this design, the fallback is a fixed export interval longer than an hour (for example every 6 hours), with a window of up to that interval. Recorded as OQ-071. Karim (2026-12-22, second round): the list is stored off the server, in the same place as the off-server backup copies (T147). **Built** 2026-12-23 (F-001 T148): the worker writes a new object under `erased-hourly/` in the backup bucket when the list changed; the alert is `erasure.ExportFailures` (DEPLOYMENT.md sections 7 and 8).

## SP-003: A pending deletion comes back as an open account after a restore

**Question.** Someone who asked for deletion after the newest backup (still inside the 30-day wait) comes back as an open account after a restore. What do the stores require, and what should we do?

**Rules found (2026-12-22).** R1 and R3. Apple: tell the person how long deletion takes and confirm when it is done (A-DEL). Google: complete the request in "a reasonably quick period of time" (G-DEL). The person was told a date. After the restore, nothing will erase them and nothing tells them.

**Halaqaty today.** The runbook says so itself: "a person who asked for deletion after the dump was taken comes back as an open account, because the list holds only finished erasures" (DEPLOYMENT.md section 8). **Store status: Breaks** for those people, until fixed. It only happens after a restore.

**Options.**
1. Export pending deletions as well (account ID, erasure date, `keep_name`), and re-apply them in restore step 4 with their original erasure date. Smallest fix.
2. After a restore, contact affected people and ask them to delete again. Puts the work on the user; hard to justify under R1.
3. Accept the risk and disclose it. Not recommended.

**Recommendation.** Option 1, in the same export as SP-002. Deactivations lost by a restore are not a store issue, but the same export could carry them.

**Input needed.** Architect: the export columns and the restore statement. SRE: runbook steps. Karim: approval.

**Status.** Decided 2026-12-22 (option 1, approved with SP-002). The export of SP-002 includes people waiting for erasure. Restore step 4 re-applies erased and pending people with their original erasure dates, so a pending person is erased on the date they were told. Deactivations are not in the list. A person who cancelled their deletion after the last export would be marked again by a restore; that is inside the same window. Recorded as OQ-071. **Built** 2026-12-23 (F-001 T148): both lists carry the erasure date, and restore step 4 is the `reapply-erased-list` command, which re-applies each person with the latest date listed (DEPLOYMENT.md section 8).

## SP-004: Circles still owned by an erased person after a restore

**Question.** The restore runbook lists circles still owned by an erased person and stops to ask Karim. Should they be archived?

**Rules found (2026-12-22).** No store rule decides this. R1 only requires that the erased person's data stays erased; circle history without identity is OQ-056.

**Halaqaty today.** Restore step 4 lists the circles and says "do not open while it lists any; ask Karim" (DEPLOYMENT.md section 8). At closure, each owned circle was transferred or archived (OQ-006). A transfer accepted after the dump is lost by the restore.

**Options.**
1. Archive them. Members keep read access (archived-circle rule, 2026-12-19). A circle can later be handed over again.
2. Assign them to a current teacher or supervisor without their acceptance. Goes against OQ-006, which requires acceptance.
3. Keep stopping and deciding each time.

**Recommendation.** Option 1 as the default runbook step.

**Architect/SRE view (my reading).** Archiving with raw SQL would skip the `circle.archive` audit event and the archive notices that the closure flow writes (F-001 T118). The architect should say whether to call the service path or add the audit row in the runbook.

**Input needed.** Architect: how to archive safely. Karim: product decision.

**Status.** Decided 2026-12-22. Karim: archive them, "أرشفها لغاية لما حد يبقى موجود ويخش يبقى مسؤول عنها". The circles stay archived until a current teacher or supervisor of that circle accepts responsibility; that person then reopens the circle and continues. Recorded as OQ-071. Karim (2026-12-22, second round): only a teacher or supervisor who was a member of that circle may take it over, never someone from outside; the first to accept becomes responsible, the circle reopens and the others are notified (T149). **Built 2026-12-23 (T149, ADR-041):** restore step 4 archives these circles through a tested server command, which writes the audit event and the notices, so the architect question is settled. Once the owner is fully erased, a current teacher or supervisor may take the circle over from its screen; the first wins.

## SP-005: Startup check of the Firebase project

**Question.** Add a startup check that the backend uses the right Firebase project before the first erasure run?

**Rules found (2026-12-22).** None directly. The nearest angle is Apple 2.1(a): include a demo account "and turn on your back-end service" (A-GL). A wrong project makes every sign-in fail (DEPLOYMENT.md section 10, step 2), so a review during that state would fail.

**Halaqaty today.** A manual check in the rollout runbook. **Store status: not a store question.**

**Recommendation.** Route to the architect and Karim. From the store side only: any check that fails closed protects review and sign-in.

**Status.** Decided 2026-12-22. Karim: "أيوه، نضيفه". Before the first erasure run, the backend confirms that a known account exists in the configured Firebase project. If it does not, erasure stops and an alert is raised. Recorded as OQ-071. **Built** 2026-12-22 (F-001 T151): the account is named by `ERASURE_KNOWN_FIREBASE_UID`; the alert is `erasure.ProjectCheckFailures` and the log `account_erasure_firebase_project_unconfirmed` (DEPLOYMENT.md sections 7 and 10, step 2). The manual check in step 2 stays, because the backend check protects only erasure.

## SP-006: Google Play web deletion page

**Question.** What page does Google Play need, and when?

**Rules found (2026-12-22).** Google: apps must "provide a web link resource where users can request app account deletion and associated data deletion", usable without the app, and the link goes in the Data safety form (G-DEL, G-UD). Apple has no such rule; if a website is needed to finish deletion, the app must link straight to it (A-DEL).

**Halaqaty today.** In-app deletion exists (F-001). The web page is RC-001, "Deferred by Karim on 2026-12-20" (specs/001-auth-roles-profile/spec.md). **Store status: Breaks** for Google Play until the page exists. Required before the first Play submission, including closed tests that need the Data safety form.

**Options.**
1. A static page on `halaqaty.app` that explains the in-app steps and gives a request route (a form or a monitored address). Staff verify the person and start the same 30-day deletion. Small; manual work per request.
2. A web page with Firebase sign-in that calls the existing closure endpoint. More work; no manual step.

**Recommendation.** Option 1 for the first release. The page must also say what is kept and for how long (SP-001, SP-009).

**Input needed.** Architect: identity check for manual requests. UX: page text in Arabic and English. Karim: who handles requests.

**Status.** Decided 2026-12-22 (option 1), deferred. Karim approved the page but not now: "دوكومنت الموضوع ده وقول اقتراحاتك وخليها على جنب". The proposal and the open questions (domain, hosting, who handles requests and how) are in `web/account-deletion/README.md`. Priority: same as SP-007; both are built once the core features are ready for testing, and before store submission. Recorded as OQ-071 (F-001 T153). **Page built** 2026-12-24 at Karim's request, not published: it still needs the support email, a domain, and a way for staff to start the deletion (`web/account-deletion/README.md`). **Store status unchanged:** Breaks for Google Play until the page is live.

## SP-007: Apple confirmation when erasure completes

**Question.** How do we confirm to the person that erasure is complete?

**Rules found (2026-12-22).** Apple: if deletion takes time, "inform the person how long it will take to delete the account and provide a confirmation when the deletion is complete" (A-DEL). Google asks only to tell users what to expect (G-DEL).

**Halaqaty today.** The closure screens show the exact erasure date before and after confirmation (plan.md, "Store rules"). No message at completion: RC-002, which "needs an email service and an ADR". **Store status: Partly** (Apple).

**Options.**
1. The erasure worker sends one short email, then erases the address in the same run. Needs an email provider and an ADR.
2. A push before erasure. Not reliable: the app may be uninstalled, and the token is erased too.
3. State at request time "your data will be erased on DATE; no further message will be sent". Not a confirmation; likely to fail Apple review.

**Recommendation.** Option 1. The email contains no personal data beyond the greeting.

**Input needed.** Architect: ADR for the email provider and the step order (send, then erase). Karim: provider choice and cost.

**Status.** Decided 2026-12-22 (option 1), deferred. Karim: "خلينا هنسبورتها بس يعني نحطها في وقتها، مش دلوقتي". After erasure, the worker sends one short email through a free provider, then erases the address in the same run. Needs an ADR when built. Same priority as SP-006: built together once the core features are ready for testing, before store submission. Recorded as OQ-071 (F-001 T154). **Store status unchanged** until built.

**To check before the iPhone release (raised 2026-12-24, not decided).** The review of the web page read A-DEL as allowing a scheduled deletion only when immediate deletion is offered too. The app has a fixed 30-day wait. Read the rule again then; Karim decides whether to add an immediate option.

## SP-008: Privacy policy

**Question.** What must the privacy policy contain before release?

**Rules found (2026-12-22).**
- Apple 5.1.1(i): a link in App Store Connect and in the app; what data is collected, how, and all uses; third parties give equal protection; retention and deletion; how to withdraw consent or ask for deletion (A-GL). App Privacy details need a public policy URL (A-PRIV).
- Google User Data: linked in Play Console and in the app; developer details and a privacy contact; data types collected and shared; secure handling; "the developer's data retention and deletion policy"; a public, non-geofenced URL, not a PDF (G-UD). The Data safety form must match it (G-DS).
- Apple 5.1.4: apps that can collect personal data from a minor, including chat, "must include a privacy policy" and follow children's privacy laws (A-GL). See SP-010.

**Halaqaty today.** No policy. RC-003 lists the content: what is erased, what is kept and why, the 30 days, the isnad choice, backup and log periods, a contact for removing a kept name, and no claim that the remaining history is anonymous. **Store status: Breaks** (both) until published.

**Recommendation.** Write it once SP-001, SP-009 and SP-010 are decided. Name Firebase (Google), LiveKit and the hosting provider as processors. Do not call kept history "anonymous": Google treats data as anonymous only when it "can no longer be associated with an individual user" (G-DS), and Apple treats it as linked unless identifiers are stripped and re-linking is prevented (A-PRIV). List the profile language too (added 2026-12-24): it is stored with the account and selects the app and push text. Also list (added 2026-12-24, OQ-080, ADR-045): warnings and closures stored with the account, and the keyed fingerprint of the email kept for one year after an account closed by staff is erased. A sign-up refused because of that fingerprint leaves its Firebase identity, with the email, until the person or staff delete it.

**Input needed.** Karim: legal review and the contact. Architect: the list of processors and data flows.

**Status.** Open. It can now be written: SP-001, SP-009 and SP-010 are decided (2026-12-22). Still needed from Karim: legal review and the contact (F-001 T155). Karim (2026-12-22, second round): the data controller is Karim Fadel personally for now, to be replaced by a charity body if one is formed; the contact is an app email created together with the app name and domain. Until then the policy text uses a placeholder, because this repository is public and a personal email must not be committed.

## SP-009: The kept teacher name (isnad) as a review risk

**Question.** Is keeping a deleted teacher's display name, by their choice, acceptable to the stores?

**Rules found (2026-12-22).**
- Apple: deletion includes "user-generated content that's shared with others"; the stated exception is "if local laws or regulations require you to maintain some data" (A-DEL). Isnad is not a legal duty.
- Apple 5.1.1(ii): apps must give "an easily accessible and understandable way to withdraw consent" (A-GL).
- Google: data may be kept for legitimate reasons "such as" security, fraud prevention or compliance, if disclosed (G-UD). The list is examples, not a closed list.

**Halaqaty today.** OQ-056 and FR-054–FR-057: the person is asked, with no answer preselected; deletion does not depend on the answer; notes they wrote about students stay. The "Later" sentence waits for a support contact (T141, T139). OQ-056 itself records this as a review risk. **Store status: Partly.** Allowed by Google's text if disclosed; a **review risk** with Apple, because Apple's only named exception is law.

**Options.**
1. Keep the choice, disclose it in the policy and the deletion screen, and give a way to withdraw it later (contact or in-app). Fits Apple 5.1.1(ii) and Google R2.
2. Always erase the name (no choice). No risk; loses the isnad.
3. Keep the name without any later withdrawal path. Higher risk.

**Recommendation.** Option 1. Prepare a short note for App Review explaining that the name stays only on the person's explicit choice and can be removed on request. Notes a deleted teacher wrote about students are a smaller risk: they are part of the students' records; state this in the policy.

**Input needed.** Karim: the published justification (RC-005) and the withdrawal contact.

**Status.** Decided 2026-12-22. Karim chose option 1 ("أيوه"). The name is kept only on the person's explicit choice, and this is stated on the deletion screen and in the privacy policy. After erasure, the person can ask through the web deletion route (SP-006) to remove the name. A short note for Apple App Review explains this. Recorded as OQ-071. **Wording done 2026-12-22 (F-001 T152):** the deletion screen says the name can be removed later by email or through the web deletion page, with no address yet; the App Review note and the privacy-policy paragraph are in [APP_REVIEW_NOTE_KEPT_NAME.md](APP_REVIEW_NOTE_KEPT_NAME.md). **Not built:** the policy itself (T155), the web page (SP-006) and the staff removal command. Karim (2026-12-22, second round): after erasure the person asks by email or through the web deletion route; staff verify them and remove the name with a simple server command that writes an audit record.

## SP-010: Children

**Question.** Students may be children. Does Halaqaty fall under the Google Families policy or the Apple Kids rules, and what follows for the target audience, age rating and SDKs?

**What the repo decides about ages.** No decision found. Evidence only:
- DESIGN.md "Target Audience": students "ages 10–60", and parents monitoring children.
- MVP_DECISION_REGISTER.md PRD-6: recording consent "protects minors who may be in circles".
- FEATURES.md: parent/guardian access is post-MVP.
- Sign-up collected no birth date at the time of this review (FR-045 field list). Since 2026-12-22 the profile form asks the full date of birth, checks 13+ to the day and keeps only the year (OQ-069, ADR-040).

**Rules found (2026-12-22).**
- Google: you must select target age groups before publishing (5 and under, 6–8, 9–12, 13–15, 16–17, 18+) (G-TA). "Any apps that include children in their target audience must comply" with the Families policy (G-TA). Families requires: disclosure of personal and sensitive data from children, which "includes ... authentication information, microphone and camera sensor data" (G-FAM); for mixed audiences, no APIs or SDKs that are not approved for child-directed services unless behind a neutral age screen or collecting no data from children (G-FAM); compliance with COPPA, GDPR and other laws (G-FAM). Listing art that appeals to children while targeting 13+ may be rejected (G-TA).
- Apple: the Kids Category is optional and for ages 11 and under (A-KIDS); it forbids links out and purchases except behind a parental gate, and limits third parties (1.3). Apps outside it may not use "For Kids" style metadata (5.1.4, 2.3.8). Any app that can collect personal data from a minor, including "the ability to chat", must have a privacy policy and follow children's privacy laws (5.1.4) (A-GL). The age rating comes from the App Store Connect questionnaire, and apps with social features show a Social Media descriptor (A-KIDS).

**Halaqaty today.** **Can't verify** compliance: the audience is not decided. The app has chat, voice notes, live audio and Firebase sign-in, all of which collect data a child would share. SDKs: `firebase_auth`, `firebase_messaging`, `livekit_client` (mobile/pubspec.yaml); no ads or analytics SDK. Whether Google treats these as approved for child-directed use is **Can't verify**: Google publishes a self-certified list only for ads SDKs.

**Options.**
1. **13 and over.** Google target audience 13+; Apple not in the Kids Category; no child-oriented listing art. Families does not apply. Only honest if younger students are really excluded, which DESIGN.md (ages 10+) contradicts.
2. **Everyone, including children (mixed audience).** Families applies on Google: declare the data, check each SDK, possibly a neutral age screen; Apple 5.1.4 and children's privacy laws apply. Needs legal advice and probably guardian consent.
3. **Apple Kids Category.** Poor fit: chat and links out would need parental gates; not recommended.

**Recommendation.** Karim decides the minimum age first. If students under 13 are expected, choose option 2 and plan the Families work and a legal review before release; do not declare 13+ while expecting younger users. If not, choose option 1 and say "13 and over" in the terms and listing.

**Input needed.** Karim: minimum age and legal advice (COPPA, GDPR, Egypt). Architect: SDK data flows and whether an age screen is needed. UX: age question wording if one is added.

**Status.** Decided 2026-12-22. Karim: "13 وفوق دلوقتي" (13 and over for now), after being told that letting under-13s in "with a parent's help" would still bring in the Families policy and children's-privacy laws. Option 1 applies: Google target audience 13+, not in the Apple Kids Category, no child-oriented listing art, "13 and over" in the terms, listing and privacy policy. Younger children come later through a parent-managed account, which will reopen this question. Recorded as OQ-069. On 2026-12-22 Karim chose to ask for and store the birth year rather than a checkbox: "هنعدل قاعدة البيانات ونضيف فيها سنة الميلاد ونحفظها". Under 13 is refused with a gentle message that the app is for 13 and over for now. Still to do: the F-001 spec change, an ADR for the new column, the migration, API and app (F-001 T150). The same day Karim made the check exact to the day ("أكيد باليوم", "أيوه، طريقة أ"): sign-up asks the full date of birth, the server checks 13 years on the current UTC day and stores only the year (ADR-040); built 2026-12-22.

---

## SP-011: A shared circle link joins at once

**Question.** Since F-002 T097 any member can share the circle link, and the link joins at once. Can a stranger who gets the link enter a circle of students, some of them 13 to 17, without anyone accepting them?

**Halaqaty today.** Yes. Karim approved approval-based joining (OQ-070) and ADR-039 is accepted, but it is not built: every circle is open. Named invitations and private circles are unchanged.

**Why it matters for the stores.** Both stores ask apps with chat and live audio to limit unwanted contact, and SP-010 sets the audience at 13 and over, so minors are expected. A link that anyone can forward lets an unknown adult join a circle and its chat. Can't verify that reviewers would reject it; it is a risk, not a rule found.

**Recommendation.** Treat F-002 T099 (join approval, ADR-039) as a release gate: build it before store submission, so a teacher can require approval in circles with younger students.

**Status.** Closed 2026-12-22. F-002 T099 built join approval (ADR-039): a teacher or supervisor can switch any circle to approval, and then nobody joins from discovery or the link until a current teacher or supervisor accepts them. New circles stay open by default; the teacher chooses. This closes only the link risk: the app still has no way to report or block users or content, which Apple 1.2 and Google's user-generated content policy require. That gap is older than this change and is tracked as SP-012 (OQ-072).

---

## SP-012: Report and block in chat

**Question.** Halaqaty has group chat, direct chat and live audio between people who do not know each other, with students from 13. Can a person report someone, or block them?

**Halaqaty before T102.** No. Teachers and supervisors could remove a member from a circle, but nobody could report a message or a person, and nobody could block a person. What is built now is in **Status** below.

**Why it matters for the stores.** Apple App Review Guideline 1.2 (user-generated content) asks for a way to report offensive content with a timely response, and a way to block abusive users. Google Play's User Generated Content policy asks apps with UGC to provide in-app reporting and to act on reports. Found by the F-020 store-compliance review on 2026-12-22; the gap predates F-020.

**Decision.** Karim, 2026-12-22: "موافق على الإبلاغ والحظر، ضيفها كشرط قبل الرفع". Smallest version that meets both stores: report a message or a person (long press, a short reason), stored for staff review; block a person, which hides their messages from the blocker and stops direct messages between them; teachers and supervisors keep removing members. Release gate before store submission (OQ-072, F-004 T102).

**Status.** Built 2026-12-23 by F-004 T102 ([ADR-042](../architecture/adr/ADR-042-chat-reports-and-blocks.md)). A long press on someone else's message offers reply, report the message, report the person, and block; the direct chat menu offers the same for the peer, and a blocked list unblocks. Blocking also stops direct uploads and media link renewal both ways. App staff review reports inside the app since F-022 (OQ-080, DEPLOYMENT.md 7.7). The response time is set by OQ-073 below.

**Still open before submission** (store-compliance review of T102, 2026-12-23). Karim decided each item on 2026-12-23:

- **Response time.** Decided (OQ-073): staff handle every report within 48 hours; the team is alerted when one has waited 24 hours. **Built** (F-004 T103): `reports.OverdueReports` on `/metrics`, alerted above 0, and the commitment in DEPLOYMENT.md 7.7. Still to do at submission: state the 48 hours in the App Review notes.
- **Terms of use accepted before chatting.** Decided (OQ-078): short terms (no abuse, no inappropriate content), in Arabic and English, accepted at sign-up; the version and time are stored on the account; existing accounts are asked once. Karim: "اعملها طبعا". **Built** (F-001 T161, ADR-043, migration `000042`): the terms screen comes before the profile form at sign-up and is shown once to older accounts.
- **Published contact.** Still open: it waits for the app name, domain and contact email, with the privacy policy (T155, SP-008).
- **Store category and child safety standards.** Decided (OQ-074): **Education** on both stores. Karim: "أكيد تعليم". The T102 review applied Google's child safety standards to Social apps; under Education they do not apply by category. The report sheet still serves as the in-app route for any abuse, and how staff handle abuse material in DEPLOYMENT.md 7.7 stays to be written before submission.
- **Reports outside chat.** Decided (OQ-075) and **built** (F-004 T104): the circle member list and the live room's people list offer report and block for each other person, with the same sheet and rules. A person can still be reported only while both share a circle.
- **Reports and erasure.** Decided (OQ-077) and **built** (F-004 T105, migration `000041`, ADR-042 amendment): a report stays for staff when its reporter is erased, without their ID or note; reports about an erased person are still deleted. Checked first against OQ-056, OQ-069, OQ-071, OQ-072, ADR-024, ADR-035 and ADR-042, as Karim asked: no conflict.
- **Filtering objectionable content (Apple 1.2).** There is no word filter. What limits content, for the App Review notes: only circle members can post; direct messages exist only between people who share a circle; a teacher can make a circle accept members only on approval (ADR-039); teachers and supervisors delete group messages and remove members; blocking hides a person's messages from the blocker; app staff can remove a reported message, warn the person, and close the account (F-022, DEPLOYMENT.md 7.7). Whether a server word list is also wanted is for Karim; not decided.
- **Join requests.** Recorded (OQ-076): no limit on asking, withdrawing and asking again; only a decline makes the person wait 24 hours. Karim: "ممكن يطلب ويمسح براحته". No code change.

---

## SP-013: Microphone and listening while the phone is locked (Android)

**Question.** F-020 FR-017a keeps listening, and a microphone the person opened, running while the phone is locked or another app is on screen. What does Google Play require? Android only; the iPhone is deferred.

**Rules found (2026-12-23; read again on 2026-12-24 for the notification's button).**
- Types: `mediaPlayback` is to "continue audio or video playback from the background"; `microphone` is to "continue microphone capture from the background, such as voice recorders or communication apps"; `phoneCall` is to continue a call "using the ConnectionService APIs" and needs `MANAGE_OWN_CALLS` or the dialer role (D-TYPE).
- Use: the service must serve a core feature, be started by the user or noticeable to them, be stoppable by them, and run only as long as needed (G-DNA).
- Declaration: for each type, a description, the effect on the user if the system defers or interrupts the task, a use case (it can be typed by hand), and a video link showing the steps that start the feature (G-FGS).
- Disclosure: where use may be outside what the person expects, "for example, if data collection occurs in the background when the user is not engaging with your app", the app itself must say what is collected and why, immediately before the permission request, and get a clear consent action (G-UD).
- Data safety: audio processed only in memory must still be entered in the form, but is not shown on the listing (G-DS).
- Notifications refused: a foreground service does not need the permission; the person still sees the app in the Task Manager, but not in the notification drawer (D-NOTIF). Stop there ends the whole app (D-STOP). Android 12 and later show a microphone icon in the status bar (D-MIC).
- Wake locks: more than 2 hours in 24 hours counts as excessive; more than 5% of sessions over 28 days can lower visibility on Play. Locks made by the audio system are exempt (D-VIT), and apps using the media APIs "shouldn't need to acquire wake locks directly" (D-WL).

**Halaqaty today.**
- **Types: Meets.** Listening uses `mediaPlayback`; `microphone` is added only while it is open, and only from the screen. **Review risk:** Google's form lists internet calls under `phoneCall`, and the only listed microphone use case is background audio access, with voice commands and recording as examples. Type the use case by hand. Starting the service on screen also fits the Android 17 audio limits (D-A17).
- **Stopping: Meets.** The person closes the microphone on the session page, which the notification's button opens (Karim, 2026-12-24); leaving, removal, session end, lost audio and swiping the app away stop the service.
- **Disclosure: Meets** since 2026-12-24 (F-001 T174). Before the first live microphone use, and before the system prompt, a screen says who hears the person, that it continues on lock or in another app, and that nothing is recorded, with a button to agree. Members who already gave the permission see it once too, and it comes back before the phone asks again after a refusal. Before an iPhone release, change the sentence about the locked phone: there the microphone closes.
- **Notifications refused: Partly** (my reading). The microphone stays open on lock (Karim, 2026-12-23). Google does not need the notification, but the app itself then shows nothing. Items 1 and 3 below close this.
- **Wake lock: Partly.** The name, the six-hour limit and the release are right. The lock is our own (`halaqaty:liveRoom`), so it is probably not exempt, and it is held for the whole session. Members with over 2 hours of sessions a day would count as excessive.
- **Privacy policy:** none yet (SP-008).

**Play Console text (draft).**

| | `mediaPlayback` | `microphone` |
|---|---|---|
| Use case | Media playback | Typed by hand: "Live group voice session: the user's open microphone continues in the background" |
| Description | "The user joins a live Quran circle and hears the other participants. Listening continues when the screen is locked or another app is open, until the user leaves or the session ends." | "In a live Quran circle, the user opens the microphone in the app to recite to the group. It stays open when the screen is locked or another app is open, until the user closes it, leaves, or the session ends, or it is muted or interrupted. When notifications are allowed, an ongoing notification shows its state. Its button opens the session page, after the phone's unlock if it is locked, and opens or closes the microphone there. The app never opens the microphone without the user's press. After a short connection loss it returns as the user left it." |
| If deferred | "The user joins but hears nothing." | "The user recites and nobody hears them." |
| If interrupted | "The user misses part of the live session, which cannot be replayed." | "The recitation is cut off and the teacher cannot correct it." |
| Video | Join a session, hear someone, lock the phone, audio continues, show the notification, leave, notification gone | Tap the microphone, disclosure, permission, speak, lock the phone, a second phone still hears; expand the notification, close, unlock, closed on the session page; lock again, open, unlock, and a second phone hears |

**Recommendation.**
1. Done 2026-12-24: before the first microphone request, a short screen with a button to agree. Draft: "Halaqaty sends your voice to the people in your session so they can hear your recitation, even when the phone is locked or another app is open, until you turn the microphone off." People who already gave the permission see it once too.
2. Before release: the declaration and two videos; the same facts in the privacy policy (SP-008), with the sentence "Your microphone may stay on while the phone is locked or another app is open, until you close it, leave, or the session ends."; Data safety: voice or sound recordings, collected, for app functionality. Stored voice messages mean this type cannot be declared as only ephemeral.
3. Should: when notifications are off, say so in the room when the microphone opens, with a link to turn them on.
4. Should: test whether the wake lock is needed while audio plays or the microphone is open, hold it only where it is, and watch Android vitals during testing.

**Can't verify.** Whether reviewers accept the typed use case; the required video hosting (G-FGS does not say; use a link that opens without sign-in); whether Android vitals exempts our lock while audio plays.

**Input needed.** Flutter engineer: items 3 and 4.

**Status.** Open. Karim decided the behaviour itself on 2026-12-23 (FR-017a), also when notifications are off. Nothing else in this entry's recommendation is decided.

---

## SP-014: Staff share a report picture about a student

**Question.** F-011 lets a teacher or supervisor hand a picture with a student's name, the circle's name, the session's day, attendance, recitations, grades, next assignment, and any words the staff member adds about the student to another application, such as WhatsApp. Does this change the store answers?

**Rules found (G-DS and A-PRIV, read 2026-12-26).**
- Google: "sharing" is transferring user data collected from the app to a third party. A transfer "based on a specific user-initiated action", where the user reasonably expects it, need not be declared as sharing. Data processed only on the device is not "collected".
- Apple: "collect" means sending data off the device so that the developer or its partners can access it. Data processed only on the device is not collected. The page does not mention the share sheet.

**Halaqaty today. Meets both.** Staff choose the student, see the picture, and press Share each time. The picture is drawn on the phone and never sent to our server. The app asks for no new permission and stores no parent contact. The temporary file is in the app's private cache, readable only by the application the person picks. It is deleted ten minutes later if the app is running, otherwise the next time the app is opened after that, and at sign-out. The privacy policy (section 5) and a fixed line on the circle page tell the student.

**Release form.** Data safety: no new "collected" entry, and nothing under "shared" for this feature. Apple privacy labels: no change.

**Review risk (my reading).** The person who shares is staff, and the data is about a student who may be a minor. Neither page treats this case by itself; the notice, the privacy text and the "parent only" sentence are the mitigation.

**Outside this file.** Whether privacy law asks for more is a legal question for Karim, with the legal review of the privacy policy (F-001 T155).

**Status.** Built; no store question left open.

---

## Notes

- OQ-056 in MVP_DECISION_REGISTER.md still says "Not implemented" for closure, while the 30-day erasure is built. T138 of F-001 updates it; this file does not.
- Target API level: new apps and updates must target Android 16 (API level 36) from 2026-08-31 (G-API). The app uses `flutter.targetSdkVersion`; check the built value before the first submission.
