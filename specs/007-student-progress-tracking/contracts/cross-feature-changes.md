# Cross-Feature Contract Changes

Proposed changes to existing contracts, applied with their implementation tasks. One WebSocket event is added, for XF-006; other screens refresh on open, on resume, and after a write.

| Owner | Change |
|---|---|
| F-006 `PATCH /sessions/{sessionId}/attendance/{userId}` | Allow current supervisors as well as teachers. Nobody may correct their own attendance (`403`). Request, response, archive, and idempotency behavior stay the same. |
| F-006 `GET /sessions/{sessionId}/attendance` | No access change. Each row adds the student's `display_name`. `correction.reason` may be `excuse_approved` or `excuse_withdrawn`; clients translate these codes. |
| F-006 calendar | `CalendarItem` adds `viewer_role`, `schedule_id` and `original_local_date` (null for one-off sessions), and nullable `excuse_request` with `id` and `status`, for students only. |
| F-003 grade correction | No wire change. Each real change also writes `recitation_grade_changes`. |
| F-003 rounds (XF-007) | `StartRoundRequest` and `ResetQueueRequest` accept optional `to_surah_id`; omitted means `surah_id`. `to_ayah` belongs to the end Surah. `422` when an end is outside its Surah or comes before the start. `QueueState` adds `surah_name_arabic` and `surah_name_transliterated`. Only when the range ends in another Surah, it also adds `to_surah_id`, `to_surah_name_arabic`, and `to_surah_name_transliterated`. `queue.round_started` then adds `to_surah_id` and `to_surah_name`. |
| F-003 turn completion (XF-007) | `EntryStatusRequest` accepts optional `recited_range` with `surah_id`, `from_ayah`, `to_ayah`, and optional `to_surah_id`, only for `completed`. Same validation as a round; it may differ from the round. Omitted means the round's range. |
| F-007 recitations (XF-007) | Every recitation that returns `surah_id`, `from_ayah`, and `to_ayah` also returns `to_surah_id` and the end Surah's two names, only when it ends in another Surah. A Surah's detail lists every turn that covers it, with its full range. |
| F-003 your-turn prompt (XF-007) | The stored prompt facts add `to_surah_id`, and `queue.your_turn` adds `to_surah_id` and `to_surah_name`, only when the range ends in another Surah. Facts without it stay valid. Notification text and `grade_posted` carry no range and do not change. |
| F-005 microphone (XF-005) | Remove `POST /sessions/{sessionId}/participants/{userId}/unmute` (`unmuteSessionParticipant`) from the canonical and F-005 contracts; only a participant can open their own microphone. The adapter keeps a mute-only call, with no flag that could unmute. Mute and mute-all keep their routes. No WebSocket change. The client joins with the microphone off. Update the same route in `ARCHITECTURE.md`. |
| F-005 request to speak (XF-006) | Add `POST /sessions/{sessionId}/participants/{userId}/speak-request` (`requestParticipantToSpeak`), no body, `204` when accepted. `403` not a current teacher or supervisor, `404` target not present, `409` session not active, `422` target is the caller, `429` asked less than 15 seconds ago. Add the targeted event `session.speak_requested` to `ws_events.md`. |
| F-008 notification types | Add `excuse_requested` and `excuse_decided`, configurable and on by default, with source reference `excuse_request`. |
| F-001 account closure | The closure transaction runs again once after a deadlock. A trigger on `users.deleted_at` nulls the person's excuse reasons in the closure transaction. |
| F-005 presence sync | Connected people whose account was closed, or who were removed from the session or its circle, are disconnected. No wire change. |

## `session.speak_requested` (Server → Client, targeted)

Sent only to the asked participant's devices in that session. Live only: not stored, not replayed, and no push.

```json
{
  "type": "session.speak_requested",
  "event_id": "uuid",
  "occurred_at": "2026-12-19T18:00:00Z",
  "payload": { "session_id": "uuid", "requested_by_role": "teacher", "expires_at": "2026-12-19T18:00:20Z" }
}
```

## Notification wiring

- Add both types to `notifications.EventPreferences`, the source-reference allowlist, and the database checks.
- Add both to the recheck list in `notifications/dispatcher.go` and the eligibility switch in `cmd/api/main.go`. A reviewer who is no longer staff, or a closed student account, is suppressed.
- Wrap attendance transactions with `WrapCreationTx` so delivery starts promptly.
- Add Arabic and English labels and routes in mobile. Route `grade_posted` through `GET /students/me/recitations/{recitationId}`, replacing the F-007 placeholder in `mobile/lib/main.dart`. The in-app list in `notification_history_screen.dart` uses the same resolver; today it opens only invitations.

## Notifications

| Type | Recipients | Source event ID | Content |
|---|---|---|---|
| `excuse_requested` | Current teachers and supervisors of the circle | `excuse:{request_id}:submitted:{version}`, for a new request and for an answer to a rejection | Generic: an excuse request needs review |
| `excuse_decided` | The student | `excuse:{request_id}:decision:{decision_id}` | Generic: an excuse request was updated |

Neither includes the student's name, the reason, or the decision. The app loads those through `GET /excuse-requests/{requestId}`, which checks access again.
