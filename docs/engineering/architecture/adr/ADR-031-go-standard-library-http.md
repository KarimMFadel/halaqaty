# ADR-031: Go Standard Library HTTP Server

**Status:** Accepted by Karim (2026-12-20)
**Date:** 2026-12-20
**Decider:** Karim (product owner)
**Supersedes:** [ADR-002](ADR-002-go-framework.md)

## Context

ADR-002 chose Echo v4, but the backend was built on the standard library and never depended on Echo. The running service works without a framework.

## Decision

1. HTTP routing uses `net/http` and `http.ServeMux` with method-and-path patterns.
2. Route patterns, middleware, and the JSON error envelope are project code under `backend/internal/api/`, `backend/internal/middleware/`, and `backend/internal/platform/httpconst/`.
3. WebSocket upgrades use `gorilla/websocket`.
4. Adding an HTTP framework needs a new ADR.

## Consequences

- No code change; this records what is already built.
- There is no framework dependency to upgrade. Validation and middleware helpers remain ours to maintain.

## Alternatives Considered

| Alternative | Why rejected |
|---|---|
| Migrate the backend to Echo v4 | Rewrites every handler and its tests with no user benefit. |
| Leave ADR-002 accepted | Agents would add Echo code that does not fit the service. |
