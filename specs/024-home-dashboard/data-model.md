# Data Model: Home Dashboard

Nothing is stored. No migration. This page fixes how each fact is worked out, so that the
server is the only place that knows the rule. Fields are in [contracts/home.md](contracts/home.md).

## Shared

| Fact | Rule | Source |
|---|---|---|
| Side exists | Learning: student in an active circle. Circles: teacher or supervisor in an active circle | `circle_members`, `circles` |
| Session, state `live` | An active session of the side's circles; earliest `actual_start`, then circle name | `sessions` |
| Session, state `due` | Not live; planned, not cancelled, `starts_at <= now < ends_at`, not started | `CalendarService.between` |
| Session, state `upcoming` | Neither; the first planned with `starts_at > now`, within 60 days | same |
| Session days | Local dates with a planned or live session, today from midnight and the 6 days after | same |

## Learning side

| Fact | Rule |
|---|---|
| Assignment | Open parts of the session's circle, with the rest (ADR-044). Without a session: the circle whose part has the latest `set_at` |
| Completes | Surahs not fully recited now, that would be if the open parts were recited. First in Mushaf order |
| Weak grade | The newest weak grade of the last 30 days without a later grade that is not weak on the same passage or on a range containing it |
| Improvement | The newest grade of the last 30 days that is not weak and is higher than the previous one of its same passage, with no later grade on that passage |
| Steps | The card's own grade and up to 2 before it of the same passage, oldest first. For the proof: exactly 2, the weak grade and the latest |
| Proof | A passage whose latest grade is good or excellent and that had a weak one before; the newest. Not the passage of the weak card |
| Milestone | Surahs with some but not all Ayahs recited, not `memorized`, not named by "Completes". Those at least half recited first, by fewest left; otherwise by latest recitation |
| Revision | `memorized` Surahs by days since `last_revision`: up to 7, 14, 21, under 30, and 30 or more (`is_stale`) |
| Journey | `DivisionCoverage` by Juz'. Complete means all Ayahs; started means more than none |
| Steady | Attended sessions, newest first, counted until one without a recitation. Sent when 3 or more, at most 10 |

Grade order: repeat, needs_review, acceptable, good, excellent. Weak: the first two.

## Circles side

| Fact | Rule |
|---|---|
| Readiness | Current students of the session's circle with an open account, and those without any open part |
| Join requests | `pending`, in the person's active staff circles |
| Excuses | `pending`, in the same circles, `is_applicable`, and not the person's own |
| Assessments | Circles where the person is **teacher**; current students; `shouldSuggestAssessment` is true; last recited within 30 days (Q3) |
| Needs you | Current students; the later of the last recitation in that circle and joining it was at least 14 days ago; the circle ended at least 2 sessions since, not counting those the student was excused from (Q1). `has_recited` says whether that date is a recitation; if not, the app says when they joined. Longest first; the same student once, with their longest circle |
| Last sessions | The last 6 ended sessions of the session's circle, or of the circle with the latest session. Attended and recited, out of the students recorded in each. An erased person counts, as in the circle's totals. Shown from 2 sessions |
| Good news | Current students with a Surah fully recited in which no Ayah's latest grade is weak, when that was not yet so 7 days ago. Ungraded turns cover Ayahs but do not clear a weak grade. A corrected grade counts as if given on the day of the turn |
| Surah to watch | First row of the 30-day Surah insights over all circles with at least 2 students. One circle's row, never a sum across circles |

## No active circle

Counts of pending invitations and of the person's own pending join requests; the journey,
empty for someone who never recited.

## News

Unread notifications of 30 days, newest first, at most 3 lines. Left out: `session_reminder`,
`session_started`, `session_ended`, `queue_next_soon`, `queue_your_turn`, and, while the
circles side exists, `circle_join_requested` and `excuse_requested`. Message notifications
are grouped and checked again (research 6). A grade carries its range, and an excuse its
decision and session time. A type without a page opens the notification list; a new member
opens the circle's members.

## Privacy

Only the caller's own ID is used; the operation takes no parameter. Names of students go only
to current staff of their circle, and never for an erased person. Notes are the ones the
student can already read. The answer is `no-store` and is not logged.
