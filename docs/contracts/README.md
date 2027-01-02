# API Contracts

This directory contains the machine-readable and human-readable API contracts for Halaqaty.

## Contents

| File | Description |
|------|-------------|
| `openapi.yaml` | OpenAPI 3.0 specification for the REST API (`/api/v1/*`) |
| `ws_events.md` | WebSocket event catalogue (client ↔ server real-time events) |

## Principles

- **REST API** handles all CRUD operations and non-real-time commands (create circle, join queue, update profile, etc.).
- **WebSocket** handles low-latency real-time events (queue position updates, turn notifications, session state changes, chat delivery).
- Flutter Firebase Auth owns registration, sign-in, passwords, and ID-token refresh.
  The backend never accepts passwords or returns Firebase tokens. `POST /auth/register`
  and `POST /auth/sessions` require only a Firebase ID token; all other REST endpoints
  also require the opaque `X-Halaqaty-Session-ID` for the current backend device session.
- WebSocket connections are authenticated via a short-lived token exchanged over REST before the WS handshake.

## Base URL

| Environment | Base URL |
|-------------|----------|
| Production | `https://api.halaqaty.app/api/v1` |
| Staging | `https://staging.api.halaqaty.app/api/v1` |
| Local dev | `http://localhost:8080/api/v1` |

## Versioning Policy

- Current API version: **v1**
- Breaking changes require a new version prefix (`/api/v2/`).
- Non-breaking additions (new optional fields, new endpoints) do not require a version bump.
- Deprecated fields are marked in `openapi.yaml` with `deprecated: true`. A deprecated request field is still accepted.

### Old versions of the app

People keep an installed app for months after a server update, and a web page can stay open for days. So within `/api/v1`:

1. **Never remove or rename a request field that was accepted, and never make an optional one required.** The server refuses fields it does not know, so removing one breaks every installed app that still sends it. Accept it and ignore it instead.
2. **Never remove or rename an answer field that an app reads**, and never start sending `null` where the contract did not allow it.
3. **Add a new value to a list (a status, a role, a message type) only when the apps already cope with it.** Both apps read a value they do not know as "unknown": it is shown as "Unknown", it never fails the list around it, and an unknown role gives no more rights than a student has. A new list needs the same in both apps before the server sends it: `byNameOr` in `mobile/lib/core/server_value.dart`, `unknownText` in `frontend/src/i18n/locale.tsx`.
4. **When an old version cannot continue anyway, stop it by name.** Set `MIN_APP_BUILD` on the server to the oldest build number that still works ([steps](../engineering/deployment/DEPLOYMENT.md#stopping-an-old-version-of-the-app)).

Every answer of the API, errors included, carries `X-Halaqaty-Min-App-Build` with that number; `0`, the default, stops no version. The server refuses nothing because of it: the mobile app compares the number with its own build and shows a page that asks for the update, where signing out and closing the account stay possible. The web app does not use it; when a page file of an older version is gone, it offers a reload.

## How to Use

The canonical lint target is `make api-lint` (defined at repo root), which runs Spectral against this spec using `.spectral.yaml`:

```bash
make api-lint                    # lint docs/contracts/openapi.yaml with Spectral
```

To run Spectral directly (same command the Makefile invokes):

```bash
spectral lint docs/contracts/openapi.yaml
```

> **Note:** Go handlers are hand-written and centralized in `backend/cmd/api/routes.go` (see `AGENTS.md`). There is no OpenAPI → Go codegen pipeline.

## Error Codes

Most error responses follow this JSON envelope:

```json
{ "error": { "code": "ERR_...", "message": "human readable", "fields": { "field": "reason" } } }
```

All error paths, including request timeouts, use the JSON envelope above.

| Code | HTTP Status | Meaning |
|------|-------------|---------|
| `ERR_UNAUTHORIZED` | 401 | Missing, invalid, or expired Firebase ID token |
| `ERR_SESSION_MISSING` | 401 | `X-Halaqaty-Session-ID` header absent |
| `ERR_SESSION_NOT_FOUND` | 401 | Session ID does not exist |
| `ERR_SESSION_EXPIRED` | 401 | Session exceeded inactivity (30d) or absolute (90d) TTL |
| `ERR_SESSION_REVOKED` | 401 | Session was explicitly revoked via logout |
| `ERR_SESSION_USER_MISMATCH` | 401 | Session belongs to a different Firebase identity |
| `ERR_FORBIDDEN` | 403 | Authenticated but lacks the required circle role |
| `ERR_GOOGLE_EMAIL_CHANGED` | 403 | The Google account used has another email than the sign-in identity |
| `ERR_ACCOUNT_NOT_REGISTERED` | 404 | A valid sign-in at `POST /auth/sessions` with no account yet |
| `ERR_NOT_FOUND` | 404 | Referenced resource does not exist |
| `ERR_CONFLICT` | 409 | Resource already exists (e.g. duplicate email from a different Firebase UID) |
| `ERR_CIRCLE_SESSION_ACTIVE` | 409 | The circle cannot be archived while it has an active session |
| `ERR_CIRCLE_OWNER_LEAVE` | 409 | The circle's owner cannot leave until the circle is transferred to someone who accepts, or archived (OQ-006) |
| `ERR_CIRCLE_OWNER_PROTECTED` | 409 | Nobody can demote or remove the circle's owner; ownership moves only by an accepted transfer (OQ-006) |
| `ERR_CIRCLE_LAST_TEACHER` | 409 | The last teacher cannot leave until another teacher accepts an invitation, or the circle is archived |
| `ERR_VALIDATION_FAILED` | 400 | Request body or parameters failed validation; `fields` map contains per-field messages |
| `ERR_RATE_LIMIT_EXCEEDED` | 429 | Per-IP or per-user request budget exhausted |
| `ERR_REQUEST_TIMEOUT` | 503 | Handler exceeded the configured per-request timeout. The work may still have finished: a client treats it as a lost answer |
| `ERR_INTERNAL_SERVER_ERROR` | 500 | Unexpected server error |
| `ERR_UPLOAD_TOO_LARGE` | 413 | Upload exceeds its size limit |
| `ERR_UNSUPPORTED_MEDIA_TYPE` | 415 | Upload type is not allowed |
| `ERR_SERVICE_UNAVAILABLE` | 503 | A dependency failed temporarily, or the sign-in could not be checked. The session is not refused: the client stays signed in |
| `ERR_MEDIA_UNAVAILABLE` | 503 | The session media service is unreachable |
| `ERR_QUEUE_NO_WAITING_ENTRY` | 409 | Advance found no waiting entry |
| `ERR_QUEUE_ENTRY_RECITING` | 409 | The entry is currently reciting |
| `ERR_QUEUE_ENTRY_TERMINAL` | 409 | The entry is already completed, skipped, or opted out |
| `ERR_QUEUE_ROUND_FINALIZED` | 409 | The round accepts no more changes |
| `ERR_QUEUE_VERSION_CONFLICT` | 409 | `expected_version` does not match the current queue version |
| `ERR_QUEUE_INVALID_TRANSITION` | 409 | The status change is not allowed |
| `ERR_QUEUE_DUPLICATE_COMMAND` | 409 | The idempotency key was used for a different command |
| `ERR_QUEUE_INVALID_ENUM` | 422 | Unsupported queue option |
| `ERR_QUEUE_INVALID_RANGE` | 422 | Not a valid Surah and Ayah range |
| `ERR_QUEUE_INVALID_ORDER` | 422 | The ordered IDs do not match the candidates |
| `ERR_QUEUE_INVALID_GRADE` | 422 | Not one of the five grades |
| `ERR_QUEUE_INVALID_NOTE` | 422 | The note is longer than 500 characters |

Registration with an already-provisioned Firebase identity returns **409** with a valid `BackendSessionResponse` body (idempotent replay treated as success by the mobile client). Registration with a different Firebase UID but a conflicting email returns **409** with `ERR_CONFLICT` and no session body.

Only registration is idempotent, keyed by the Firebase identity. Clients must not automatically retry `POST /auth/sessions`, because each successful request intentionally creates a separate device session.

## Related Documents

- [ARCHITECTURE.md](../engineering/architecture/ARCHITECTURE.md) — Database schema, security model, LiveKit integration
- [DEVELOPMENT.md](../../DEVELOPMENT.md) — Development workflow, branching, and agent collaboration
- [TESTING_STRATEGY.md](../engineering/development/TESTING_STRATEGY.md) — How contracts are tested
