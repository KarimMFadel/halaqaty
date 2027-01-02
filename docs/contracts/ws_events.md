# WebSocket Events Catalogue

Real-time communication in Halaqaty uses a persistent WebSocket connection per authenticated session. This document defines all events exchanged between the Flutter client and the Go backend.

## Connection

### Handshake

1. Client fetches a short-lived realtime ticket via `POST /api/v1/realtime/tickets` (valid for 60 seconds).
2. Client connects: `wss://api.halaqaty.app/api/v1/ws?token=<ticket>`
3. Server validates the ticket, revalidates the user's authorized circle topics, upgrades the connection, and adds a session topic only after a successful authorized join. The ticket only admits the connection and its subscriptions: once open, the connection keeps receiving events after the ticket expires, and each delivery rechecks the backend session and the current membership. The server also rechecks the backend session at the handshake (HTTP 401) and before each subscription and command: once that device has signed out, it closes the connection. If the check itself fails, the handshake gets HTTP 503 and a command gets an `error`; the client may try again.

The generic ticket establishes shared transport only. It never authorizes a media-room join; the caller must still use the authenticated session start/join REST operation to obtain their own media connection. Circle chat may reuse circle topics without an active session.

### Heartbeat

- Client sends `{"type": "ping"}` every 30 seconds. The app also sends a WebSocket protocol ping every 10 seconds and reconnects when one goes unanswered, so a network that vanishes is noticed within about 20 seconds.
- Server responds `{"type": "pong", "server_time": "<ISO8601>"}`.
- The server answers a protocol ping with a pong that carries the same payload. If several pings wait for a slow connection, it answers only the newest. A protocol ping does not replace the `ping` message: the server closes a connection after 90 seconds without a `ping` message or a protocol pong.
- Connection is considered dead after 3 missed pong responses; client reconnects automatically.

### Connection limit

- A user may hold 3 open connections by default (`AUTH_WS_MAX_CONNECTIONS_PER_USER`).
- When a handshake arrives at the limit, the server sends a WebSocket protocol ping to that user's open connections and waits up to 3 seconds. It closes those that send no frame in that time, so sockets left behind by a network change do not block a reconnect. Connections that answer stay open. WebSocket libraries answer protocol pings automatically; the app does nothing.
- If the user is still at the limit, the handshake is refused with HTTP 429. A handshake at the limit can therefore take up to about 3 seconds.

---

## Event Envelope

All events follow this envelope schema:

```json
{
  "type": "event.name",
  "payload": { ... },
  "timestamp": "2024-01-15T10:30:00Z",
  "request_id": "optional-client-correlation-id"
}
```

**Erased people.** A person who deleted their account without leaving their name
has no identity in any payload: their ID and name fields are `null`, as in REST.
Only events about earlier history can carry them: `queue.state`,
`queue.entry_updated`, `queue.grade_submitted`, the two opt-out events,
`chat.message`, `chat.message_deleted`, and `chat.message_read`. A `session.*`
event never does, because it describes a live session.

## Event Flow Overview

```mermaid
graph LR
    subgraph Server["⚙️ Go Backend (WebSocket Hub)"]
        HUB["Hub\nroutes events\nto rooms"]
    end

    subgraph SC["Server → Client (push)"]
    direction TB
        BCAST["📢 Broadcast\nto authorized topic subscribers\n─────────────────\nqueue.* (F-003)\nsession.started · session.snapshot · session.ended\nsession.participant_joined · session.participant_left\nsession.hand_raised · session.hand_lowered\nsession.lock_changed · session.participant_muted\nsession.participant_removed\nchat.* (F-004)\nerror"]
        TARGET["🎯 Targeted\nto one client only\n─────────────────\nqueue.your_turn\nqueue.next_soon\nsession.speak_requested\nchat.message_read\nnotification.updated (F-008)"]
    end

    subgraph CS["Client → Server (commands)"]
        direction TB
        CMD["📤 WS Commands\n─────────────────\ncmd.raise_hand\ncmd.lower_hand\nping (heartbeat)"]
        REST_NOTE["📡 Low-latency actions\nuse WS commands;\nCRUD uses REST API"]
    end

    HUB -->|"authorized topic broadcast"| BCAST
    HUB -->|"user-targeted"| TARGET
    CMD --> HUB
```

