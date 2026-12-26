# Implementation Plan: Session Summary and Follow-up Report

**Branch**: `011-follow-up-message` | **Date**: 2026-12-25 | **Spec**: [spec.md](spec.md)
**Input**: Feature specification from `/specs/011-follow-up-message/spec.md`

**Status**: Approved to build, 2026-12-26.

## Summary

The attendance screen that staff already open after a session also shows who recited, with
the kinds, ranges, and grades. Each current student's row opens a report: a picture made on
the phone, to which staff may add a word, and which they share themselves. The server gets
one small read and no database change. Choices and rejected options are in
[research.md](research.md).

## Technical Context

**Language/Version**: Go 1.26; Flutter 3.47.4
**Primary Dependencies**: existing `pgx`, Riverpod 2, dio; nothing new
**Storage**: PostgreSQL 16, unchanged; one temporary picture on the phone (FR-016)
**Testing**: Go unit, contract, integration; Flutter unit, widget, `integration_test/`, visual suites; Kotlin unit tests for the folder
**Target Platform**: Android first, Arabic RTL first
**Project Type**: Mobile app and API
**Performance Goals**: the read for 30 students within the 500 ms target of ADR-029; three requests to open the summary
**Constraints**: no migration, no WebSocket event, no notification, no change to the queue or audio
**Scale/Scope**: one teacher and five students in the trial; at most 30 students a circle

## Constitution Check

| Gate | Before design | After design |
|---|---|---|
| I. Approved spec before code | Approved by Karim, 2026-12-26 | Pass |
| II. Mission | Pass | Pass: no ranking, no blame |
| III. Stack | A sharing package would need an ADR | Pass: a native call instead (research, section 3) |
| IV. Roles from PostgreSQL, checked input, parameterized SQL | Required | Pass: the existing progress resolver decides, current staff only |
| V. Audio | Pass | Pass: untouched |
| VI. Tests first, 80% Go coverage | Required | In [tasks.md](tasks.md) |
| VII. YAGNI | Required | Pass: one read, one new screen, one channel, no stored mark |
| Schema change needs an ADR | Not needed | Pass: no schema change |
| Contract before endpoint | Required | Pass: [contract](contracts/session-recitations.md), T002 first |

## Design: server

In `backend/internal/progress/`: a reader method in `reader.go`, its query in
`reader_queries.go` from `selectRecitations` with the session and the student's name, a
handler in `circle_handler.go`, and the path in `backend/internal/api/routes.go` and
`backend/cmd/api/routes.go`.

- `ResolveCircle` also admits former staff and archived circles, so a second resolver method, `ResolveActiveCircle`, refuses both with the same `403` as a stranger.
- A session that has not ended returns an empty list.
- So does a session of another circle: the scope already limits recitations to the path circle, so nothing about the other circle is revealed.
- An erased person without a kept name is left out, by `historysql.PersonShown`.

## Design: app

- **Summary**: `AttendanceScreen` gets the circle's ID and name. For staff (`canCorrect`) it is titled "Session summary" and loads attendance, the turns, and the circle's assignments. Rows are joined by the student's ID. Without the turns, attendance and its correction stay as today, with one line and "Try again" in place of the count, the turns, and the messages; it never says "did not recite". Without the assignments the rows show and the report button is replaced by one line with "Try again".
- **Ways in**: the ended room's button reads "Session summary" for staff and "Review attendance" for students. The circle's session list, the calendar, and the archive screen already lead there; they pass the circle.
- **Report content**: `SessionReport`, a plain value in `features/progress/domain/session_report.dart` with the student's row, the open parts, the note, and a language. Its texts are [contracts/report-content.md](contracts/report-content.md).
- **Picture**: `SessionReportCard` in `features/progress/presentation/`, 450 units wide, with its own light theme and no text scaling. `captureReport` turns it into a PNG.
- **Report screen**: `SessionReportScreen`: the notice, the language choice, the picture, the phrases, one field for own words, and a fixed Share button. Tapping the picture opens it large with zoom. Phrases are kept as choices, so they change with the language; own words stay as written.
- **Share**: `ReportSharer` in `features/progress/data/` calls the channel `halaqaty/report_share`: `share` with the PNG, and `clear` with a smallest age. `sharedReportCleanerProvider`, started with the app, calls `clear` at start, ten minutes later, and at sign-out. The native side is `SharedReports.kt` with a `FileProvider`, and the same two methods in `AppDelegate.swift`.
- **Circle page**: one line in `circle_detail_screen.dart`, for students of an active circle, under the sessions.

The note and the language stay in the leaf screen; loading uses the existing Riverpod pattern of `ProgressLoadController`.

## Privacy

What leaves the phone is the picture staff see, when they press Share. The new read
shows staff nothing they cannot already open one student at a time. The picture is never
logged or sent to the server; its file lives in the application's private folder for ten
minutes (FR-016). Tests cover each role in FR-005. Access needs Karim's own review, or an
independent review he names (T028).

## Project Structure

### Documentation (this feature)

```text
specs/011-follow-up-message/
├── spec.md, plan.md, research.md, data-model.md, quickstart.md, tasks.md
├── checklists/requirements.md
└── contracts/session-recitations.md, report-content.md
```

### Source Code (repository root)

```text
backend/
├── internal/progress/, internal/api/routes.go, cmd/api/routes.go
└── tests/contract/, tests/integration/
mobile/
├── android/app/src/main/ (SharedReports.kt, manifest, one path file), ios/Runner/AppDelegate.swift
├── lib/features/attendance/presentation/
├── lib/features/progress/{domain,data,application,presentation}/
├── lib/features/sessions/presentation/, lib/features/circles/presentation/
└── test/, integration_test/
```

**Structure Decision**: Extend the progress package and feature. No new package or feature folder.

## Texts of other features

`JOURNEY.md` T-17 step 5 and T-18 describe a planned summary with the reasons for skipping,
the duration, and coverage across students. This spec leaves those out: FEATURES.md asks for
who recited, who did not, and the grades. T024 updates both languages with the code.

## Rollout

Server, then app. An older app is unaffected. A newer app with an older server
shows attendance as today, with "Try again" for the turns.

The privacy policy names the report too. Its version, `2026-12-26`, has not reached any
released application, so the text changes under the same version (ADR-043).

## Complexity Tracking

No violation to justify.
