# Quickstart: 001-auth-roles-profile

1. Treat `docs/contracts/openapi.yaml` as the canonical contract. Keep the feature contract synchronized; run `make api-lint` (or `spectral lint docs/contracts/openapi.yaml`) before coding.
   - Ensure `UpdateProfileRequest.display_name` in the feature contract is constrained to `minLength: 2` and `maxLength: 100`.
2. Apply the next additive migration after `000010`; verify an upgrade from a database containing `000010` and a fresh-schema migration. Do not edit an already-applied migration.
3. Implement Firebase bearer verification first, then require a matching `X-Halaqaty-Session-ID` on every protected endpoint except `POST /auth/register` and `POST /auth/sessions`.
4. Implement circle creation and role changes as database transactions with locked membership rows; emit audit events and preserve the final-teacher invariant.
5. In Flutter, use Firebase SDK sign-up/sign-in and secure storage for the backend session ID; obtain a fresh Firebase ID token for each protected request and clear local session state on `401`.
6. Run Go unit, integration, and contract tests; Flutter widget and integration tests; then `make api-lint`, Go formatting/lint, Flutter analyze/format, and secret scanning.

## Account-closure scenarios (2026-12-20)

Tests move the clock by setting `deleted_at` and `erase_after`, never by waiting. `CQ` numbers are used in `tasks.md`.

| ID | Scenario | Expected |
|---|---|---|
| CQ1 | Student deletes after reauthentication | All devices lose access; date is closure + 30 days; data unchanged |
| CQ2 | Missing confirmation, stale, future, or missing `auth_time` | `400` or `401`; nothing changes |
| CQ3 | Closing while present in a live session, in any circle | `409`; nothing changes |
| CQ4 | Member list, search, roster, queue, reminders, private message, and capacity with a closed student | Absent, not reachable, and not counted; history keeps the display name until erasure |
| CQ5 | Deactivate, move one year, run the worker | Nothing erased; Firebase is never called |
| CQ6 | New sign-in to a deactivated account | Restored, with a session |
| CQ7 | Session request with a token from before the closure | Refused; still closed |
| CQ8 | New sign-in while waiting for erasure | `403` with the date; still closed |
| CQ9 | Restore on day 29 | Everything in FR-032 matches; ownership and archives do not return |
| CQ10 | Restore at the exact date and after it | Refused, also before the worker runs |
| CQ11 | Transfer to a teacher, and to a supervisor | Owner changes at once; supervisor becomes teacher; former owner stays teacher |
| CQ12 | Refuse, cancel, expire at 7 days | Circle is unsettled; a new request is possible |
| CQ13 | Accept after the recipient left, was demoted, or closed; after archive; after the owner changed; twice; by someone else | Refused; ownership unchanged |
| CQ14 | Request to a student, a non-member, oneself, or a closed account; by a non-owner | Refused |
| CQ15 | Close with one transferred and one archived circle | All or nothing; one notice for each member of the archived circle |
| CQ16 | Close with an active session in an owned circle led by someone else | `409`; nothing changes |
| CQ17 | Archive list missing, with an extra circle, or stale | `400` when missing, otherwise `409`; nothing changes |
| CQ18 | 100 runs each of closure against session start, membership change, acceptance, restore, worker, and a second owner | No hang; no mixed state |
| CQ19 | Erasure with all services working | SC-009 search finds nothing |
| CQ20 | Firebase down, then storage down, then a crash after each step | Steps finish on retry; account stays closed |
| CQ21 | One account always fails | Others finish; the metric shows the overdue one |
| CQ22 | Old token after erasure; new registration with the same email | Old token refused; new account is empty |
| CQ23 | Upgrade a database that has old closed accounts and excuse reasons | Not restorable; messages erased; open accounts untouched |
| CQ24 | Owner or staff closure before the gate opens | `409`, as today |
| CQ25 | Logs, metrics, audit, and push text for every case | No email, name, token, message, or circle name |
| CQ26 | Full mobile journey in Arabic and English, large text, screen reader | Date, kept data, and choices are clear; nothing is said to be deleted early |
| CQ27 | Restore a backup taken before an erasure | The erased account is erased again before opening, with the same answer about the name |
| CQ28 | A person who graded others deletes without answering the name question; a person who graded nobody deletes | `400`, nothing changes; no question |
| CQ29 | Erasure after agreeing | Students still see the display name; nothing else in FR-045 remains |
| CQ30 | Erasure after refusing, for a student, and for an old closed account | "Deleted user" everywhere; no user ID in any response; absent from staff lists; the notes they wrote remain; notes about them are gone |
| CQ31 | Register with a token checked just before the identity was deleted | Refused; no account is created |
| CQ32 | Sign-up in Arabic and English | The notice about a teacher's name is shown before submitting |
