# Contract Proposal: Sign-In

Goes into `docs/contracts/openapi.yaml` first (T005). No WebSocket change.

## Changed: `POST /auth/register`, `POST /auth/sessions`, `POST /auth/reactivation`

| Status | Code | When |
|---|---|---|
| `403` | `ERR_EMAIL_NOT_VERIFIED` (new) | The token is valid and its email is missing or not confirmed. Checked before any account is looked up, so nothing about the account is said |

`POST /auth/sessions` also:

| Status | Code | When |
|---|---|---|
| `404` | `ERR_ACCOUNT_NOT_REGISTERED` (new) | Valid token, confirmed email, and no account for this identity. An email closed by staff keeps `ERR_ACCOUNT_CLOSED_BY_STAFF`; an erased account whose identity still exists keeps `401` |

An older app shows its general error for both. All apps are released together, and there are no users yet.

`POST /auth/closed-account/deletion` is unchanged.

## New: `POST /auth/logout-all`

Operation `logoutAllDevices`. Needs the bearer and `X-Halaqaty-Session-ID`. Limited per user like its neighbours.

Request: `{"confirm": true}`

| Status | When |
|---|---|
| `204` | Older sign-ins, all sessions and all push tokens of the person are gone, the caller's too |
| `400` | `confirm` is missing or false |
| `401` | As everywhere |
| `503` | Firebase did not confirm, or our part failed. Safe to send again while the session lives |

The audit log gets one event with the user ID, without an email or a device.
