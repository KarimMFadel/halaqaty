# Security reviews of PR 41 (T093–T097 and the owner rule)

**Date:** 2026-12-22. Two independent agent reviews of PR 41, run by the main session. Karim decided on 2026-12-22 that documented independent agent review replaces his manual review for F-002 RBAC (register row "F-002 RBAC manual review").

| Review | Lens | Code reviewed | Verdict and score |
|---|---|---|---|
| A | Security, attacker | PR 41 up to `64475f4` | Not given to the implementing session |
| B | Architect and store compliance | PR 41 up to `64475f4` | Not given to the implementing session |

Fixes are in `d620803` (code and tests) and the docs commit that adds this file.

## Findings

| ID | Finding | Fix | Status |
|---|---|---|---|
| B-M1, A4 | Demoting or removing the owner, and accepting a teacher invitation when the owner was not a teacher, moved `teacher_id` to another teacher nobody had asked, against OQ-006 | `d620803`: 409 `ERR_CIRCLE_OWNER_PROTECTED` for demoting or removing the owner; `setPrimaryTeacher` deleted; the owner branch in `AcceptCircleInvitation` removed. Unit, contract and integration tests | Fixed |
| A2 | `CreateCircle` did not count the 10-circle limit for the creator or the backup supervisor | `d620803`: count after the user locks, `ErrCircleLimit` at 10. Unit and integration tests | Fixed |
| A3 | Leaving keeps the leaver present in an active live session, and their media token can work up to an hour | Not fixed here: it needs a change in `backend/internal/sessions`, which this PR may not touch. Recorded as F-002 T100 | Open (T100) |
| A5 | OpenAPI for leaving, removal and role change missed the answer for a non-UUID `circleId` and the new 409s | Docs commit: `400` (the role middleware answers 400, not 422) and the owner 409s added | Fixed |
| B-S1 | Several documents said the ownership transfer is not built, but it is | Docs commit: DECISIONS_AR, JOURNEY, JOURNEY_AR, register, ROLES, FEATURES | Fixed |
| B-S2 | The owner's leave dialog offers only archiving | Not added: the transfer screen in the app belongs to account closure, and a transfer picker in the circle screen is a new flow. The dialog text says to transfer or archive | Open, reported |
| B-S3 | The owner text said they could leave after archiving, but leaving an archived circle is refused | `d620803`: the text now says to transfer to a teacher or supervisor who accepts, or archive | Fixed |
| B-S4 | The old "last teacher needs a replacement" rule stayed as the main rule in several places | Docs commit: FEATURES, FEATURES_AR, ROLES, OQ-067, T095 | Fixed |
| B-S5 | Any member shares a link that joins at once; join approval is not built | Docs commit: SP-011 in `STORE_POLICY_REVIEW.md`, release gate before store submission | Open (T099) |
| Note | Invitations sent by someone who left stay pending | Not changed: accepting one is already refused, because the inviter must still be a member with the right role | Reported |

## Gates on `d620803`

Passed: Go unit, the full contract suite, the full Go integration suite on a throwaway database (one timing test, `TestModerationIntegration_ModerationRateLimit`, failed once in the full run and passed 3 of 3 alone), golangci-lint 2.12.2, gofmt, Spectral, gitleaks, `flutter analyze`, `dart format`, `flutter test test` (1699).

## Not verified

The Android emulator screenshot suites. The two reviews have not re-reviewed `d620803`.
