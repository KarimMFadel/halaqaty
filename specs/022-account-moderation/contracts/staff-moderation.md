# Contract: F-022

Merged into `docs/contracts/openapi.yaml`, which is the source of truth. All dates are RFC 3339 UTC. Errors use the usual body `{"error":{"code","message"}}`.

## App staff (bearer + backend session + `is_staff`; otherwise `403 ERR_FORBIDDEN`)

### `GET /staff/reports?status=open|reviewed&cursor=&limit=`

`status` defaults to `open` (oldest first); `reviewed` is newest first. `limit` 1–50, default 20.

```json
{"data":[{"id":"uuid","created_at":"…","reason":"spam|harassment|inappropriate|other","target":"message|person",
"reported":{"user_id":"uuid","display_name":"string|null"},
"reporter_role":"teacher|supervisor|student|null","outcome":"dismissed|warned|closed|removed|null"}],"next_cursor":"string|null"}
```

`reporter_role` is the role when they sent the report. It is null for a report older than this feature.

### `GET /staff/reports/{reportId}` → `200`, `404`

```json
{"id":"uuid","created_at":"…","reason":"…","target":"message|person","note":"string|null",
"reporter":{"user_id":"uuid","display_name":"string|null"},"reporter_role":"…|null",
"reported":{"user_id":"uuid","display_name":"string|null"},
"message":{"id":"uuid","type":"text|voice|image|file","content":"string|null","sent_at":"…","deleted":false,
 "media_url":"string|null","file_name":"string|null","mime_type":"string|null"},
"outcome":"…|null","reviewed_at":"…|null",
"history":[{"id":"uuid","kind":"warning|closure","reason":"…","explanation":"…","created_at":"…","expires_at":"…|null",
 "counts":true,"reversed_at":"…|null","from_this_report":false}],
"other_reports":0,"owned_circles":0,"can_warn":true,"can_close_for_repeat":false}
```

`reporter` and `message` are null when absent. `counts` is true for a warning in force and for a closure in force. `other_reports` counts other reports about the person. `can_warn` is false when the person is app staff or already closed by staff.

### `POST /staff/reports/{reportId}/decision` → `200` with the same body as `GET`

```json
{"decision":"dismiss|warn|close|remove","reason":"spam|harassment|inappropriate|impersonation|sexual_content|threats|child_safety|other","explanation":"10–500 characters","remove_message":false}
```

`dismiss` and `remove` send only `decision`. `remove` deletes the reported message and decides nothing about the person, so it also works when the account is already closed. On a reviewed report it keeps the outcome; a report about a person gets `422`. A closure with `remove_message` deletes the messages of every open report about the person. Errors: `404`; `409 ERR_REPORT_REVIEWED`; `409 ERR_CLOSURE_NEEDS_WARNING` (not serious and no repeat after a counting warning); `409 ERR_STAFF_ACCOUNT` (the person is app staff); `409 ERR_ACCOUNT_CLOSED_BY_STAFF` (already closed); `422`.

### `POST /staff/account-actions/{actionId}/reversal` → `204`

`{"note":"3–500 characters"}`. Errors: `404`; `409 ERR_ACTION_NOT_REVERSIBLE` (already reversed or erased); `422`.

## The person

### `GET /users/me/warnings` → `{"data":[{"id","reason","explanation","created_at","expires_at","acknowledged_at":null,"owned_circles":0}]}`

Warnings that still count, newest first. `owned_circles` is the number of active circles the person owns now.

### `POST /users/me/warnings/{warningId}/acknowledgement` → `204`, `404`

Repeating it succeeds.

### `is_staff` (boolean) is added to `UserProfile`, for the account owner only.

## Sign-in to an account closed by staff

`POST /auth/sessions`, `/auth/reactivation` and `/auth/register` answer `403`:

```json
{"error":{"code":"ERR_ACCOUNT_CLOSED_BY_STAFF","message":"…"},"reason":"…","explanation":"…","closed_at":"…","erase_after":"…|null","preferred_language":"ar|en"}
```

A field without a value is left out. An email kept by fingerprint gets the same code with only `error`, at registration and at sign-in.

### `POST /auth/closed-account/deletion` (bearer only, revocation checked)

`{"confirm":true}` → `202 {"status":"pending_deletion","erase_after":"…"}`. A repeat returns the same date. `409 ERR_CONFLICT` when the account is not closed by staff. `401` when there is no such account or the sign-in is older than five minutes.

## Notifications

| Type | To | `source_ref.type` | Configurable |
|---|---|---|---|
| `report_received` | App staff | `report` | No |
| `account_warning` | The person | `account_action` | No |

Titles and bodies name nobody and give no reason.
