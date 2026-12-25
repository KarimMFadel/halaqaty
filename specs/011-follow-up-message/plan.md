# Implementation Plan: Session Summary and Follow-up Message

**Branch**: `011-follow-up-message` | **Date**: 2026-12-25 | **Spec**: [spec.md](spec.md)
**Input**: Feature specification from `/specs/011-follow-up-message/spec.md`

**Status**: Draft, waiting for Karim (K1 to K4).

## Summary

The attendance screen that staff already open after a session also shows who recited, with
the kinds, ranges, and grades. Each current student's row opens a ready message, made on the
phone, that staff change and share themselves. The server gets one small read and no
database change. Choices and rejected options are in [research.md](research.md).

## Technical Context

**Language/Version**: Go 1.26; Flutter 3.47.4
**Primary Dependencies**: existing `pgx`, Riverpod 2, dio; nothing new
**Storage**: PostgreSQL 16, unchanged; nothing stored on the phone
**Testing**: Go unit, contract, integration; Flutter unit, widget, `integration_test/`, visual suites
**Target Platform**: Android first, Arabic RTL first
**Project Type**: Mobile app and API
**Performance Goals**: the read for 30 students within the 500 ms target of ADR-029; three requests to open the summary
**Constraints**: no migration, no WebSocket event, no notification, no change to the queue or audio
**Scale/Scope**: one teacher and five students in the trial; at most 30 students a circle

## Constitution Check

| Gate | Before design | After design |
|---|---|---|
| I. Approved spec before code | Feature approved, spec not | **Open**: T001 before any code |
| II. Mission | Pass | Pass: no ranking, no blame |
| III. Stack | Pass | Pass: nothing new |
| IV. Roles from PostgreSQL, checked input, parameterized SQL | Required | Pass: the existing progress resolver decides, current staff only |
| V. Audio | Pass | Pass: untouched |
| VI. Tests first, 80% Go coverage | Required | In [tasks.md](tasks.md) |
| VII. YAGNI | Required | Pass: one read, one new screen, no stored mark |
| Schema change needs an ADR | Not needed | Pass: no schema change |
| Contract before endpoint | Required | Pass: [proposal](contracts/session-recitations.md), T002 first |

## Design: server

In `backend/internal/progress/`: a reader method in `reader.go`, its query in
`reader_queries.go` from `selectRecitations` with the session and the student's name, a
handler in `circle_handler.go`, and the path in `backend/internal/api/routes.go` and
`backend/cmd/api/routes.go`.

- `ResolveCircle` gives the scope. A scope with a cutoff (former staff) and an archived circle are refused with the same `403` as a stranger.
- A session of another circle returns an empty list: the scope already limits recitations to the path circle, so nothing about the other circle is revealed.
- An erased person without a kept name is left out, by `historysql.PersonShown`.

## Design: app

- **Summary**: `AttendanceScreen` gets the circle's ID and name. For staff (`canCorrect`) it is titled "Session summary" and loads attendance, the turns, and the circle's assignments. Rows are joined by the student's ID. Without the turns, attendance and its correction stay as today, with one line and "Try again" in place of the count, the turns, and the messages; it never says "did not recite". Without the assignments the rows show and the message button is replaced by one line with "Try again".
- **Ways in**: the ended room's button reads "Session summary" for staff and "Review attendance" for students. The circle's session list, the calendar, and the archive screen already lead there; they pass the circle.
- **Message text**: `followUpMessage(...)`, a pure function in `features/progress/domain/follow_up_message.dart`, from one student's row, the open parts, and a language. Its texts are [contracts/message-text.md](contracts/message-text.md).
- **Message screen**: `FollowUpMessageScreen` in `features/progress/presentation/`: language choice, one text field with the whole message, phrase chips, "Original text", and a fixed bar with Share and Copy. The note is ordinary text in the field, so it has no store of its own to forget to clear. Phrases follow the message's language.
- **Share**: one function calls `Share.invoke`; Copy uses `Clipboard` as the circle link does. Each returns to the caller which one was used, for the mark in the summary's memory.
- **Circle page**: one line in `circle_detail_screen.dart`, for students of an active circle, under the sessions.

Text state stays in the leaf screen with its `TextEditingController`; loading uses the existing Riverpod pattern of `ProgressLoadController`.

## Privacy

What leaves the phone is the text staff see, when they press Share or Copy. The new read
shows staff nothing they cannot already open one student at a time. Texts are never logged.
Tests cover each role in FR-005. Access needs Karim's own review, or an independent review
he names (T027).

## Project Structure

### Documentation (this feature)

```text
specs/011-follow-up-message/
├── spec.md, plan.md, research.md, data-model.md, quickstart.md, tasks.md
├── checklists/requirements.md
└── contracts/session-recitations.md, message-text.md
```

### Source Code (repository root)

```text
backend/
├── internal/progress/, internal/api/routes.go, cmd/api/routes.go
└── tests/contract/, tests/integration/
mobile/
├── lib/features/attendance/presentation/attendance_screen.dart
├── lib/features/progress/{domain,data,application,presentation}/
├── lib/features/sessions/presentation/, lib/features/circles/presentation/
└── test/, integration_test/
```

**Structure Decision**: Extend the progress package and feature. No new package or feature folder.

## Texts of other features

`JOURNEY.md` T-17 step 5 and T-18 describe a planned summary with the reasons for skipping,
the duration, and coverage across students. This spec leaves those out: FEATURES.md asks for
who recited, who did not, and the grades. T023 updates both languages with the code.

## Rollout

Server, then app. An older app is unaffected. A newer app with an older server
shows attendance as today, with "Try again" for the turns.

Changing the privacy policy changes the version people agree to, on the server and in the
app, and asks everyone again (ADR-043). The texts are not published yet, so T019 goes
into that first publication (F-001 T176) instead of asking twice.

## Complexity Tracking

No violation to justify.
