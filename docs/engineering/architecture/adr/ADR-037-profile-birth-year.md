# ADR-037: Birth Year in the Profile

**Status:** Proposed. Karim decided the product rule on 2026-12-22 (OQ-069). The backend part (migration `000033`) and the app part (year of birth in the profile form, gentle message under 13) are built (F-001 T150, 2026-12-22). Karim accepts or changes decision 3.
**Date:** 2026-12-22
**Decider:** Karim (product owner)

## Context

Halaqaty is for people aged 13 and over for now (OQ-069, SP-010 in `docs/engineering/compliance/STORE_POLICY_REVIEW.md`). That keeps the first release out of the Google Families policy, the Apple Kids Category and children's-privacy laws, while chat and live audio connect students with adults who are not their parents. Karim chose to ask for the birth year at sign-up and store it ("هنعدل قاعدة البيانات ونضيف فيها سنة الميلاد ونحفظها"), instead of a confirmation checkbox. Sign-up ends with the first profile completion, `PUT /auth/me`; there is no separate sign-up form on the server.

## Decision

1. **One nullable column.** Migration `000033` adds `profiles.birth_year SMALLINT NULL` with `ck_profiles_birth_year CHECK (birth_year BETWEEN 1900 AND 2100)`. The check only keeps impossible years out; a check cannot use the current date. The column stays nullable; the API requires the year at sign-up. Existing accounts are test accounts and are filled by a one-off data update, not by the migration.
2. **Year only.** No month or day. It is the least data that answers "13 or over", and it is what Karim chose.
3. **Age rule.** The service takes the current year in UTC. A year before 1900 or after the current year is a field error (`400 ERR_VALIDATION_FAILED`, field `birth_year`). If the current year minus the birth year is under 13, the request is refused with `422 ERR_BELOW_MINIMUM_AGE` and nothing from it is stored. This refusal comes before field errors, so a child is not asked to fix other fields first. With a year only, a person born late in the year of the limit is let in up to a year early (in 2026, someone born in December 2013 is accepted at 12). Refusing that year too would turn away every 13-year-old born after the current date. Karim may choose the stricter rule (refuse when the difference is 13 or less); it is a one-line change.
4. **When it is asked.** The first completion requires `birth_year`, with `full_name` and `country`. A request with only `preferred_language` still needs nothing (FR-012). Other edits do not require it. The person can change it later, under the same rule. There is no flow for accounts without a birth year: all current accounts are test accounts and get one by a one-off data update, not by code (Karim, 2026-12-22).
5. **Who sees it.** Only the owner: `GET /auth/me`, the `PUT /auth/me` response, and the `user` in session responses. It is not in any circle, member, chat, session or progress projection.
6. **Erasure.** It is profile data (OQ-056). Erasure deletes the profile row; with a kept name (FR-055) it sets `birth_year` to null. The erasure inventory test lists it.

## Consequences

- **App.** The profile form asks the year (four digits, Arabic digits accepted) and sends it with every save; under 13 it shows the gentle message and the save stays refused. Release the app and this backend together.
- **Refused child.** The refusal stores nothing, but the account created at registration (Firebase identity, email) stays, incomplete. The app shows the message; removing such accounts is not decided.
- **Changing to a year under 13.** A completed account that changes its year to one under 13 is refused and keeps working with its stored year.
- **Rollout.** The column is additive and nullable, so the previous backend still runs on the new schema. The down migration drops the column and the stored years.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Confirmation checkbox ("I am 13 or older") | Karim chose to store the year. |
| Full date of birth | More personal data than the rule needs. |
| Column on `users` | The year is profile data and goes with the profile at erasure. |
| Check against the current year in the database | A check constraint must not depend on the current date; the service owns the rule. |