> **Emission status:** every `session.*` event above is emitted in the current
> build — see [Session Events](#session-events).

---

### Queue Event Envelope and Recovery

Every `queue.*` event uses the existing authorized F-005 session topic and
includes a stable `event_id` plus UTC `occurred_at`. Round-scoped payloads include
`session_id`, `round_id`, and the committed monotonic round `version`; the
session-scoped policy event carries its policy version instead. Delivery
is at-least-once: clients deduplicate by `event_id`, ignore stale versions, and
re-fetch `GET /sessions/{id}/queue` after reconnect, an unknown event, or a
version gap. Events never carry a media credential, endpoint, room reference,
provider identifier, or URL containing media material.

Subscribing to the topic does not by itself authorize later `queue.*` delivery.
For every event projected from the queue outbox, the server checks at delivery
that the recipient is still a circle member, was not removed from the session,
and still has an active backend session on that connection, and checks current
grade visibility for `queue.grade_submitted`. Once a removal from the circle or
the session, or a logout, commits, later checks deny that user or device, even
on an open connection. The user's other signed-in devices are unaffected. Losing
the media connection is not a removal. Once the circle is archived, nobody
receives these events, managers included; REST reads are unchanged. If the check itself fails, delivery is
retried through the outbox.

### `queue.state` (Server → Client)

Sent after an authorized session-topic subscription or explicit reconciliation.
The payload matches the visibility-filtered REST `QueueState` shape, except entry
IDs use `queue_entry_id` for event-catalog clarity.

```json
{
  "type": "queue.state",
  "event_id": "uuid",
  "occurred_at": "2026-08-23T10:15:30Z",
  "payload": {
    "session_id": "uuid",
    "round_id": "uuid",
    "round_number": 1,
    "round_type": "revision",
    "lifecycle": "active",
    "surah_id": 2,
    "surah_name_arabic": "البقرة",
    "surah_name_transliterated": "Al-Baqarah",
    "from_ayah": 1,
    "to_ayah": 10,
    "grading_required": true,
    "selected_entry_id": "uuid",
    "version": 4,
    "policy": {
      "population": "present_at_activation",
      "unfinished_finalization": "mark_unfinished_skipped",
      "opt_out": "approval_required",
      "grade_visibility": "managers_and_student",
      "grade_correction": "audited_any_time",
      "version": 1
    },
    "preorder": [
      { "student_id": "uuid", "student_name": "Ahmad Al-Rashid", "position": 1 }
    ],
    "entries": [
      {
        "queue_entry_id": "uuid",
        "student_id": "uuid",
        "student_name": "Ahmad Al-Rashid",
        "position": 1,
        "status": "reciting",
        "version": 2
      }
    ]
  }
}
```

In `entries`, `student_id` and `student_name` are `null` for an erased person.
`preorder` lists only open accounts.

**Queue entry statuses:** `waiting` | `reciting` | `completed` | `skipped` | `opted_out`

> **Cross-reference:** `queue_entry_id` in WebSocket events corresponds to `QueueEntry.id` in the REST API (`GET /sessions/{id}/queue`). The WS events use the longer name for clarity in event payloads; the REST schema uses `id` following standard JSON API conventions.

---

### `queue.entry_updated` (Server → Client)

Broadcast to all session participants when a single queue entry changes status.

```json
{
  "type": "queue.entry_updated",
  "event_id": "uuid",
  "occurred_at": "2026-08-23T10:16:00Z",
  "payload": {
    "session_id": "uuid",
    "round_id": "uuid",
    "queue_entry_id": "uuid",
    "student_id": "uuid-or-null",
    "old_status": "waiting",
    "new_status": "reciting",
    "position": 1,
    "entry_version": 2,
    "version": 5
  }
}
```

Grade/note are absent from this broadcast. Authorized recipients obtain their
visibility-filtered projection from `queue.state` or REST.

---

### `queue.your_turn` (Server → Client, targeted)

Sent only to the student whose turn it is. Triggers the "Your turn!" notification.

```json
{
  "type": "queue.your_turn",
  "event_id": "uuid",
  "occurred_at": "2026-08-23T10:20:00Z",
  "payload": {
    "session_id": "uuid",
    "round_id": "uuid",
    "queue_entry_id": "uuid",
    "round_type": "revision",
    "surah_id": 2,
    "surah_name": "Al-Baqarah",
    "from_ayah": 1,
    "to_ayah": 10,
    "version": 6
  }
}
```

Only when the range ends in another Surah, the payload adds `to_surah_id` and
`to_surah_name`, and `to_ayah` is an Ayah of that Surah.

---

### `queue.next_soon` (Server → Client, targeted)

Sent to the next waiting student after order or selection changes to give them time to prepare.

```json
{
  "type": "queue.next_soon",
  "event_id": "uuid",
  "occurred_at": "2026-08-23T10:20:00Z",
  "payload": {
    "session_id": "uuid",
    "round_id": "uuid",
    "queue_entry_id": "uuid",
    "position": 2,
    "version": 6
  }
}
```

---

### `queue.reordered` (Server → Client)

Broadcast after a manager changes the durable order, by either control:

- `preorder_students` — full-list replace of pre-set candidates (round `prepared` only);
- `entry_move` — one `waiting` entry repositioned in the active round (permitted while another entry recites; the `reciting` entry is never moved).

`ordered_ids` is the resulting complete order (candidate student IDs for
`preorder_students`; the full round entry order for `entry_move`).

```json
{
  "type": "queue.reordered",
  "event_id": "uuid",
  "occurred_at": "2026-08-23T10:17:00Z",
  "payload": {
    "session_id": "uuid",
    "round_id": "uuid",
    "order_kind": "entry_move",
    "ordered_ids": ["uuid1", "uuid2"],
    "version": 3
  }
}
```

---

### `queue.round_started` (Server → Client)

Emitted when a prepared round activates. Activation is automatic in round-number
order: the first prepared round activates when the session is live and no round
is active, and each subsequent prepared round activates when the previous round
finalizes, including after reset. Queue activation does not change participant
audio permission. No manager activate action exists.

```json
{
  "type": "queue.round_started",
  "event_id": "uuid",
  "occurred_at": "2026-08-23T10:15:30Z",
  "payload": {
    "session_id": "uuid",
    "round_id": "uuid",
    "round_number": 2,
    "round_type": "revision",
    "lifecycle": "active",
    "surah_id": 3,
    "surah_name": "Al-Imran",
    "from_ayah": 1,
    "to_ayah": 20,
    "grading_required": true,
    "version": 1
  }
}
```

Only when the range ends in another Surah, the payload adds `to_surah_id` and
`to_surah_name`, and `to_ayah` is an Ayah of that Surah.

---

### `queue.grade_submitted` (Server → Client, visibility-filtered)

Sent only to recipients permitted by the current grade/note visibility policy
when a completed turn is graded or corrected. Current teachers/supervisors and
the graded student receive it under every policy while they are still circle
members and not removed from the session; other such members receive it only when
`grade_visibility` is `all_participants`.

```json
{
  "type": "queue.grade_submitted",
  "event_id": "uuid",
  "occurred_at": "2026-08-23T10:30:00Z",
  "payload": {
    "session_id": "uuid",
    "round_id": "uuid",
    "queue_entry_id": "uuid",
    "student_id": "uuid-or-null",
    "grade": "excellent",
    "notes": "Masha'Allah, strong tajweed",
    "entry_version": 3,
    "version": 8
  }
}
```

**Grade values:** `excellent` | `good` | `acceptable` | `needs_review` | `repeat`

Actor attribution remains in redacted audit telemetry; delivery infrastructure
must not log notes.

---

### `queue.advanced` (Server → Client)

Broadcast after a manager durably selects the next waiting entry. Selection does
not itself change the entry to `reciting`.

```json
{
  "type": "queue.advanced",
  "event_id": "uuid",
  "occurred_at": "2026-08-23T10:18:00Z",
  "payload": {
    "session_id": "uuid",
    "round_id": "uuid",
    "selected_entry_id": "uuid",
    "version": 9
  }
}
```

---

### `queue.round_finalized` (Server → Client)

```json
{
  "type": "queue.round_finalized",
  "event_id": "uuid",
  "occurred_at": "2026-08-23T11:00:00Z",
  "payload": {
    "session_id": "uuid",
    "round_id": "uuid",
    "round_number": 1,
    "reason": "reset",
    "version": 12
  }
}
```

`reason` is `reset`, `finished` (a manager finished the round without starting a
new one; the lowest prepared round, if any, then starts), or `session_ended`. Session-end convergence finalizes the
active round and every never-activated prepared round (permanently inert,
retained); each emits this event with reason `session_ended`. Finalization never
means the F-005 session end waited for queue cleanup.

---

### `queue.round_prepared` (Server → Client, targeted)

Sent only to current teachers and supervisors when a round is prepared while
another is active. Payload: `session_id`, `round_id`, `round_number`, and
`version`, all of the prepared round. The app then reads the queue state, which
shows the round as `next_prepared_round`. Students receive neither the event nor
that field.

---

### `queue.policy_changed` (Server → Client)

Broadcast after a prospective closed-policy change. The payload contains the
current `population`, `unfinished_finalization`, `opt_out`, `grade_visibility`,
`grade_correction`, and policy `version`; it contains no prior values or notes.

---

### `queue.opt_out_requested` (Server → Client, targeted)

Sent only to current teachers/supervisors when an `approval_required` request is
pending. Payload: `session_id`, `round_id`, `request_id`, `queue_entry_id`,
`student_id` (or `null`), and round `version`. Auto-approved opt-outs do not emit this event.
A manager who connects later finds the request in the queue state
(`opt_out_request` on the entry).

---

### `queue.opt_out_declined` (Server → Client, targeted)

Sent only to current teachers/supervisors and the requesting student when a
request is declined and the turn is kept, including when a manager starts that
student's recitation while the request is still pending. Same payload as
`queue.opt_out_requested`; the round `version` does not change. An approval is
announced by `queue.entry_updated`.

---

## Session Events

**Emission status:** every event in this section is implemented and live
(`session.started` and the participant events since F-005 T112). Delivery is
best effort and at least once: each event carries an `event_id` and a
`timestamp`, a failed delivery never undoes the change, and a client that
missed events reads the current state from `session.snapshot` on reconnect.
Background and closed-app notifications still come from `notification.updated`
(F-008).

### `session.started` (Server → Client)

Broadcast on the `circle.{circle_id}` topic when a session goes live, to
connections whose device session is still valid and whose user is still a
member of the active circle. This event announces availability; receiving it
does not authorize or automatically join the recipient to the media room. Every
start of one session, including a planned one started from the calendar, uses
the same `event_id` (`session.started:{session_id}`), so it is delivered once.

Connection credentials are never included in broadcast events. Each participant
obtains an identity-specific `media_connection` through the authorized session
start or join REST operation after current identity, device session, membership,
session state, lock, removal, and capacity checks.

```json
{
  "type": "session.started",
  "event_id": "session.started:uuid",
  "timestamp": "2026-12-22T18:00:00Z",
  "payload": {
    "session_id": "uuid",
    "circle_id": "uuid"
  }
}
```

---

### `session.ended` (Server → Client)

Broadcast to the session's participants who are still circle members and were not
removed, when a teacher or supervisor ends the session or the system ends it
(`idle_timeout` after 5 minutes empty, `duration_limit` at 4 hours). `ended_by`
is null for system endings. Delivery is best effort: a client that was offline
learns of the ending from the session list.

```json
{
  "type": "session.ended",
  "event_id": "session.ended:uuid",
  "timestamp": "2026-12-19T18:00:00Z",
  "payload": {
    "session_id": "uuid",
    "ended_by": null,
    "end_reason": "duration_limit",
    "duration_seconds": 14400
  }
}
```

---

### `session.snapshot` (Server → Client)

Sent to a successfully joined participant after join or reconnect. It contains
authoritative session and current-presence/hand state only; it never contains a
media credential or provider room reference.

```json
{
  "type": "session.snapshot",
  "timestamp": "2024-01-15T10:30:00Z",
  "payload": {
    "session": { "id": "uuid", "status": "active", "is_locked": false },
    "participants": []
  }
}
```

---

### `session.participant_joined` (Server → Client)

Broadcast to all session participants when someone starts, joins or reconnects
to the session, or a presence repair finds them connected again.
`display_name` and `role` are the ones the participant list shows. A rejoin
sends it again for someone already listed, so clients update the existing entry.

```json
{
  "type": "session.participant_joined",
  "payload": {
    "session_id": "uuid",
    "user_id": "uuid",
    "display_name": "Fatima Al-Zahra",
    "role": "student"
  }
}
```

---

### `session.participant_left` (Server → Client)

Broadcast to all session participants when someone leaves, or a presence repair
finds their connection gone. A removal is announced by
`session.participant_removed` instead.

```json
{
  "type": "session.participant_left",
  "payload": {
    "session_id": "uuid",
    "user_id": "uuid"
  }
}
```

---

### `session.hand_raised` (Server → Client)

`session.hand_raised` and `session.hand_lowered` use the same recipient check at
delivery as `queue.*` events: current circle member, not removed from the
session, an active backend session on that connection, and a circle that is not
archived. If the check itself fails, nobody receives the event and the sender
gets an `error`. The hand state is already saved by then, and repeating the
command delivers the event.

```json
{
  "type": "session.hand_raised",
  "payload": {
    "session_id": "uuid",
    "participant_id": "uuid",
    "participant_name": "Omar Abdullah"
  }
}
```

### `session.hand_lowered` (Server → Client)

```json
{
  "type": "session.hand_lowered",
  "payload": {
    "session_id": "uuid",
    "participant_id": "uuid",
    "participant_name": "Omar Abdullah",
    "hand_raised_at": null
  }
}
```

### `session.lock_changed` (Server → Client)

Implemented (F-020). Broadcast to the session's authorized subscribers, the same
recipients as `session.ended`, each time a teacher or supervisor locks or
unlocks the room through `POST /sessions/{id}/lock`. Every accepted request is
announced, including one that repeats the current value; a refused request
announces nothing. `changed_by` is the user who made the change. Delivery is
best effort and never undoes the change: a client that missed it reads
`is_locked` from the session on reconnect.

```json
{
  "type": "session.lock_changed",
  "event_id": "session.lock_changed:uuid:true:1766397600000000000",
  "timestamp": "2026-12-22T10:00:00Z",
  "payload": { "session_id": "uuid", "locked": true, "changed_by": "uuid" }
}
```

`event_id` is opaque; clients use it only to drop a repeated delivery.

### `session.speak_requested` (Server → Client, targeted)

Sent only to the asked participant's devices in that session, after a teacher or supervisor asks them to speak. Live only: not stored, not replayed, and no push. It never opens a microphone or changes the queue. Clients show it once per `event_id`.

```json
{
  "type": "session.speak_requested",
  "event_id": "uuid",
  "occurred_at": "2026-12-19T18:00:00Z",
  "payload": { "session_id": "uuid", "requested_by_role": "teacher", "expires_at": "2026-12-19T18:00:20Z" }
}
```

### `session.participant_muted` / `session.participant_removed` (Server → Client)

Broadcast to all session participants when a teacher or supervisor mutes or
removes someone; `changed_by` is that manager. Muting everyone sends one
`session.participant_muted` per person present. A mute is refused unless the
session is live and the person is in it. A removal is announced only while the
session is live and only the first time; the removed person no longer receives
session events and learns of it from the media disconnect. Each mute and each
first removal is also written to the audit log, with no message content.

```json
{
  "type": "session.participant_muted",
  "payload": { "session_id": "uuid", "user_id": "uuid", "changed_by": "uuid" }
}
```

---

## Chat Events

F-004 reuses this authenticated socket and the authorized `circle.{circle_id}` topics; LiveKit remains audio-only. Every durable chat event includes `event_id` and `occurred_at`. Delivery is at least once, and clients reconcile authoritative state through the REST chat endpoints. F-004 emits no Firebase/FCM trigger; F-008 owns all background and closed-app notifications.

**Emission status:** `chat.message`, `chat.message_read`, `chat.message_deleted`, and best-effort `chat.typing` are implemented and live; `cmd.chat.typing` is accepted by the backend. Clients still reconcile authoritative deletion state through REST after reconnects or event gaps.

### `chat.message` (Server → Client)

Emitted after durable acceptance. Group messages go only to currently authorized circle-topic subscribers. Once the circle is archived, no group event is delivered, including a delayed or retried one; retained history stays readable over REST. This also covers `chat.message_deleted` and `chat.message_read` for group messages. Direct messages go to the currently eligible pair's authenticated user connections without selecting or disclosing one qualifying circle. Immediately before every write, the server revalidates the connection's backend session and current PostgreSQL group/DM authorization; a stale audience snapshot never grants delivery. The payload is a redacted subset of the REST `Message` projection — identifiers, type, server timestamps, delivery state, and `content` for text messages only. Media URLs, read receipts, and sender names are REST-only and never broadcast (SR-006).

Blocking (F-004 T102, ADR-042) adds no event. A group `chat.message` and a group `chat.typing` from a person the connection's user has blocked are not delivered to that user; everyone else still receives them. A block in either direction makes a pair ineligible, so direct `chat.message`, `chat.message_deleted`, `chat.message_read` and direct `chat.typing` stop both ways, as for any ineligible pair. After a block or an unblock, the client reloads the affected conversation over REST.

```json
{
  "type": "chat.message",
  "event_id": "uuid",
  "occurred_at": "2026-09-03T10:30:00Z",
  "payload": {
    "id": "uuid",
    "circle_id": "uuid",
    "sender_id": "uuid",
    "message_type": "text",
    "content": "السلام عليكم",
    "sent_at": "2026-09-03T10:30:00Z",
    "delivery_status": "delivered"
  }
}
```

A private message has `circle_id: null` and names its recipient in `dm_peer_id`,
which is `null` when that person was erased.

**Message types:** `text` | `voice` | `image` | `file`

---

### `chat.message_deleted` (Server → Client)

```json
{
  "type": "chat.message_deleted",
  "event_id": "uuid",
  "occurred_at": "2026-09-03T10:31:00Z",
  "payload": {
    "message_id": "uuid",
    "circle_id": "uuid-or-null",
    "dm_peer_id": "uuid-or-null",
    "deleted_at": "2026-09-03T10:31:00Z"
  }
}
```

When both `circle_id` and `dm_peer_id` are `null`, the message was private and its
recipient was erased; clients match it by `message_id`.

Clients immediately remove message, media, and quoted reply content. Object keys and moderation reasons are never broadcast.

---

### `chat.message_read` (Server → Client)

Targeted to the message sender after the read fact is stored idempotently. A
request that marks several messages sends each sender at most one event.
`message_ids` lists that sender's messages from the request, newest first,
without any deleted since or sent before the sender's current membership
period. `message_id` repeats the first of them for apps from before
`message_ids`; such an app shows the other messages as read when it next loads
the history. For each event the server looks at the 500 conversation messages up
to the newest marked one (for a direct chat, the sender's 500), so a mark
further back is stored but not announced.

```json
{
  "type": "chat.message_read",
  "event_id": "uuid",
  "occurred_at": "2026-09-03T10:32:00Z",
  "payload": {
    "message_id": "uuid",
    "message_ids": ["uuid", "uuid"],
    "reader_id": "uuid-or-null",
    "read_at": "2026-09-03T10:32:00Z"
  }
}
```

---

### `chat.typing` (Server → Client)

For a direct indicator, `dm_peer_id` is receiver-relative: it equals
`user_id` (the typing peer), not the receiving user's ID. In the client
command, `dm_peer_id` instead identifies the intended recipient.

```json
{
  "type": "chat.typing",
  "event_id": "uuid",
  "occurred_at": "2026-09-03T10:32:05Z",
  "payload": {
    "user_id": "uuid",
    "circle_id": "uuid-or-null",
    "dm_peer_id": "uuid-or-null",
    "is_typing": true,
    "expires_at": "2026-09-03T10:32:10Z"
  }
}
```

---

## Client → Server Commands

Clients can send hand commands over the WebSocket as an alternative to REST for low-latency actions. Any active session participant may send them.

### `cmd.chat.typing`

Exactly one context field is required. The server rechecks current authorization, rate limits the command, and does not persist it. Receivers clear the indicator after five seconds even when a stop event is lost.

```json
{
  "type": "cmd.chat.typing",
  "request_id": "uuid",
  "payload": {
    "circle_id": "uuid-or-null",
    "dm_peer_id": "uuid-or-null",
    "is_typing": true
  }
}
```

### `cmd.raise_hand`

```json
{
  "type": "cmd.raise_hand",
  "payload": {
    "session_id": "uuid"
  }
}
```

### `cmd.lower_hand`

```json
{
  "type": "cmd.lower_hand",
  "payload": {
    "session_id": "uuid"
  }
}
```

---

## Error Events

### `error` (Server → Client)

Sent when the server cannot process a client command.

```json
{
  "type": "error",
  "payload": {
    "code": "QUEUE_NOT_ACTIVE",
    "message": "No active round in this session",
    "request_id": "optional-correlation-id"
  }
}
```

**Error codes:** `UNAUTHORIZED` | `QUEUE_NOT_ACTIVE` | `INVALID_PAYLOAD` | `RATE_LIMITED` | `SESSION_ENDED`

---

## Notification Events

### `notification.updated` (Server → authenticated user)

Sent only to the authenticated recipient after a notification or read-state
transition commits. It is a state-change hint; the REST API remains authoritative
for the recipient's history and unread count. Preference-muted notifications
still update passive history and unread state, but do not produce a foreground
alert.

```json
{
  "type": "notification.updated",
  "payload": {
    "notification_id": "optional UUID",
    "unread_count": 3
  },
  "timestamp": "UTC ISO 8601"
}
```

- Include `notification_id` for a single notification creation or read update;
  omit it for a bulk read-all/count invalidation.
- `unread_count` is the server-authoritative count after the committed change.
- The event contains no title/body, private source content, media data, token, or
  deep-link URL. Clients fetch the item from `GET /notifications`.
- Delivery may be duplicated or missed. Clients replace the displayed count and
  reconcile through REST after reconnect, app resume, or account switch; push
  receipt never increments the count.

## Event Delivery Guarantees

| Event | Delivery | Deduplication |
|-------|----------|---------------|
| `queue.*` | At-least-once (authorized broadcast or targeted delivery) | Client deduplicates by `event_id`, ignores stale versions, and re-fetches on gaps |
| `session.hand_raised`, `session.hand_lowered` | Best effort; recipients are rechecked at delivery, and a failed check returns an `error` to the sender | Same as other `session.*` events; `session.snapshot` carries the saved hand state |
| Other `session.*` | At-least-once | Client deduplicates by event ID when supplied, otherwise by `session_id`, type, affected user, and monotonic state version |
| `chat.message`, `chat.message_deleted`, `chat.message_read` | At-least-once via transactional chat outbox; per-client session/authorization recheck immediately before delivery (recheck failure aborts delivery and retries through the outbox) | Client deduplicates by `event_id` and re-fetches REST state on gaps |
| `notification.updated` | User-targeted state hint; may be duplicated or missed | Replace unread count and reconcile history through REST |
| `chat.typing` | Best effort; expires after 5 seconds | Latest state per user and chat context wins |
| `queue.your_turn` | At-least-once; F-008 may add FCM projection | Client shows once per `event_id` and re-fetches authoritative state |

> **Source of truth:** PostgreSQL is always the source of truth. On F-005 reconnection, clients obtain a fresh realtime ticket and re-fetch the authorized session participant snapshot; F-003 queue clients re-fetch `GET /sessions/{id}/queue`; F-004 chat clients re-fetch the appropriate circle or direct-message REST history rather than relying solely on WebSocket events. Group chat uses circle topics; DM delivery targets authenticated eligible-user connections directly and does not route through an arbitrary qualifying circle.
