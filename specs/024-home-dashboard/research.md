# Research: Home Dashboard

Checked against `e9906421` (`origin/main`, 2026-12-31).

## 1. One read or many

- **Decision**: One new operation, `GET /users/me/home`, returns both sides and the news.
- **Rationale**: With today's operations a teacher with 3 circles needs more than 10 requests, and the address limit of 120 a minute is shared by everyone on one Wi-Fi (architecture review, 2026-12-25). Rules such as "nearest milestone" would also be written twice, in Dart and in TypeScript, and drift apart.
- **Alternatives considered**: composing on the client (above); one operation for each side (a person with both roles then waits on every switch).

## 2. Where the code lives

- **Decision**: A new package, `backend/internal/home`, that only composes. Each fact is read by the package that owns it: `scheduling`, `sessions`, `progress`, `rbac`, `attendance`, `notifications`, `chat`.
- **Rationale**: The access rules stay where they are tested. `home` holds no SQL.
- **Alternatives considered**: putting it in `progress`, which would then depend on five packages.

## 3. The next session

- **Finding**: `CalendarService.month` works on any interval inside, but is called with a month. A call per month reads all schedules of every circle twice.
- **Decision**: Split it (its body uses only a start and an end): `between(ctx, actor, from, to)` holds the body and `month` calls it. Home asks once, from the start of the person's day to 60 days ahead. It keeps only the active circles, because `calendarCirclesQuery` also returns archived ones, and adds the person's own excuses, which `Month` adds outside that body.
- **Finding**: Unplanned live sessions are not in the calendar. Both apps ask for them circle by circle today.
- **Decision**: One query for the active sessions of all the person's circles.

## 4. Progress facts

- **Student**: `Self(callerID, nil)` with the existing `listPasses`, `listAssessments`, `listSurahs`, `summarizeSurah` and `summarizeDivisions` gives the milestone, revision and journey. New: the graded recitations with notes, newest first, for the comparisons.
- **Staff**: `ResolveStaffCircles` finds the active circles of a teacher or supervisor, on the terms of `ResolveActiveCircle`, and one transaction reads all of them. Its queries start with `staffScopedCTEs`, which uses the same SQL text of the access rules as `scopedCTEs`; only the first set, the students and circles in question, differs.
- **Finding**: `scope_queries.go` warns that all the parts of a circle with Juz-long turns are too many to total. The read therefore totals only the turns of the last 30 days (Q3), and looks up older ones only for the Surahs recited lately and for students without a recent turn.
- **Measured** (T007, 2026-12-31, 10 circles of 30 students with 500 recitations each, every one a whole Surah). Circle by circle, reading everything first: about 1 s for one circle, so about 9 s for ten. One read over the ten circles: 0.45 to 0.7 s, both on a computer that other work kept busy. PostgreSQL's plan for lists of any length made the second shape three times slower from the sixth call on, so the read asks for a plan for each call (`plan_cache_mode`).
- **Choice**: one read over all circles.
- **Finished answer** (T015, 2027-01-01, `home_performance_test.go`, two reads at a time, two runs of 20 samples on a quiet computer): median 0.28 s and p95 0.32 s for that teacher, 0.02 s and 0.03 s for a student. The limit is 0.5 s. Before the fully recited Surahs were looked up one by one by index, the same answer took 0.53 s and 0.59 s on a half-busy computer. On an overloaded one it took 1.4 s and more, so measure on a quiet one. `make coverage` skips this test because of `-short`.

## 5. Same passage

- **Decision**: Take one recitation as the anchor, and compare each other one with it alone: it is the same passage when the shared Ayahs are at least half of each. The relation is never chained, because 1–10 matches 6–15 and 6–15 matches 11–20, but 1–10 does not match 11–20. A weak anchor is also cleared by a later grade that is not weak on a range that contains it, such as the whole Surah. Ayahs are numbered from the start of the Quran, as in ADR-044.
- **Rationale**: Teachers move the start and end a little from week to week, so an equal range is rare. Any overlap would compare a page with a Juz'.

## 6. Messages in the news

- **Finding**: Each group message makes one notification for each member, and reading the chat does not mark it read. `message_reads` holds what was read.
- **Decision**: Group unread message notifications by circle, and by sender for direct messages, and leave out those whose message the person has read.
- **Finding**: A stored notice names nobody. Home adds a name, so the rules in `chat/notification_eligibility_queries.go` must hold again when reading: not deleted, not blocked, still a member, sent after joining, circle not archived.
- **Decision**: The query belongs to `chat` and shares those conditions. Only a direct message carries a person, with the name from `historysql.PersonName`.
- **Decision**: Opening a line of messages marks no notice read. There is no operation for a group of them, and the line leaves when the chat is read.

## 7. Time

- **Decision**: The server sends `generated_at` and UTC times. The apps count from `generated_at` plus the time passed since the answer arrived, so a wrong device clock does not matter. "Days since" is counted in the person's stored time zone.

## 8. Remembering the chosen side

- **Decision**: On the device, for each account: `flutter_secure_storage` on the phone and `localStorage` on the web, both already used. First time: the circles side.
- **Alternatives considered**: a server setting. It needs a column and an ADR for a small convenience.

## 9. Schema

- **Finding**: No index is on `created_at`, so the reads of the last 30 days visit all turns of the circles in question and then filter. That is inside the measurement of section 4; look again if it grows.
- **Finding**: Existing indexes cover the other reads: `idx_memorization_progress_student_surah`, `idx_memorization_progress_circle_student`, `surah_assessments (student_id, surah_id, …)` and unread notifications by user.
- **Decision**: No table, column or index. An index needs an ADR only if T007 shows the need.
