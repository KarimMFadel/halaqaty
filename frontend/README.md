# Halaqaty web app

The browser version of the Halaqaty app: the same accounts, circles, live sessions, chat, schedule and progress as `mobile/`, on the same backend. React 19, TypeScript, Vite, Tailwind CSS 4, TanStack Query, React Router, Firebase Auth and LiveKit.

`web/` is a different thing: the public landing page and the account deletion page. This app is served beside it under `/app/`.

## Run it

```
npm install
npm run dev:local                # http://localhost:5173/app/ with the Firebase Auth emulator
npm run typecheck && npm run lint && npm test && npm run build
npm run api:types                # after a change to docs/contracts/openapi.yaml
```

`tool/backend.sh` starts a throwaway backend for it, and `node tool/journey.mjs` then walks a whole lesson with a teacher and two students in Chrome. For the real Firebase project, copy `.env.example` to `.env.local` and run `npm run dev`.

The site and `/api` must share one origin. The backend sends no cross-origin headers, and its WebSocket accepts only its own origin. `vite.config.ts` does this in development; the web server must do it in production and pass the `Host` header through.

## Put it online

Serve `dist/` under `/app/` and proxy `/api/` on the same host:

```nginx
# One more `server` in the nginx.conf of docs/engineering/deployment/DEPLOYMENT.md.
# Its `http` block already sets the proxy headers, the upload limit and the timeouts.
# Also add `-d halaqaty.app` to its certbot command, and mount the content of
# `dist/` in the nginx container: `./frontend:/srv/frontend:ro`.
server {
  listen 443 ssl;
  server_name halaqaty.app;
  # The API's per-visitor limits trust the address only when it came through Cloudflare.
  include /etc/nginx/cloudflare-ips.conf;
  deny all;

  # Invitation links are https://halaqaty.app/join/CODE.
  location /join/ { return 302 /app$request_uri; }

  location /app/ {
    alias /srv/frontend/;
    try_files $uri $uri/ /app/index.html;
    # An `add_header` here drops the inherited ones, so HSTS is repeated.
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
    add_header Content-Security-Policy "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' blob: data: https://FILES_HOST; media-src 'self' blob: https://FILES_HOST; connect-src 'self' https://*.googleapis.com https://LIVEKIT_HOST wss://LIVEKIT_HOST; frame-ancestors 'none'; base-uri 'none'; object-src 'none'; form-action 'self'" always;
    add_header Permissions-Policy "microphone=(self), camera=()" always;
  }
  # A missing file here is a 404, not the page.
  location /app/assets/ { alias /srv/frontend/assets/; }

  location /api/ {
    set $api http://api:8080;
    proxy_pass $api;
  }
}
```

Before that: register a web app in the Firebase project, fill `.env.example`'s values at build time, and add the domain to Firebase's authorized domains. The microphone needs HTTPS.

## Where things are

| Path | What it holds |
|---|---|
| `src/api` | `api` (typed client), `unwrap`, `ApiError`, `errorText`, `fieldErrorText`. `schema.d.ts` is generated |
| `src/auth/store.ts` | Sign-in state, `useUser`, `useAuth`, `onSessionClosed` |
| `src/realtime/realtime.ts` | The one WebSocket of the tab: `useRealtimeEvents`, `realtime.subscribe`, `realtime.send`, `useRealtimeReconnected` |
| `src/i18n/locale.tsx` | `useLocale()`: `t('العربية', 'English')`, `language`, `isRtl` |
| `src/lib` | Dates, Surah names, Arabic counts, `voiceGate` |
| `src/ui` | Shared components. `src/styles.css` holds the design tokens |
| `src/app` | Router, sign-in guards, page frame |
| `src/features/<name>` | One folder per feature, each with its `routes.tsx` |

## Rules

- **The mobile app decides behaviour.** Take rules, limits, wording and role checks from `mobile/lib/features/<name>` and the specs. Do not invent fields, endpoints or rules. The layout is the web's own: use the width of a large screen.
- **Words:** always `t(arabic, english)` with the mobile app's words. Never show server text.
- **Data:** `useQuery` and `useMutation` with `unwrap(api.GET(...))`. No `useEffect` for loading. Types come from `Schema<'Name'>`; do not write a second copy of a contract type.
- **Query keys:** `['home']`, `['circles', ...]` lists of circles, `['circle', circleId, part]`, `['session', sessionId, part]`, `['calendar', ...]`, `['progress', ...]`, `['chat', ...]`, `['notifications', ...]`, `['account', ...]`. After a change, invalidate by prefix.
- **Every page** has a loading, an empty and a failed state (`Loading`, `EmptyState`, `LoadError`), and works at 360 px and 1440 px, right-to-left and left-to-right, in light and dark.
- **Direction:** logical classes only (`ms-`, `pe-`, `start-`, `text-start`). An icon that points somewhere takes the class `flip`.
- **Colours:** token classes only (`bg-surface`, `text-muted`, `bg-primary`).
- **Accessibility:** WCAG 2.1 AA, a label for every control, 48 px targets, everything by keyboard.
- **LiveKit** is imported only in `src/features/sessions/livekitMediaSession.ts` (ADR-015). **Sign-in** and its error codes stay in `src/auth/identity.ts`; the rest uses its neutral names (ADR-049).
- **Routes:** pages load with `lazy`. A feature never edits another feature's folder; it links to its paths.

## Paths

| Feature | Paths |
|---|---|
| account | `/welcome` `/login` `/register` `/password-reset` `/legal/:text` `/account-return` `/account-closed` `/terms` `/complete-profile` `/profile` `/account-closure/*` |
| home | `/home` |
| circles | `/circles` `/circles/new` `/circles/join` `/join/:code` `/my-invitations` `/ownership-requests`; inside a circle: index, `members`, `requests`, `invitations`, `manage` |
| sessions | `/circles/:circleId/room/:sessionId` (full screen); inside a circle: `sessions` |
| chat | `/chats` `/chats/:userId`; inside a circle: `chat` |
| scheduling | `/calendar`; inside a circle: `schedule` |
| attendance | `/excuses/:requestId`; inside a circle: `sessions/:sessionId/attendance`, `excuses` |
| progress | `/progress/*`; inside a circle: `progress/*` |
| notifications | `/notifications` `/notification-settings` |
| moderation | `/warnings` `/staff/reports` `/staff/reports/:reportId` `/blocked` |
