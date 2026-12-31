# Implementation Plan: Home Dashboard

**Branch**: `024-home-dashboard` | **Date**: 2026-12-31 | **Spec**: [spec.md](spec.md)
**Input**: Feature specification from `/specs/024-home-dashboard/spec.md`

**Status**: Approved by Karim, 2026-12-31

## Summary

One new read, `GET /users/me/home`, works out every fact of Home on the server from data
that already exists. The phone and the web each draw it in the approved layout and open the
existing pages. No new table, page, notification or event. The two apps are built side by
side and released in one version. Choices are in [research.md](research.md).

## Technical Context

**Language/Version**: Go 1.26; Flutter 3.47.4; TypeScript and React as in `frontend/package.json`
**Primary Dependencies**: existing `pgx`; Riverpod 2, go_router, dio; TanStack Query, Tailwind 4. Nothing new, and no chart library
**Storage**: PostgreSQL 16, read only; no migration ([data-model.md](data-model.md))
**Testing**: Go unit, contract, integration; Flutter unit, widget, `integration_test/`, visual suites; Vitest
**Target Platform**: Android first and the web app, Arabic RTL first
**Project Type**: API, mobile app and web app
**Performance Goals**: the answer within 500 ms for a teacher with 10 circles of 30 students and 500 recitations each. ADR-029 sets 500 ms for one student, so this is a new and harder target, measured before building (T007); content within 1 second (SC-004)
**Constraints**: no change to the queue, sessions, WebSocket events, notifications or audio
**Scale/Scope**: 50 people at once; one teacher and five students in the trial

## Constitution Check

| Gate | Before design | After design |
|---|---|---|
| I. Approved spec before code | Look approved, spec not | Pass: approved 2026-12-31 (T001) |
| II. Mission: no dark patterns, no ads | Required | Pass: no streaks, points, ranking or blame (FR-013, FR-018) |
| III. Stack | Pass | Pass: nothing new |
| IV. Roles from PostgreSQL, checked input, parameterized SQL | Required | Pass: the caller's own ID only, no parameters; existing resolvers; new SQL in `*_queries.go` |
| V. Audio | Pass | Pass: untouched |
| VI. Tests first, 80% Go coverage | Required | In [tasks.md](tasks.md) |
| VII. YAGNI | Required | Pass: no cache, settings, or card framework |
| Schema change needs an ADR | Not needed | Pass: no schema change |
| Contract before endpoint | Required | Pass: [proposal](contracts/home.md), T002 first |

## Design: server

`backend/internal/home/`: `service.go`, `learning.go`, `circles.go`, `session.go` and `news.go` compose, `handler.go` answers, `types.go` holds the
response. Paths in `backend/internal/api/routes.go` and `backend/cmd/api/routes.go`. The
service depends on small interfaces, one for each owner package:

| Package | What it adds |
|---|---|
| `scheduling` | `between` split out of `month`, and `Upcoming(ctx, viewerID, now, days)` with the person's excuses |
| `sessions` | Active sessions of the person's circles |
| `progress` | `StudentHome(ctx, studentID, parts)` and `StaffHome(ctx, StaffScope, zone, sessionCircleID)`, in `home.go`, `home_queries.go` and pure rules in `home_rules.go` |
| `rbac` | Pending join requests, by staff circle |
| `attendance` | Pending excuses the person can answer, using `DescribeOccurrences` for sessions not started |
| `notifications`, `chat` | Unread notices; the messages among them, grouped and checked by `chat` |

1. Read the person's active circles and roles once. That decides the sides and which circles each reader gets.
2. Each package reads in its own snapshot. The parts may differ by a moment; the page behind each card is the truth.
3. Any reader failing fails the whole answer. A half-empty Home would read as "nothing is waiting", which is worse than an error.
4. The rules (same passage, milestone, order, limits) are pure functions with table tests. Both apps get the result and never repeat a rule.
5. Limits of days and counts are named constants in one place, so that Karim's answers change one line.

## Design: phone

`mobile/lib/features/home/` with `domain/`, `data/`, `application/`, `presentation/`. The
route `/home` stays in `router.dart` and points to the new `HomeScreen`; `mobile/lib/app/home_screen.dart` goes.

