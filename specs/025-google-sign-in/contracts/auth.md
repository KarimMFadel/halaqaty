# Contract Proposal: Sign-In

In `docs/contracts/openapi.yaml` since 2027-01-02 (T005). Built except `ERR_EMAIL_NOT_VERIFIED` (T029). `ws_events.md` says what happens to an open connection.

## Changed: `POST /auth/register`, `POST /auth/sessions`, `POST /auth/reactivation`

| Status | Code | When |
|---|---|---|
| `403` | `ERR_EMAIL_NOT_VERIFIED` (new) | The token is valid and its email is missing or not confirmed. Checked after the shape of the request and before any account is looked up, so nothing about the account is said |
| `401` | `ERR_UNAUTHORIZED` | Also: the way used is no longer connected, or the person signed in before Firebase last ended the account's sign-ins, checked before and after the session is stored |
| `403` | `ERR_GOOGLE_EMAIL_CHANGED` (new) | The Google account used has another email than the identity |
| `503` | `ERR_SERVICE_UNAVAILABLE` | Firebase did not answer the second check. The new session was revoked |

`POST /auth/sessions` also:

| Status | Code | When |
|---|---|---|
| `404` | `ERR_ACCOUNT_NOT_REGISTERED` (new) | Valid token, confirmed email, and no account for this identity. An email closed by staff keeps `ERR_ACCOUNT_CLOSED_BY_STAFF`; an erased account whose identity still exists keeps `401` |

`POST /auth/reactivation` keeps `401` for an unknown identity. After a `503` from it the account may already be open: the app then calls
`POST /auth/sessions` once, also when a repeat answers `409`. `POST /auth/register` keeps `409` with a session for a repeat, and `409`
`ERR_CONFLICT` without one when the email belongs to another account.

An older app shows its general error for the new codes. There are no users yet.

`POST /auth/closed-account/deletion` is unchanged.

## New: `POST /auth/logout-all`

Operation `logoutAllDevices`. Needs the bearer and `X-Halaqaty-Session-ID`. Limited per user. Uses the plain session check, so that it can be repeated.

Request: `{"confirm": true}`

| Status | When |
|---|---|
| `204` | Older sign-ins, all sessions and all push tokens of the person are gone, the caller's too |
| `400` | `confirm` is missing or false |
| `401` | As everywhere |
| `503` | Firebase did not confirm, or our part failed. Older sign-ins may already have ended. Safe to send again with the same token |

The audit log gets one event for success and one for a partial failure, with the user ID and the kind of failure only.
