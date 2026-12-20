# Research: F-007 Student Progress Tracking

Findings come from the repository at `bd45280` plus the uncommitted 2026-12-19 decisions.

| Topic | Decision | Rationale | Alternatives rejected |
|---|---|---|---|
| Source of recitations | Read `memorization_progress` joined to `recitation_queue_entries.completed_at` | F-003 writes one row per completed turn. `date` is a UTC day, so it cannot define a student's local day. | Use `date` for periods |
| Map computation | Live queries; merge Ayah ranges in Go | Pilot scale is 50 users; the target is 500 ms at 500 recitations. Removes stale maps. | `mv_student_surah_status` with async refresh |
| Former staff | Trigger-maintained `circle_staff_periods` | Membership rows are deleted or overwritten in `backend/internal/rbac/queries.go`. | Soft delete; Go-only writes |
| Departures before release | Last recorded staff activity | Sessions, resolved turns, and corrections name an actor. | Deny everyone; grant without an end date |
| Turn evidence | Count `completed`, `skipped`, and `opted_out` entries where `resolved_by <> student_id` | An automatic opt-out is resolved by the student; a manager's decision is staff activity. | Any `resolved_by` value |
| Grade history | `recitation_grade_changes` inside `TurnService.Correct` | The same transaction already locks the entry. | Application logs |
| Old corrections without history | If `updated_at > created_at`, and `updated_at` is later than the cutoff, withhold grade and note, whatever the change rows say | The earlier value is unknown; showing the current one would leak a later update. From release, an unchanged resubmission no longer touches `updated_at`. | Show the current grade |
| Attendance for former staff | Latest correction at or before the cutoff, otherwise the base status | `attendance_corrections` already stores ordered history. | Withhold the session |
| Excuse target | Session, or schedule plus original local date | Recurring occurrences are virtual until started (ADR-026). | Create sessions early |
| Excuse at finalization | Apply once, on the first finalization | `reconciler.go` finalizes every ended session about every 30 seconds. | Apply on every pass, which would overwrite later human decisions |
| Excuse edits | Replace the reason in place and raise `version` | Karim's decision. Reviewers cannot decide on unseen text, and less private text is kept. | One request only; storing every reason version |
| Lock order | Circle, session, accounts, memberships, request, attendance | ADR-011 locks the circle first on session start, and `session_repository.go` locks the session before the user when joining. | Student first, which can deadlock with a join |
| Period of a session | `actual_start` for the session and its recitations | One session never splits across two weeks. | `completed_at` for recitations |
| Microphone | Nothing published until the participant taps | A muted track on entry would let the server open it. | Join muted |
| Excuse effect | Append to `attendance_corrections` | "Latest human decision applies" becomes a single ordering. | A second precedence rule |
| Week start | `date_trunc('week', local_ts + interval '2 days') - interval '2 days'` | PostgreSQL weeks start on Monday; this shifts them to Saturday. | Client-side grouping |
| Division data | Tanzil Quran Metadata 1.0 (CC BY 3.0) with one correction: Rub' 106 starts at 15:49, not 15:50. Approved by Karim on 2026-12-20 | All 240 starts were checked against the King Fahd Complex digital Medina Mushaf (Hafs); only Rub' 106 differed. The seeded Surahs already total 6,236 Ayahs. | Typing boundaries by hand |
| Juz names | The opening words of each Juz, as listed in [معجم المصطلحات القرآنية](https://shamela.ws/book/2915/6). Approved by Karim on 2026-12-20 | No official list exists; a Juz is usually [named by its first words](https://consquran.com/q/7125) | Presenting any list as official |
| Choosing a range by division | The picker fills the round's start and end, also across Surahs (Karim, 2026-12-20) | Every choice is one continuous range, so an end Surah is enough. It replaces the one-Surah-per-round rule of 2026-12-19. | A table of ranges; one progress row per Surah (ADR-033) |
| New dependencies | None | Go, pgx, Riverpod, go_router, and dio cover the work. | Chart or interval libraries |

No `NEEDS CLARIFICATION` items remain.
