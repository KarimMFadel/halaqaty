# ADR-046: Web App in React, Served on the API's Origin

**Status:** Accepted (Karim, 2026-12-30)
**Date:** 2026-12-30
**Decision reference:** Karim asked for a website with everything the mobile app does, on the unchanged backend, in its own folder, and chose the stack from three options.

## Context

Halaqaty had a Flutter app and a static landing page (`web/`). The backend sends no cross-origin headers, and its WebSocket upgrade accepts only its own origin.

## Decision

1. The web app lives in `frontend/`: React, TypeScript, Vite, Tailwind CSS, TanStack Query and React Router. It is a static single-page app with no server of its own.
2. Types come from `docs/contracts/openapi.yaml` through `openapi-typescript`. CI fails when they differ from the contract.
3. The site is served under `/app/`, and `/api` is proxied on the same origin with the original `Host`. The backend needs no change.
4. The LiveKit SDK is imported in one file, `frontend/src/features/sessions/livekitMediaSession.ts`. This applies ADR-015 to the web.
5. The mobile app and the specs decide behaviour and wording. The web decides only its layout.

## Consequences

- Screens exist twice. A change of behaviour must reach both apps.
- The session identifier is kept in `localStorage` and the Firebase token in IndexedDB, so a script injected into the page could read them. The production server must send the content security policy in `frontend/README.md`.
- Each tab uses one of the three realtime connections a person may hold. A tab hidden for a minute, outside a live room, gives its connection back.
- A browser may stop a hidden tab. The phone app stays the better choice for a room behind a locked screen.

## Alternatives considered

| Option | Rejected because |
|---|---|
| Flutter Web | One code base, but a heavier first load and the feel of a phone app inside a browser; audio, files and realtime code use `dart:io` and would change anyway |
| Next.js | Nearly every page is behind sign-in, so server rendering helps little, and it adds a Node server to run and pay for |
