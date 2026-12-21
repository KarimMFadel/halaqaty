# API Documentation

REST API reference, endpoint specifications, request/response schemas, and authentication details.

> **OpenAPI contract:** [`docs/contracts/openapi.yaml`](../../contracts/openapi.yaml) — the authoritative machine-readable spec. All endpoints below are normative only when they match that file.

---

## Authentication Flow

Halaqaty uses **Firebase Auth for identity** and the **Go backend for authorization**. The two steps are distinct and both required.

### Overview

```
Flutter App                 Firebase Auth            Go Backend
    │                            │                        │
    │── signInWithEmail() ───────►                        │
    │◄── Firebase ID Token ───────                        │
    │                                                     │
    │── POST /api/v1/auth/sessions ───────────────────────►
    │   Authorization: Bearer <Firebase ID Token>           │
    │◄── 200 { "session_id": "<opaque id>", "user": {...} }│
    │                                                     │
    │── GET /api/v1/circles (Firebase token + session id) ►
    │◄── 200 { circles: [...] } ──────────────────────────│
```

### Step 1 — Firebase sign-in (client-side)

The Flutter client signs in with email and password through `firebase_auth`. Google and Apple sign-in are not built yet (OQ-059).

### Step 2 — Backend device session

The backend verifies the Firebase ID token and creates an opaque, durable session for
the current device. It does not receive a password, issue a Halaqaty JWT, or return a
Firebase refresh token:

```
POST /api/v1/auth/sessions
Authorization: Bearer <Firebase ID Token>
Content-Type: application/json

{ "device_name": "Karim's iPhone" }
```

**Success response (200):**
```json
{
  "session_id": "opaque-backend-session-id",
  "expires_at": "2026-05-01T10:00:00Z",
  "user": {
    "id": "uuid",
    "display_name": "Ahmad Al-Sayed",
    "email": "ahmad@example.com",
    "timezone": "Asia/Riyadh"
  }
}
```

**Errors:** see [Error Codes](../../contracts/README.md#error-codes).

### Step 3 — Authenticated requests

Include both credentials in every protected request:

```
Authorization: Bearer <Firebase ID Token>
X-Halaqaty-Session-ID: <opaque-backend-session-id>
```

The Go backend verifies the Firebase ID token and checks the backend session's user
binding, expiry, inactivity, and revocation on every request. Failure returns
`401 ERR_UNAUTHORIZED`.

### Token refresh

- Firebase tokens expire after **1 hour**. The Flutter client calls `user.getIdToken(refresh: true)` transparently.
- Firebase owns refresh-token rotation and reuse detection; Halaqaty has no refresh endpoint.
- **30-day inactivity logout**: the backend tracks `last_activity_at` per device session.
  An inactive or revoked session is rejected even if the Firebase ID token is still valid.

### Logout

```
POST /api/v1/auth/logout
Authorization: Bearer <Firebase ID Token>
X-Halaqaty-Session-ID: <opaque-backend-session-id>
```

This revokes only the identified backend device session. The Flutter client also calls
`FirebaseAuth.instance.signOut()` locally. A logout-all-devices endpoint is deferred;
when introduced it will revoke all sessions for the authenticated user.

---

## Standard Error Envelope

All error responses follow this structure:

```json
{
  "error": {
    "code": "ERR_NOT_FOUND",
    "message": "Circle does not exist"
  }
}
```

Standard HTTP semantics: `400` bad input · `401` unauthenticated · `403` forbidden · `404` not found · `409` conflict · `422` unprocessable · `500` internal.

---

## Endpoint Index

The endpoint list is [`docs/contracts/openapi.yaml`](../../contracts/openapi.yaml), with schemas, query parameters, and validation rules. [ARCHITECTURE.md §5](../architecture/ARCHITECTURE.md#5-api-endpoint-planning) shows which endpoints are built. Paths are relative to `/api/v1`. `/health` and `/metrics` are operational routes outside that prefix.

---

## Pagination

List endpoints page with an opaque value from the previous response. Two shapes exist; [`openapi.yaml`](../../contracts/openapi.yaml) shows which one each endpoint uses.

| Shape | Send | Receive |
|-------|------|---------|
| Cursor | `cursor`, `limit` | `next_cursor`; null on the last page |
| Message history | `before`, `limit` | `has_more`, `next_before` |
