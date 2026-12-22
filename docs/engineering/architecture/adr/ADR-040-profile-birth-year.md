# ADR-040: Birth Year in the Profile

**Status:** Proposed. Karim decided the product rule on 2026-12-22 (OQ-069), and the same day made the age check exact to the day (method A: the app asks the full date of birth, the server keeps only the year). Backend (migration `000035`, `birth_date` on `PUT /auth/me`) and app (date of birth in the profile form, gentle message under 13) are built (F-001 T150, 2026-12-22). The completion gate (decision 7) closes the gap a security review of PR 51 found: the check ran only if the person chose to open the profile form.
**Date:** 2026-12-22
**Decider:** Karim (product owner)

## Context

Halaqaty is for people aged 13 and over for now (OQ-069, SP-010 in `docs/engineering/compliance/STORE_POLICY_REVIEW.md`). That keeps the first release out of the Google Families policy, the Apple Kids Category and children's-privacy laws, while chat and live audio connect students with adults who are not their parents. Karim chose to ask for the birth year at sign-up and store it ("هنعدل قاعدة البيانات ونضيف فيها سنة الميلاد ونحفظها"), instead of a confirmation checkbox. Sign-up ends with the first profile completion, `PUT /auth/me`; there is no separate sign-up form on the server.

## Decision

1. **One nullable column.** Migration `000035` adds `profiles.birth_year SMALLINT NULL` with `ck_profiles_birth_year CHECK (birth_year BETWEEN 1900 AND 2100)`. The check only keeps impossible years out; a check cannot use the current date. The column stays nullable; the API requires the year at sign-up. Existing accounts are test accounts and are filled by a one-off data update, not by the migration.
2. **Full date asked, year kept.** The request carries the full date of birth, `birth_date` (`YYYY-MM-DD`), so the age is checked to the day. The server stores only its year in `birth_year`; the date itself is never stored, logged or returned. Karim, 2026-12-22: "أكيد باليوم" (exact to the day, not by year) and "أيوه، طريقة أ" (method A: ask the full date, keep the year). The first version took a year only; it let some 12-year-olds in (see decision 3), which Karim did not accept.
3. **Age rule, exact to the day.** The service takes the current date in UTC. A `birth_date` that is not a real `YYYY-MM-DD` date, is after today, or is before 1900 is a field error (`400 ERR_VALIDATION_FAILED`, field `birth_date`). The person is 13 from their 13th birthday: someone born on 2013-06-01 is accepted from 2026-06-01 (UTC). A 29 February birthday is reached on 1 March in years without 29 February. Before that day the request is refused with `422 ERR_BELOW_MINIMUM_AGE` and nothing from it is stored. This refusal comes before field errors, so a child is not asked to fix other fields first. The app applies the same rule before sending, so the gentle message shows at once; the server decides.
4. **When it is asked.** The first completion requires `birth_date`, with `full_name` and `country`. A request with only `preferred_language` still needs nothing (FR-012). Other edits do not require it. The person can change it later by sending a new `birth_date`, under the same rule. The old `birth_year` request field is gone (an unknown field is a `400`); all current accounts are test accounts, so no compatibility path is kept (Karim, 2026-12-22). Accounts without a birth year are held on the completion form by decision 7; all current accounts are test accounts and get a year by a one-off data update, not by code (Karim, 2026-12-22).
5. **Who sees it.** Only the owner sees the stored year (`birth_year`): `GET /auth/me`, the `PUT /auth/me` response, and the `user` in session responses. It is not in any circle, member, chat, session or progress projection.
6. **Erasure.** It is profile data (OQ-056). Erasure deletes the profile row; with a kept name (FR-055) it sets `birth_year` to null. The erasure inventory test lists it.
7. **Nothing before the date of birth.** A profile is complete when `profiles.completed_at` and `profiles.birth_year` are both set; the first successful completion sets both.
   - **App.** While the signed-in user has no `birth_year`, every authenticated route leads to the completion screen (`/complete-profile`): the profile form without links into the app, with closing the account and signing out still there. A successful save opens home. An under-13 refusal keeps the person on the form with the gentle message. If the profile cannot be read at start (offline), the app does not hold the person back; the server still refuses.
   - **Server.** Every operation that makes the caller a circle member refuses an incomplete profile with `403 ERR_PROFILE_INCOMPLETE`: `createCircle`, `joinCircle` (invite code or link), `joinPublicCircle` and `acceptCircleInvitation`; `AddStudentMember` checks the same. The check runs in the membership transaction, after the user lock. A backup supervisor named at creation whose profile is incomplete is refused like an unknown account (`400`, field `backup_supervisor_user_id`), so the creator learns nothing about another person's profile.
   - **Why membership is enough.** Circle chat, direct messages (they need a shared circle), live sessions, the queue, schedules and progress all require circle membership, so no other endpoint is gated and there is no global middleware. Reading one's own profile, notifications and invitations, closing the account and signing out stay open.
   - **Existing members.** A member who joined before this gate and has no birth year keeps the membership; the app holds them on the completion form until they give the date. All such accounts are test accounts (decision 4).

## Consequences

- **App.** The profile form asks the date of birth in three small fields, day, month and year (Arabic digits accepted), and sends `birth_date`. It is required while no year is stored; afterwards the form shows the saved year and the date may stay empty, since the server cannot give the full date back. Under 13 the app shows the gentle message without sending, and the save stays refused. Release the app and this backend together.
- **Refused child.** The refusal stores nothing, but the account created at registration (Firebase identity, email) stays, incomplete. The app keeps it on the completion form with the message, and the server refuses it every circle (decision 7); it can still close the account. Removing such accounts automatically is not decided.
- **Changing to a date under 13.** A completed account that changes its date of birth to one under 13 is refused and keeps working with its stored year.
- **Privacy.** The full date passes through the request only. It is not written to the database, logs or responses, so a privacy policy that says "we keep your birth year" stays true; it should add that the full date is used only to check the age.
- **Rollout.** The column is additive and nullable, so the previous backend still runs on the new schema. The down migration drops the column and the stored years.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Confirmation checkbox ("I am 13 or older") | Karim chose to store the year. |
| Store the full date of birth | More personal data than the rule needs: checking to the day needs the date once, not afterwards. |
| Year only (first version) | Lets someone in up to a year before their 13th birthday; Karim wants the rule exact to the day. |
| Ask the month as well and check by month | Still not exact to the day; Karim chose the full date (method A). |
| Column on `users` | The year is profile data and goes with the profile at erasure. |
| Check against the current year in the database | A check constraint must not depend on the current date; the service owns the rule. |