- `homeProvider` loads, keeps the last data on a failed reload. It reloads when Home becomes visible (the tab, resume, and return from a pushed page), on `notification.updated`, on reconnecting, on pull, and once a minute while a live session shows, because only participants are told that it ended. The 10 seconds apply to notices only, with one last load after a burst.
- `HomeSide` remembers the side in secure storage under the account's ID, and is kept after sign-out, since it says nothing private.
- `SessionBlock`, `HomeMessage`, `HomeTile` and `HomeStart` draw the sample. The choice of message and tiles is one pure function of the data (FR-011).
- The countdown is a leaf widget with its own timer, stopped when the tab is hidden.
- `CalendarController` is no longer used by Home, which closes finding 9.
- Charts are plain widgets with one semantics label each. Colours, gold and care come from `halaqaty_theme.dart`; a missing care colour is added there for both themes, not in the feature.
- Several entries: `MenuAnchor`, a small floating menu that closes on an outside tap.

## Design: web

`frontend/src/features/home/` with `HomePage.tsx`, `queries.ts`, `cards/`, `side.ts`, and
its own `routes.tsx`. `features/circles/HomePage.tsx`, `nextSession.ts` and what only they
use go away; `LiveSessionBanner` stays where other pages use it.

- `homeQuery` with key `['home']`, reloaded through the existing `useReloadOnNotice`, which other pages keep using, at most once in 10 seconds with one last load. `refetchOnMount: 'always'`, because answering a request invalidates only the circle. TanStack Query already reloads on focus and keeps the last data; `refetchInterval` covers the minute while a session is live.
- The sample's 12-column grid from 1280 px, since the side bar leaves 704 px at 1024; two columns from 640 px, and the phone's order below that.
- `Shell.tsx` navigation is unchanged.
- The side is kept in `localStorage` under the account's ID.
- Several entries use the shared `Menu`, which first gets a trigger of any shape and items keyed by ID: today its trigger is an icon, and two students may share a name.

## Keeping the two apps the same

- The words of every card are in one table, `docs/engineering/design/HOME_COPY.md`, Arabic and English, with its plural forms. T004 writes it from the sample; both apps copy from it, and a reviewer compares them.
- Shared answers in `docs/contracts/examples/home/`, one for each state of the sample, are checked against the contract by Go and read by the Vitest and Flutter tests. Tests on a device cannot read the repository, so T003 adds a script that writes them into a Dart test file, and a test that fails when it is old.
- One set of pictures for each state of the sample, phone and web beside it (T041).
- A pull request that changes a card changes both apps.

## Privacy and security

Home gathers facts that are on many pages, so one mistake shows more. Integration tests
cover each role, a former role, two circles with different roles, an archived circle, a
left student and an erased person (SC-006). Nothing of the answer is logged. The access part
needs Karim's own review, or an independent review he names instead (T043).

## Project Structure

```text
specs/024-home-dashboard/
├── spec.md, plan.md, research.md, data-model.md, quickstart.md, tasks.md
├── checklists/requirements.md
└── contracts/home.md

backend/internal/{home,progress,scheduling,sessions,rbac,attendance,notifications,chat}/
backend/tests/{contract,integration}/
mobile/lib/features/home/   mobile/test/   mobile/integration_test/
frontend/src/features/home/
```

**Structure Decision**: One new composing package on the server and one feature folder in
each app. The current Home sits in `app/` and in the circles feature, but it now draws from six areas.

## Rollout

Server first, then both apps together. An older app never calls the new read. A newer app on
an older server gets `404` and shows the error with "Try again", so the server goes first.
Going back means releasing the previous app; the server part can stay.

Three pull requests keep reviews small: server (T001 to T018), then each story in both apps
(T019 to T035), then the checks (T036 to T045). Home changes for people only when the second
one is complete. This work does not hold up the closed trial (Q4).

## Complexity Tracking

| Extra | Why | Simpler option rejected because |
|---|---|---|
| A new server package | It composes six packages | Placing it in one of them makes that one depend on the other five |
