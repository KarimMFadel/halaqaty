# Halaqaty web app

The browser version of the Halaqaty app: the same accounts, circles, live sessions, chat, schedule and progress as `mobile/`, on the same backend. React 19, TypeScript, Vite, Tailwind CSS 4, TanStack Query, React Router, Firebase Auth and LiveKit.

`web/` is a different thing: the public landing page and the account deletion page. This app is served beside it under `/app/`.

## Run it

```
npm install
npm run dev -- --mode emulator   # http://localhost:5173/app/ with the Firebase Auth emulator
npm run typecheck && npm run lint && npm test && npm run build
npm run api:types                # after a change to docs/contracts/openapi.yaml
```

`tool/backend.sh` starts a throwaway backend for it. For the real Firebase project, copy `.env.example` to `.env.local` and run `npm run dev`.

The site and `/api` must share one origin. The backend sends no cross-origin headers, and its WebSocket accepts only its own origin. `vite.config.ts` does this in development; the web server must do it in production and pass the `Host` header through.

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
- **Query keys:** `['circles', ...]` lists of circles, `['circle', circleId, part]`, `['session', sessionId, part]`, `['calendar', ...]`, `['progress', ...]`, `['chat', ...]`, `['notifications', ...]`, `['account', ...]`. After a change, invalidate by prefix.
- **Every page** has a loading, an empty and a failed state (`Loading`, `EmptyState`, `LoadError`), and works at 360 px and 1440 px, right-to-left and left-to-right, in light and dark.
- **Direction:** logical classes only (`ms-`, `pe-`, `start-`, `text-start`). An icon that points somewhere takes the class `flip`.
- **Colours:** token classes only (`bg-surface`, `text-muted`, `bg-primary`).
- **Accessibility:** WCAG 2.1 AA, a label for every control, 48 px targets, everything by keyboard.
- **LiveKit** is imported only in `src/features/sessions/livekitMediaSession.ts` (ADR-015).
- **Routes:** pages load with `lazy`. A feature never edits another feature's folder; it links to its paths.

## Paths

| Feature | Paths |
|---|---|
| account | `/welcome` `/login` `/register` `/password-reset` `/legal/:text` `/account-return` `/account-closed` `/terms` `/complete-profile` `/profile` `/account-closure/*` |
| circles | `/home` `/circles` `/circles/new` `/circles/join` `/join/:code` `/my-invitations` `/ownership-requests`; inside a circle: index, `members`, `requests`, `invitations`, `manage` |
| sessions | `/circles/:circleId/room/:sessionId` (full screen); inside a circle: `sessions` |
| chat | `/chats` `/chats/:userId`; inside a circle: `chat` |
| scheduling | `/calendar`; inside a circle: `schedule` |
| attendance | `/excuses/:requestId`; inside a circle: `sessions/:sessionId/attendance`, `excuses` |
| progress | `/progress/*`; inside a circle: `progress/*` |
| notifications | `/notifications` `/notification-settings` |
| moderation | `/warnings` `/staff/reports` `/staff/reports/:reportId` `/blocked` |
