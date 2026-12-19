# F-007 Independent Clarification Review (Claude)

**Date:** 2026-12-19 | **Base:** `bd45280` plus uncommitted changes | **Status:** Advisory; approves nothing

No tests run. `spec` = F-007 spec, `design` = F-007-SPEC, `API` = openapi.yaml.

**Verdict:** Q1–Q5 are consistently recorded in the spec, FEATURES and decision register. F-007 is not ready for `/speckit.plan`: P1 items need decisions or contract changes.

## P1: resolve before planning

**1. Former-teacher periods cannot be proven from current data.** Removal deletes the membership row (`backend/internal/rbac/queries.go:146`), role changes overwrite it (`:197`), and membership audit is log-only (ADR-012).
Example: a teacher removed in March leaves no queryable end date, so fail-closed access denies everything. Extends CHK008.

**2. "No later updates" conflicts with in-place corrections.** A correction overwrites the single grade (`queue_queries.go:475-481`); the audit log omits grade values (`audit_logger.go:252`), despite ADR-018:52. The "correction history" in `spec:125` does not exist.
Example: graded `good` in March, teacher leaves, corrected to `repeat` in May. The system can show only `repeat` or hide the grade.

**3. Grade visibility is missing from F-007.** ADR-018:28 lets a session set grades and notes to `managers_only`, enforced at `queue_repository.go:758`. F-007 promises students their grades (`spec:37`) and teachers cross-circle history without mentioning this policy.
Example: a hidden `repeat` still leaks through a `needs_recap` map status.

**4. A few Ayahs can mark a whole Surah memorized.** Status uses only the latest record (`FEATURES.md:534`, `design:293-299`), not coverage.
Example: Al-Baqarah 1–5 graded `excellent` gives 🟢 memorized at 2% coverage. The design's own sample shows 22% as `in_progress` (`design:403-410`), which its rule cannot produce for a latest grade of `good` on new memorization or revision.

**5. Excuses conflict with F-006 and have no storage path.**
- F-006 makes Excused manual and teacher-only (F-006 spec FR-010–FR-012); code rejects supervisors (`attendance_repository.go:201`).
- Corrections require an ended session (`:196`), while finalization reads only corrections. A pre-session approval therefore has nowhere to live.
- A future recurring occurrence may have no `sessions` row (F-006 data-model:19), so a request needs the occurrence key.
- Notification types and source types are closed lists without excuses (`000021_notification_system.up.sql:55-66`).

Extends CHK015.

**6. The API cannot serve the approved teacher views.**
- `getCircleUserProgress` returns only the map (`API:2449-2470`), although AC-014 requires the recitation log.
- No endpoint offers the restricted former-teacher view. Reusing this one would expose the global map.

Extends CHK009.

## P2: resolve during clarification or planning

**7. Map status ordering (CHK013).** The design orders by recitation date (`design:276-279`); the frozen rule says "most recent update".
Example: January's pass is corrected in April, after a March pass. Which one sets the status?

**8. Revision removes "memorized".** Any later revision changes 🟢 to 🔵 (`FEATURES.md:536`), so a well-revised Surah loses its memorized status, and the stale badge measures only new-memorization age.

**9. Attendance and practice can disagree.**
- A student completes a turn, then is corrected to Absent: practiced 1, attended 0, so the rate is undefined or above 100%.
- If corrected to Excused instead, FR-009 says both "reset" (completed turn) and "pause" (Excused).

**10. Attendance after leaving a circle.** F-006 FR-012 denies revoked members retained attendance. F-007 retains passes and the map (`spec:42`) but is silent on attendance, while the API lists former circles with attendance counts (`API:2297-2313`).

**11. Supervisor access.** The API allows supervisors to read the circle summary (`API:2430`); FR-008 and FEATURES mention teachers only.

**12. Ranges and `test` passes.**
- `segments` is filled only for multiple ranges (`API:4463`), so a lone Al-Baqarah 1–20 cannot show its covered range, failing `spec:57`.
- `test` is excluded from status, but its effect on coverage and Ayah volume is undefined. A test-only Surah could be "not started" with coverage.

**13. Statistics (CHK005, CHK014).** The API denominator is "total circle sessions" (`API:4695`), and stats lack eligible, Late and Excused counts. State whether repeating Ayahs 1–10 gives volume 20, coverage 10.

**14. Day boundaries.** Progress dates use UTC (`turn_service.go:211`).
Example: 00:30 on 1 August in Riyadh is counted in July. Week start is undefined.

## P3: design drift and reuse

**15.** Migration 000017 already provides `surah_id`, the unique entry key, nullable grades and `updated_at`; drop design §2.2–2.3.

**16.** The design's history view reads `sa.status`, `joined_at` and `left_at`, which `session_attendance` lacks (it has `effective_status`). It also filters out Absent and Excused rows that AC-018 and US3 need (`design:180-212`).

**17.** The async materialized view can serve stale status after corrections. Start with a live indexed query and add the view only if AC-027's 500 ms target fails. This changes AC-004; approval needed.

**18.** `quran_divisions` supports no requirement in the current spec. Confirm or defer it.

**19.** Existing F-003/F-008 behavior, separate from F-007: the grade notice does not check visibility (`outbox.go:454-477`), so `managers_only` students are told a grade is "ready to view". F-008 FR-010 also makes grade taps non-navigating, while FEATURES expects a deep link.

## Technical recommendations

- Record membership and role periods going forward, through an ADR.
- Store excuse requests separately from corrections; apply approvals at finalization.
- Give former teachers a separate, narrow endpoint.
- Enforce grade visibility in one shared projection.
- Bucket statistics from `completed_at` in the viewer's timezone (OQ-019).

## Product questions for Karim

1. Former teachers: every pass in their circle during their period, or only those they handled? Are unprovable past periods permanently denied?
2. After a later correction, should a former teacher see the old grade, the new grade, or none?
3. Does `managers_only` hide grades, notes and grade-derived status from the student and from other circles' teachers?
4. Does "memorized" require full Surah coverage? Should a good revision keep it?
5. Does correcting an old grade make it the "most recent update"?
6. How should a completed turn count when attendance is Absent or Excused?
7. Do students keep their own attendance history after leaving?
8. May supervisors see the progress summary and support flag?
9. Excuses: is there a deadline, can a decision change, and does a later teacher correction override it?

## Handoff to Codex

Confirm or dispute findings by number, then bring Karim consolidated questions (harness §6D). Claude has no implementation assignment.
