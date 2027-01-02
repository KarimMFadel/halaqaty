# Halaqaty — Technical Architecture

> **Version:** 1.0 | **Status:** Planning Phase | **Last Updated:** 2026

**Related Documents:** [product/PRD.md](../../management/product/PRD.md) · [planning/PROJECT_PLAN.md](../../management/planning/PROJECT_PLAN.md) · [deployment/DEPLOYMENT.md](../deployment/DEPLOYMENT.md) · [README.md (ADR index)](./README.md) · [../../../DEVELOPMENT.md](../../../DEVELOPMENT.md) · [collaboration/AGENT_COLLABORATION_GUIDE.md](../collaboration/AGENT_COLLABORATION_GUIDE.md)

> **Key architectural decisions** (framework choice, state management, auth boundary, migrations) are documented as ADRs in [`./adr/`](./adr/) — see [`./README.md`](./README.md) for the live index.

---

## Table of Contents

1. [System Overview Diagram](#1-system-overview-diagram)
2. [Communication Protocols](#2-communication-protocols)
3. [Session-Media Provider + Flutter Integration](#3-session-media-provider--flutter-integration)
4. [Database Schema](#4-database-schema)
5. [API Endpoint Planning](#5-api-endpoint-planning)
6. [Security Considerations](#6-security-considerations)

---

## 1. System Overview Diagram

```mermaid
graph TD
    subgraph CLIENT["📱 Client Layer"]
        Flutter["Flutter App\n(iOS · Android · Web)"]
        subgraph UI["UI Modules"]
            AuthUI["Auth UI"]
            CirclesUI["Circles UI"]
            ChatUI["Chat UI"]
            SessionUI["Session UI\n(Queue + Media)"]
        end
        Pkgs["livekit_client · firebase_auth\nfirebase_messaging · riverpod"]
    end

    subgraph BACKEND["⚙️ Backend Layer"]
        subgraph GoServer["Go Backend (net/http)"]
            REST["REST API\n/api/v1/*"]
            WSHub["WebSocket Hub\n(Chat · Queue · Presence)"]
            LKMgr["Media Adapter\n(LiveKit in MVP)"]
        end
        REST --> LKMgr
        WSHub --> LKMgr
    end

    subgraph DATA["🗄️ Data & Services Layer"]
        PG[("PostgreSQL 18\nPrimary DB\n(source of truth)")]
        RustFS[("RustFS\nFile Store\n(voice · images · files)")]
        LK["LiveKit SFU\n(WebRTC · audio-only MVP)"]
        FB["Firebase\nAuth (identity)\nFCM (push notifs)"]
        CF["Cloudflare\nDNS · TLS"]
    end

    Flutter -->|"HTTPS/REST\nAuth · CRUD"| REST
    Flutter -->|"WebSocket\nChat · Queue · Presence"| WSHub
    Flutter -->|"WebRTC\naudio via LiveKit"| LK

    REST <-->|"pgx queries"| PG
    WSHub <-->|"pgx queries"| PG
    LKMgr <-->|"LiveKit SDK"| LK
    REST -->|"FCM dispatch"| FB
    REST -->|"file upload/serve"| RustFS
```

---

## 2. Communication Protocols

### 2.1 HTTPS / REST API

**Used for:** All standard CRUD operations, authentication, file uploads, configuration.

- Stateless request-response model
- JWT authentication header: `Authorization: Bearer <token>`
- JSON request/response bodies
- Standard HTTP status codes
- Versioned: `/api/v1/...`

**When to use REST (not WebSocket):**
- Creating/reading/updating/deleting resources (circles, sessions, users, progress records)
- File upload (photos, voice notes — multipart to presigned RustFS URL)
- Authentication token exchange
- Long-form data retrieval (history, reports)

### 2.2 WebSocket (Real-time)

**Used for:** Real-time communication that requires low latency and server-push capability.

**WebSocket connection lifecycle:**

```mermaid
sequenceDiagram
    participant C as Flutter Client
    participant API as Go REST API
    participant WS as WebSocket Hub
    participant DB as PostgreSQL

    C->>API: POST /realtime/tickets
    API->>DB: verify current device session and eligible circle topics
    DB-->>API: authorized circle topics
    API-->>C: { token, expires_at } (60s TTL)

    C->>WS: WSS wss://api.halaqaty.app/api/v1/ws?token=<ws_token>
    WS->>DB: validate ticket and revalidate subscriptions
    DB-->>WS: circle topics, session topics after authorized join
    WS-->>C: connection upgraded ✓
    Note over WS: client registered in Hub rooms<br/>(circle IDs, session IDs)

    loop Every 30 seconds
        C->>WS: { "type": "ping" }
        WS-->>C: { "type": "pong", "server_time": "..." }
    end

    Note over C,WS: On disconnect → Hub removes client<br/>Client reconnects + re-fetches state via REST
```

### 2.5 Real-Time Data Flow — End-to-End Example

How a teacher prepares a queue round, then automatic activation propagates when
the F-005 session becomes live:

```mermaid
sequenceDiagram
        participant T as Teacher (Flutter)
        participant API as Go REST API
        participant DB as PostgreSQL
        participant Hub as WebSocket Hub
        participant S as Student (Flutter)
        participant O as Other Students

        rect rgba(80,160,255,0.15)
            Note over T,O: Teacher prepares a new recitation round
            T->>+API: POST /sessions/{id}/queue/rounds<br/>{ surah_id:2, from_ayah:1, to_ayah:10 }
            API->>DB: INSERT prepared recitation_queue (round 1, surah_id=2)
            DB-->>API: prepared QueueState
            API-->>-T: 201 QueueState { lifecycle: prepared }
            Note over API,DB: F-005 session becomes live, no active round exists
            API->>DB: Activate lowest prepared round and materialize entries per policy
            API->>Hub: emit queue.round_started to session room
            Hub-->>T: queue.round_started { round_number:1, surah_id:2, ... }
            Hub-->>O: queue.round_started { round_number:1, surah_id:2, ... }
            Hub-->>S: queue.round_started { round_number:1, surah_id:2, ... }
        end

        rect rgba(80,200,120,0.15)
            Note over T,O: First student's turn begins
            API->>Hub: emit queue.your_turn to Student S (targeted)
            Hub-->>S: queue.your_turn { queue_entry_id, surah_id:2, from_ayah:1, to_ayah:10 }
            API->>Hub: emit queue.entry_updated to all (broadcast)
            Hub-->>T: queue.entry_updated { new_status: reciting, student_id: S }
            Hub-->>O: queue.entry_updated { new_status: reciting, student_id: S }
        end

        rect rgba(255,170,60,0.15)
            Note over T,O: Participant raises hand (WS command — no REST round-trip)
            S->>Hub: cmd.raise_hand { session_id }
            Hub->>DB: log raise_hand event
            Hub-->>T: session.hand_raised { student_id, student_name }
            Hub-->>O: session.hand_raised { student_id, student_name }
        end
```

**Event Envelope (all events):**
```json
{
  "type": "event.name",
  "payload": { "...": "..." },
  "timestamp": "2024-01-15T10:30:00Z",
  "request_id": "optional-client-correlation-id"
}
```

**Server → Client event types:**

| Type | Description |
|------|-------------|
| `queue.state` | Full queue snapshot — sent on join or queue reset |
| `queue.entry_updated` | Single queue entry status change |
| `queue.your_turn` | Targeted: notifies the student whose turn it is |
| `queue.next_soon` | Targeted: notifies the student who is next (position 2) |
| `queue.reordered` | Teacher manually reordered the queue |
| `queue.round_started` | New recitation round started |
| `queue.advanced` | Manager selected the next waiting entry without starting it |
| `queue.round_finalized` | A round became immutable: after a reset, a manager finishing it (F-020; the lowest prepared round then starts), or the session end |
| `queue.round_prepared` | Targeted to current teachers and supervisors: a round was prepared while another is active (F-020) |
| `queue.policy_changed` | Closed session queue policy changed prospectively |
| `queue.opt_out_requested` | Targeted to managers for a pending approval |
| `queue.opt_out_declined` | Targeted to managers and the requesting student when the turn is kept |
| `queue.grade_submitted` | Grade recorded for a completed turn; visibility follows session queue policy (default: managers and graded student) |
| `session.started` | Session went live; contains session metadata only (credentials come from authorized start/join REST responses) |
| `session.ended` | Session ended by teacher or supervisor, or automatically by duration/idle policy |
| `session.participant_joined` | A participant joined the session |
| `session.participant_left` | A participant left the session |
| `session.hand_raised` | A participant raised their hand |
| `session.lock_changed` | A teacher or supervisor locked or unlocked the room; every accepted change is announced (F-020) |
| `chat.message` | New circle message delivered |
| `chat.message_read` | Recipient read a message (sent to sender) |
| `chat.typing` | Typing indicator |
| `error` | Server could not process a client command |

**Client → Server command types:**

| Type | Description |
|------|-------------|
| `cmd.raise_hand` | Participant raises hand in session |
| `cmd.lower_hand` | Participant lowers hand in session |
| `ping` | Heartbeat (every 30 s) |

> **Source of truth for all event schemas and payloads:** [`docs/contracts/ws_events.md`](../../contracts/ws_events.md)

> **Reconnection:** on reconnect, clients re-fetch state via REST (`GET /api/v1/sessions/{id}/queue`, etc.) rather than relying solely on buffered WebSocket events. The live room keeps retrying a dropped connection with a fresh ticket, at growing random waits of at most 30 seconds, and offers Try again after three failed attempts (OQ-052, ADR-017). Media is not reconnected for a realtime drop; when media itself is lost, the app joins again with the microphone off.

### 2.3 Session Media via Provider Boundary (MVP Audio-Only with LiveKit)

**Used for:** Audio streaming in live sessions for MVP (video remains post-MVP behind feature flag).

- Session and queue code depend on the provider-neutral boundaries defined in [ADR-015](adr/ADR-015-session-media-provider-boundary.md); they never import LiveKit SDK types
- LiveKit is the sole MVP adapter and SFU — it receives each participant's stream and forwards it to all others, without mixing
- This is more scalable than peer-to-peer WebRTC (which doesn't scale beyond ~4 participants)
- Flutter client uses `livekit_client` package (official LiveKit Flutter SDK)
- Go backend uses `livekit-server-sdk-go` for room management and token generation

**Quality levels supported:**
- Audio: Opus codec, 48–64 kbps, mono (sufficient for voice)
- Video (post-MVP feature flag): VP8/VP9, simulcast (low/medium/high), adaptive bitrate

### 2.4 Firebase Cloud Messaging (FCM)

**Used for:** Push notifications when the app is in the background or completely closed.

**Flow — WS online vs FCM offline decision:**

```mermaid
flowchart TD
    E["⚡ Event occurs\n(session starts · your turn · new message)"]
    E --> Q{Is user connected\nvia WebSocket?}
    Q -->|Yes – online / foreground| WS["📨 Deliver via WebSocket\n(zero latency, in-app)"]
    Q -->|No – offline / background| DB[("🗄️ Fetch FCM device\ntokens from PostgreSQL")]
    DB --> FCM["POST Firebase FCM API"]
    FCM --> OS{Platform}
    OS -->|iOS| APNs["🍎 Apple APNs → device"]
    OS -->|Android| AFCM["🤖 Android FCM → device"]
    APNs --> N["🔔 System notification\n(app closed or backgrounded)"]
    AFCM --> N
    WS --> Bell["🔔 In-app notification bell\n+ real-time UI update"]
```

---

## 3. Session-Media Provider + Flutter Integration

### 3.0 Provider Boundary

LiveKit is the only MVP implementation, but it is isolated behind feature-local
compile-time adapters:

- `backend/internal/sessions` owns `SessionMediaGateway` and neutral session/media
  types; `backend/internal/sessions/livekit` owns all LiveKit SDK, credential, room,
  track, and webhook details.
- F-003 imports no media-control or provider type; it records voluntary queue
  order and displayed turn state only. F-005 owns participant audio and explicit
  moderation.
- `mobile/lib/features/sessions/application` owns `MediaSession`; only
  `mobile/lib/features/sessions/data/livekit_media_session.dart` imports
  `livekit_client`.
- Start/join REST operations return an opaque participant-specific
  `media_connection`. WebSocket broadcasts never contain connection credentials.
- MVP constructs the LiveKit adapters directly. Provider identifiers, registries,
  driver switches, and selection flags are deferred until a second provider is
  approved and introduced through ADR-015's session-pinned rollout.

This is a targeted dependency-inversion seam, not a project-wide Clean/Onion
Architecture conversion.

The boundary name deliberately allows a future approved video-session feature,
but the F-005 gateway and mobile contract remain audio-only. Video, camera,
screen-share, recording, and generic capability maps are not added speculatively;
future video extends or composes the seam through its own specification and ADR.

### 3.1 Complete Integration Flow

```mermaid
sequenceDiagram
    participant T as Teacher (Flutter)
    participant API as Go Backend
    participant DB as PostgreSQL
    participant Media as SessionMediaGateway
    participant LK as LiveKit Server
    participant S as Student (Flutter)

    Note over T,S: Step 1 — Teacher starts session
    T->>API: POST /sessions/{id}/start
    API->>DB: Lock session, verify scheduled or active replay
    DB-->>API: Session remains non-joinable while provisioning
    API->>Media: EnsureRoom(session_id)
    Media->>LK: CreateRoom(adapter room ref)
    LK-->>Media: room created ✓
    Media-->>API: room ready
    API->>DB: CAS status='active', media_room_ref=ref
    Note right of API: Activation failure closes the orphan, reconciler repairs crash windows
    API-->>T: { session, media_connection [teacher permissions] }
    T->>LK: LiveKitMediaSession.connect(endpoint, credential)
    LK-->>T: Connected ✓ (WebRTC handshake)
    API--)S: WS session.started { session_id, circle_id } (notification only, no credentials)

    Note over T,S: Step 2 — Student joins
    S->>API: POST /sessions/{id}/join
    API->>DB: verify circle membership
    API->>Media: IssueConnection(participant, audio publish enabled)
    Media->>LK: GenerateToken(uid, CanPublish=true, CanPublishVideo=false)
    LK-->>Media: identity-scoped credential
    Media-->>API: MediaConnection
    API-->>S: { session, media_connection }
    S->>LK: LiveKitMediaSession.connect(endpoint, credential)
    LK-->>S: Connected ✓ (publishes/subscribes to audio streams)

    Note over T,S: Step 3 — Student's turn (manager advances then starts)
    T->>API: POST /sessions/{id}/queue/rounds<br/>{ round_type, surah_id, from_ayah, to_ayah, grading_required }
    API->>DB: INSERT recitation_queue + entries
    T->>API: POST /sessions/{id}/queue/advance
    T->>API: PUT /sessions/{id}/queue/entries/{id}/status<br/>{ status: "reciting", expected_entry_version }
    API--)S: WS queue.your_turn { queue_entry_id, surah_id, from_ayah, to_ayah }
    S->>LK: publishAudioTrack() [48kbps Opus]
    LK-->>T: receives student audio stream ✓

    Note over T,S: Step 4 — Turn ends and completion is recorded atomically
    T->>API: PUT /sessions/{id}/queue/entries/{id}/status<br/>{ status: "completed", grade: "excellent", expected_entry_version }
    API->>DB: UPDATE entry + INSERT one memorization_progress
    API--)S: WS queue.entry_updated { new_status: completed }
    API--)T: WS queue.grade_submitted { grade, student_id }
```

The diagram shows the required safety boundary, not a distributed transaction.
Room references are deterministic, opaque, and non-guessable; the adapter uses
a backend-keyed derivation rather than a literal session ID. Gateway operations are idempotent. A
session becomes joinable only after the room is ready and the `active` transition
commits. If the process crashes between provider and database operations, F-005's
sessions-owned reconciler closes orphan rooms or repairs missing rooms. Ending a
session commits `ended` first to block new joins, then closes the provider room;
failed close operations are retried idempotently.

### 3.2 LiveKit Token Security Flow

The Go backend is the **sole token issuer** — the Flutter client never calls LiveKit APIs directly (Constitution §IV.1). Tokens encode the minimum permission set for each role.

```mermaid
sequenceDiagram
    participant App as Flutter App
    participant Mobile as LiveKitMediaSession
    participant API as Go Backend
    participant DB as PostgreSQL
    participant Adapter as Backend LiveKit Adapter
    participant LK as LiveKit Server

    Note over App,LK: Teacher token — issued on session start
    App->>API: POST /sessions/{id}/start
    API->>DB: verify role = teacher in circle_members
    API->>Adapter: IssueConnection(teacher permissions)
    Adapter->>LK: GenerateToken(uid, RoomAdmin=true,<br/>CanPublish=true, CanPublishVideo=false)
    LK-->>Adapter: identity-specific token
    Adapter-->>API: MediaConnection
    API-->>App: { media_connection }
    App->>Mobile: connect(media_connection)
    Mobile->>LK: room.connect(endpoint, credential) — RoomAdmin=true ✓

    Note over App,LK: Student token — issued on session join
    App->>API: POST /sessions/{id}/join
    API->>DB: verify role = student/supervisor in circle_members
    API->>Adapter: IssueConnection(student audio permissions)
    Adapter->>LK: GenerateToken(uid, RoomAdmin=false,<br/>CanPublish=true, CanPublishVideo=false)
    LK-->>Adapter: identity-specific token
    Adapter-->>API: MediaConnection
    API-->>App: { media_connection }
    App->>Mobile: connect(media_connection)
    Mobile->>LK: room.connect(endpoint, credential) — audio publish enabled ✓

    Note over App,LK: F-003 queue states communicate voluntary order only
    Note over App,LK: explicit F-005 moderator actions handle exceptional cases
```

> **Security invariant:** `CanPublishVideo` is **always** `false` in MVP. The token generation function enforces this unconditionally — no code path can produce a video-enabled token until `FEATURE_VIDEO_ENABLED=true` and an ADR approves the change.

### 3.3 Go Backend — Token Generation Code Pattern

```go
// Using github.com/livekit/server-sdk-go

func generateLiveKitToken(
    apiKey, apiSecret, roomName, identity, name string,
    isTeacher bool,
    canPublishAudio bool, // for students: true only when teacher grants current turn
) (string, error) {
    
    at := auth.NewAccessToken(apiKey, apiSecret)
    
    grant := &auth.VideoGrant{
        RoomJoin:       true,
        Room:           roomName,
        CanPublish:     canPublishAudio, // microphone publish only in MVP turns
        CanPublishVideo: false,          // MVP hard-stop; enable post-MVP via feature flag
        CanSubscribe:   true,
    }
    
    // Teachers get additional permissions
    if isTeacher {
        grant.RoomAdmin = true      // can mute others, remove participants
    }
    
    at.AddGrant(grant).
        SetIdentity(identity).  // userID
        SetName(name).          // display name
        SetValidFor(1 * time.Hour)
    
    return at.ToJWT()
}
```

MVP participant credentials are valid for at most one hour, independently of the
four-hour session maximum, and never beyond the usable session lifecycle. The
adapter derives `MediaConnection.expires_at` from the actual signed credential.
Before or after expiry, Flutter obtains a fresh connection only through an
authenticated, authorized start/join call; session end, removal, or revoked
membership remains terminal.

### 3.4 Flutter — Room Connection Pattern

```dart
// Using livekit_client Flutter package

// This adapter is the only mobile file that imports LiveKit SDK types.
final class LiveKitMediaSession implements MediaSession {
  Room? _room; // Private provider state; never exposed to controllers or UI.

  @override
  Future<void> connect(MediaConnection connection) async {
    final room = Room();
    final roomOptions = RoomOptions(
      defaultAudioPublishOptions: const AudioPublishOptions(
        name: 'recitation',
        audioBitrate: 48000,
      ),
      adaptiveStream: true,
    );

    await room.connect(
      connection.endpoint,
      connection.credential,
      roomOptions: roomOptions,
    );
    _room = room;
    // Map LiveKit events into provider-neutral MediaSession state here.
  }
}
```

Controllers and UI consume only `MediaSession` state. They retry provider-level
reconnect only while the current credential is usable. Near or after expiry they
call the authenticated, idempotent start/join REST operation for a fresh
`MediaConnection`; credentials stay in memory and are never written to storage.

### 3.5 Audio Configuration (Critical)

```dart
// Disable noise suppression and auto-gain for Quran recitation
// Must be set before connecting to the room

await Hardware.instance.setPreferSpeakerOutput(true);

// Platform-level audio processing
final audioConstraints = {
  'echoCancellation': false,   // OFF where the platform permits — preserves natural voice
  'noiseSuppression': false,   // OFF — preserves tajweed phonetics
  'autoGainControl': false,    // OFF — consistent recitation volume
};
```

### 3.6 Network Requirements

Halaqaty sessions are hosted on **Hetzner Nuremberg (EU)**. Target audience is primarily MENA region (Saudi Arabia, UAE, Egypt).

| Route | Approximate RTT | Assessment |
|-------|----------------|------------|
| Riyadh → Hetzner Nuremberg | ~60 ms | ✅ Acceptable for real-time audio |
| Cairo → Hetzner Nuremberg | ~55 ms | ✅ Acceptable |
| Dubai → Hetzner Nuremberg | ~65 ms | ✅ Acceptable |
| Jakarta → Hetzner Nuremberg | ~160 ms | ⚠️ Degraded; acceptable for V1, monitor |

**Bandwidth requirements per session:**
- Audio only (Opus 48 kbps per participant): ~50 kbps upstream per student
- 30-student circle: ~1.5 Mbps total downstream at the server per open microphone
- LiveKit SFU handles fan-out; a participant sends ~50 kbps only while their microphone is open, and receives ~50 kbps for each other open microphone

**Decision:** Stay with Hetzner Nuremberg for Phase 1. 60 ms RTT is within LiveKit's acceptable threshold for voice (< 150 ms). Revisit geographic expansion (Hetzner Ashburn or Singapore) at 500+ concurrent users.

> **⚠️ Investigation pending — server location not yet validated:** No systematic latency benchmarking or region testing has been performed. The 60 ms figure above is an estimate from public ping data, not from actual Hetzner load tests. If pilot teachers in Egypt or Gulf report noticeable audio lag, the first corrective action is to evaluate alternative Hetzner regions (e.g., Helsinki, Singapore) or other providers (e.g., Fly.io, Railway, Vultr) for lower-latency MENA routing. This is a known open item for Phase 1 evaluation.

### 3.7 LiveKit SFU Audio Routing

LiveKit uses a **Selective Forwarding Unit (SFU)** architecture. Each participant with an open microphone uploads one audio stream; LiveKit fans it out to all others without mixing or re-encoding. This is why it scales beyond 4 participants (the ceiling for P2P WebRTC).

Everyone enters with the microphone off and opens it themselves. The recitation queue never decides who can speak ([ADR-020](adr/ADR-020-voluntary-recitation-queue.md)).

```mermaid
graph LR
    subgraph Open["🎙️ Microphone open (any role)"]
        T["Teacher or supervisor\n1× upload, receives others"]
        S1["Student\n1× upload, receives others"]
    end

    subgraph SFU["⚡ LiveKit SFU"]
        FWD["Selective Forwarding Unit\nno mixing · no re-encoding\n1 stream in → N copies out"]
    end

    subgraph Off["🔇 Microphone off (any role)"]
        S2["Participant\nreceives now\ncan open own microphone any time"]
    end

    T <-->|"48kbps per stream"| FWD
    S1 <-->|"48kbps per stream"| FWD
    FWD -->|"48kbps per open microphone"| S2

    note1["❌ P2P WebRTC: N² connections\n30 participants = 870 streams\nimpractical above 4 participants"]
    note2["✅ SFU: each open microphone sends 1 stream\nregardless of audience size"]
```

> **Migration tool:** [golang-migrate v4](https://github.com/golang-migrate/migrate) — sequential SQL files in `backend/migrations/`. See [ADR-006](adr/ADR-006-db-migrations.md) for rationale.

## 4. Database Schema

### 4.0 Domain Enumerations

These are the canonical enum values used in PostgreSQL CHECK constraints and Go backend constants. Product-level human labels are in [FEATURES.md F-003](../../management/product/FEATURES.md#f-003-recitation-queue-system).

#### Recitation Grade (`grade` column)

> **Canonical 5-grade scale — locked 2026-06-30.** Replaces the previous 4-grade scale. See [ADR-013](adr/ADR-013-recitation-grade-scale.md); product labels are in [FEATURES.md F-003](../../management/product/FEATURES.md#f-003-recitation-queue-system).

| DB Value | English Label | Arabic Label | Meaning |
|----------|--------------|--------------|---------|
| `excellent` | Excellent | ممتاز | Perfect recitation, excellent tajweed |
| `good` | Good | جيد | Minor errors, good tajweed |
| `acceptable` | Acceptable | مقبول | Notable errors, basic tajweed |
| `needs_review` | Needs Review | يحتاج مراجعة | Significant errors; review required before advancing |
| `repeat` | Repeat | إعادة | Teacher indicates that a full repeat is needed; the value does not block manager controls |

Used in: `recitation_queue_entries.grade`, `memorization_progress.grade`

> **Migration note:** The current implemented schema does not yet contain these grade columns. The F-003/F-007 migrations must introduce the canonical constraint directly; no legacy-value migration is currently required.

#### Queue Entry State Machine

```mermaid
stateDiagram-v2
    direction LR
    [*] --> waiting : Student added to round

    waiting --> reciting : Manager starts student's turn
    reciting --> completed : Manager completes turn
    waiting --> skipped : Manager skips student
    reciting --> skipped : Manager skips student
    waiting --> opted_out : Student opts out<br/>(per session approval policy)
    reciting --> opted_out : Student opts out

    completed --> [*]
    skipped --> [*]
    opted_out --> [*]

    note right of reciting : Only ONE entry<br/>can be 'reciting'<br/>per round at a time
    note right of completed : grade optional unless<br/>the round requires it<br/>(excellent · good · acceptable<br/>needs_review · repeat)
```

#### Session Lifecycle State Machine

```mermaid
stateDiagram-v2
    direction LR
    [*] --> scheduled : POST /circles/{id}/sessions<br/>(teacher or supervisor, ad-hoc F-005 only)

    scheduled --> active : POST /sessions/{id}/start<br/>(teacher or supervisor)<br/>Media room ready via adapter<br/>WS → session.started broadcast

    active --> ended : POST /sessions/{id}/end<br/>(teacher or supervisor, or automatic timeout)<br/>Media room closed via adapter<br/>WS → session.ended broadcast

    ended --> [*]

    note right of scheduled : Session stored in DB<br/>No ready media room yet<br/>Queue rounds not yet possible
    note right of active : Queue rounds active<br/>WS events flowing<br/>F-005 presence tracked, F-006 attendance separate
```

### 4.1 Entity-Relationship Diagram

```mermaid
erDiagram
    users {
        uuid id PK
        varchar firebase_uid UK
        timestamptz deleted_at
        timestamptz erase_after
        timestamptz erased_at
        bool keep_name
        varchar terms_version
        timestamptz terms_accepted_at
        bool is_staff
        timestamptz closed_by_staff_at
        varchar email UK
        timestamptz created_at
        timestamptz updated_at
    }
    profiles {
        uuid user_id PK,FK
        varchar display_name
        text avatar_url
        varchar preferred_language
        varchar timezone
        smallint birth_year
    }
    user_sessions {
        uuid session_id PK
        uuid user_id FK
        varchar device_name
        timestamptz last_activity_at
        timestamptz expires_at
        timestamptz revoked_at
        timestamptz created_at
    }
    circles {
        uuid id PK
        varchar name
        uuid teacher_id FK
        varchar invite_code UK
        int max_capacity
        bool is_private
        varchar join_policy
        varchar gender_restriction
        varchar grading_policy
        bool is_archived
        timestamptz created_at
    }
    circle_members {
        uuid circle_id PK,FK
        uuid user_id PK,FK
        varchar role
        timestamptz joined_at
    }
    sessions {
        uuid id PK
        uuid circle_id FK
        uuid created_by FK
        timestamptz scheduled_at
        timestamptz actual_start
        timestamptz actual_end
        varchar end_reason
        varchar status
        varchar media_mode
        varchar media_room_ref UK
        boolean is_locked
        int participant_count
        timestamptz created_at
    }
    session_participant_presence {
        uuid id PK
        uuid session_id FK
        uuid user_id FK
        timestamptz first_joined_at
        timestamptz last_joined_at
        timestamptz last_left_at
        int reconnect_count
        boolean is_currently_present
        timestamptz removed_at
        timestamptz hand_raised_at
    }
    recitation_queue {
        uuid id PK
        uuid session_id FK
        int round_number
        varchar round_type
        int surah_id FK
        int from_ayah
        int to_surah_id FK "nullable"
        int to_ayah
        bool grading_required
        bool is_active
        timestamptz created_at
    }
    recitation_queue_entries {
        uuid id PK
        uuid queue_id FK
        uuid student_id FK
        int position
        varchar status
        varchar grade
        text teacher_notes
        timestamptz started_at
        timestamptz completed_at
    }
    messages {
        uuid id PK
        uuid circle_id FK
        uuid dm_recipient_id FK
        uuid sender_id FK
        varchar idempotency_key UK
        text content
        varchar message_type
        uuid upload_id FK, UK
        uuid reply_to_id FK
        bool is_pinned
        uuid pinned_by FK
        timestamptz pinned_at
        timestamptz sent_at
        timestamptz deleted_at
    }
    chat_uploads {
        uuid id PK
        uuid uploader_id FK
        uuid authorization_circle_id FK
        uuid dm_peer_id FK
        text object_key UK
        varchar mime_type
        bigint size_bytes
        varchar state
        timestamptz purged_at
    }
    message_reads {
        uuid message_id PK,FK
        uuid user_id PK,FK
        timestamptz read_at
    }
    chat_event_outbox {
        uuid event_id PK
        uuid message_id FK
        varchar event_type
        uuid recipient_id FK
        int attempt_count
        timestamptz delivered_at
        timestamptz parked_at
    }
    message_moderation_audits {
        uuid id PK
        uuid message_id FK
        uuid circle_id FK
        uuid actor_id FK
        varchar action
        timestamptz occurred_at
    }
    memorization_progress {
        uuid id PK
        uuid student_id FK
        uuid circle_id FK
        uuid session_id FK
        uuid queue_entry_id FK, UK
        int surah_id FK
        int from_ayah
        int to_surah_id FK "nullable"
        int to_ayah
        varchar type
        varchar grade
        varchar notes
        date date
        timestamptz created_at
        timestamptz updated_at
    }
    circle_staff_periods {
        uuid id PK
        uuid circle_id FK
        uuid user_id FK
        varchar role
        timestamptz started_at
        timestamptz ended_at
        varchar source
    }
    recitation_grade_changes {
        uuid id PK
        uuid queue_entry_id FK
        varchar previous_grade
        varchar new_grade
        varchar previous_notes
        varchar new_notes
        bool notes_erased
        uuid changed_by FK
        timestamptz changed_at
    }
    surah_assessments {
        uuid id PK
        uuid student_id FK
        uuid circle_id FK
        int surah_id FK
        varchar outcome
        uuid assessed_by FK
        timestamptz assessed_at
        varchar idempotency_key
    }
    next_assignments {
        uuid circle_id PK,FK
        uuid student_id PK,FK
        varchar part PK
        int surah_id FK
        int from_ayah
        int to_surah_id FK
        int to_ayah
        timestamptz set_at
    }
    quran_divisions {
        int id PK
        int surah_id FK
        int from_ayah
        int to_ayah
        int juz_number
        int hizb_number
        int rub_number
    }
    schedules {
        uuid id PK
        uuid circle_id FK
        uuid created_by FK
        int current_version
        date stopped_from_local_date
    }
    schedule_revisions {
        uuid schedule_id PK,FK
        int version PK
        date effective_local_date
        varchar mode
        date anchor_local_date
        time start_local_time
        time end_local_time
        int duration_minutes
        varchar timezone
        date end_local_date
    }
    schedule_selected_dates {
        uuid schedule_id PK,FK
        int revision PK,FK
        date local_date PK
    }
    schedule_occurrence_exceptions {
        uuid schedule_id PK,FK
        date original_local_date PK
        int version
        timestamptz cancelled_at
    }
    planned_session_details {
        uuid session_id PK,FK
        uuid schedule_id FK
        date original_local_date
        time start_local_time
        time end_local_time
        int duration_minutes
        timestamptz planned_end_at
        varchar planning_timezone
        timestamptz cancelled_at
    }
    session_attendance {
        uuid session_id PK,FK
        uuid user_id PK,FK
        varchar roster_source
        varchar base_status
        varchar effective_status
        timestamptz first_presence_at
    }
    attendance_corrections {
        uuid id PK
        uuid session_id FK
        uuid user_id FK
        uuid actor_id FK
        varchar new_status
        timestamptz at
        uuid excuse_decision_id FK
    }
    attendance_excuse_requests {
        uuid id PK
        uuid circle_id FK
        uuid student_id FK
        uuid session_id FK
        uuid schedule_id FK
        date original_local_date
        text reason
        varchar status
        bigint version
        timestamptz submitted_at
    }
    attendance_excuse_decisions {
        uuid id PK
        uuid request_id FK
        varchar decision
        uuid decided_by FK
        timestamptz decided_at
    }
    schedule_request_replays {
        uuid actor_id PK,FK
        varchar idempotency_key PK
        varchar fingerprint
    }
    quran_surahs {
        int id PK
        varchar name_arabic
        varchar name_transliterated
        int ayah_count
    }
    device_tokens {
        uuid id PK
        uuid user_id FK
        text token UK
        varchar platform
        varchar device_label
        timestamptz last_seen_at
    }
    notifications {
        uuid id PK
        uuid user_id FK
        varchar type
        varchar title
        bool is_read
        timestamptz created_at
    }
    circle_invitations {
        uuid id PK
        uuid circle_id FK
        uuid inviter_user_id FK
        uuid recipient_user_id FK
        varchar role
        varchar state
        timestamptz created_at
        timestamptz resolved_at
    }
    circle_join_requests {
        uuid id PK
        uuid circle_id FK
        uuid requester_user_id FK
        varchar source
        varchar state
        timestamptz created_at
        timestamptz resolved_at
        uuid resolved_by_user_id FK
    }
    user_blocks {
        uuid blocker_user_id PK,FK
        uuid blocked_user_id PK,FK
        timestamptz created_at
    }
    chat_reports {
        uuid id PK
        uuid reporter_user_id FK
        uuid reported_user_id FK
        uuid message_id FK
        varchar reason
        varchar note
        varchar status
        timestamptz created_at
        timestamptz reviewed_at
        varchar reporter_role
        varchar outcome
        uuid reviewed_by FK
    }
    account_actions {
        uuid id PK
        uuid user_id FK
        varchar kind
        uuid report_id FK
        varchar reason
        varchar explanation
        uuid decided_by FK
        timestamptz created_at
        timestamptz expires_at
        timestamptz acknowledged_at
        uuid[] archived_circle_ids
        timestamptz reversed_at
        uuid reversed_by FK
        varchar reversal_note
    }
    closed_email_fingerprints {
        bytea fingerprint PK
        timestamptz created_at
        timestamptz expires_at
    }
    recitation_queue_preorder {
        uuid queue_id PK,FK
        uuid student_id PK,FK
        int position
        uuid added_by FK
        timestamptz created_at
    }
    queue_opt_out_requests {
        uuid id PK
        uuid queue_entry_id FK
        uuid requested_by FK
        varchar status
        uuid decided_by FK
        timestamptz requested_at
        timestamptz decided_at
        varchar idempotency_key
    }
    queue_command_receipts {
        uuid session_id PK
        uuid actor_id PK
        varchar idempotency_key PK
        varchar command
        uuid resource_id
        bigint result_version
        timestamptz created_at
    }
    queue_event_outbox {
        uuid event_id PK
        uuid session_id FK
        uuid round_id FK
        varchar event_type
        uuid resource_id
        bigint round_version
        jsonb event_metadata
        timestamptz source_event_at
        timestamptz available_at
        timestamptz delivered_at
        int attempt_count
        timestamptz parked_at
    }
    queue_prompt_occurrence_index {
        uuid projected_event_id PK
        uuid parent_event_id FK
        int occurrence_ordinal
        varchar prompt_type
        uuid recipient_id FK
        uuid queue_entry_id FK
        timestamptz invalidated_at
    }
    notification_device_attempts {
        uuid id PK
        uuid notification_id FK
        uuid device_token_id FK
        varchar state
        int attempt_count
        timestamptz next_attempt_at
    }
    notification_preferences {
        uuid id PK
        uuid user_id FK
        varchar notification_type
        bool enabled
        time quiet_hours_start
        time quiet_hours_end
    }
    circle_ownership_transfers {
        uuid id PK
        uuid circle_id FK
        uuid from_user_id FK
        uuid to_user_id FK
        varchar state
        timestamptz created_at
        timestamptz expires_at
        timestamptz resolved_at
    }

    users ||--o{ circle_members : "joins circles"
    users ||--o| profiles : "has profile"
    circles ||--o{ circle_members : "has members"
    users ||--o{ circles : "teaches (teacher_id)"
    circles ||--o{ circle_ownership_transfers : "may change owner"
    users ||--o{ circle_ownership_transfers : "is asked to own"
    circles ||--o{ sessions : "hosts"
    circles ||--o{ messages : "has messages"
    messages ||--o| chat_uploads : "attaches upload"
    messages ||--o{ message_reads : "has read facts"
    messages ||--o{ chat_event_outbox : "projects events"
    messages ||--o{ message_moderation_audits : "has moderation audit"
    circles ||--o{ schedules : "has schedules"
    schedules ||--o{ schedule_revisions : "has revisions"
    schedule_revisions ||--o{ schedule_selected_dates : "selects dates"
    schedules ||--o{ schedule_occurrence_exceptions : "overrides occurrences"
    schedules ||--o{ planned_session_details : "materializes occurrences"
    sessions ||--o| planned_session_details : "has planned details"
    sessions ||--o{ session_attendance : "classifies roster"
    session_attendance ||--o{ attendance_corrections : "has corrections"
    users ||--o{ attendance_excuse_requests : "asks to be excused"
    circles ||--o{ attendance_excuse_requests : "reviews"
    sessions |o--o{ attendance_excuse_requests : "one-off or ad hoc target"
    schedules |o--o{ attendance_excuse_requests : "recurring target"
    attendance_excuse_requests ||--o{ attendance_excuse_decisions : "has decisions"
    attendance_excuse_decisions |o--o| attendance_corrections : "may change attendance"
    sessions ||--o{ session_participant_presence : "tracks live presence"
    sessions ||--o{ recitation_queue : "has rounds"
    recitation_queue ||--o{ recitation_queue_entries : "has entries"
    users ||--o{ recitation_queue_entries : "is student"
    users ||--o{ memorization_progress : "records"
    sessions ||--o{ memorization_progress : "sources"
    recitation_queue_entries ||--|| memorization_progress : "generates (1:1)"
    quran_surahs ||--o{ memorization_progress : "referenced by"
    circles ||--o{ circle_staff_periods : "records staff"
    users ||--o{ circle_staff_periods : "served as staff"
    recitation_queue_entries ||--o{ recitation_grade_changes : "has grade history"
    users ||--o{ surah_assessments : "is assessed"
    circle_members ||--o{ next_assignments : "prepares next"
    quran_surahs ||--o{ next_assignments : "referenced by"
    circles ||--o{ surah_assessments : "hosts assessments"
    quran_surahs ||--o{ surah_assessments : "referenced by"
    quran_surahs ||--o{ quran_divisions : "divided into"
    users ||--o{ device_tokens : "registers"
    users ||--o{ user_sessions : "has"
    users ||--o{ notifications : "receives"
    quran_surahs ||--o{ recitation_queue : "referenced by"
    circles ||--o{ circle_invitations : "has invitations"
    users ||--o{ circle_invitations : "is invited"
    circles ||--o{ circle_join_requests : "has join requests"
    users ||--o{ circle_join_requests : "asks to join"
    users ||--o{ user_blocks : "blocks"
    users ||--o{ chat_reports : "reports"
    messages ||--o{ chat_reports : "is reported"
    users ||--o{ account_actions : "is warned or closed"
    chat_reports ||--o{ account_actions : "leads to"
    recitation_queue ||--o{ recitation_queue_preorder : "has preorder"
    recitation_queue_entries ||--o{ queue_opt_out_requests : "has opt-out requests"
    sessions ||--o{ queue_event_outbox : "projects queue events"
    queue_event_outbox ||--o{ queue_prompt_occurrence_index : "has prompt occurrences"
    recitation_queue_entries ||--o{ queue_prompt_occurrence_index : "prompts"
    notifications ||--o{ notification_device_attempts : "has device attempts"
    device_tokens ||--o{ notification_device_attempts : "is attempted"
    users ||--o{ notification_preferences : "sets"
```

Section 4.2 defines every table. `queue_command_receipts` declares no foreign keys.

### 4.2 Table Definitions

#### `circle_invitations` (F-002 remediation; migration `000022`)

The [ADR-010](adr/ADR-010-circle-role-management.md) remediation adds a
recipient-bound invitation record with UUID `id`, `circle_id`, `inviter_user_id`,
`recipient_user_id`, immutable `role` (`teacher` or `student`), `state`
(`pending`, `accepted`, `revoked`, `superseded`), `created_at`, and nullable
`resolved_at`. Circle and user IDs reference existing records. A partial unique
index permits at most one pending invitation per circle and recipient; state and
resolved time agree. Invitations have no expiry. Creation/replacement, revocation
and acceptance serialize with membership mutations and enforce the checks and
notification transaction boundary in ADR-010. Migration `000022` adds the table;
its down migration refuses to discard invitation history.

#### `circle_join_requests` (F-002 T099; migration `000038`)

[ADR-039](adr/ADR-039-circle-join-requests.md) adds a request to join a circle
whose `circles.join_policy` is `approval`: UUID `id`, `circle_id`,
`requester_user_id`, `source` (`discovery` or `link`), `state` (`pending`,
`accepted`, `declined`, `cancelled`), `created_at`, and nullable `resolved_at`
and `resolved_by_user_id` (null when the system or the requester ended it).
A partial unique index allows one pending request per circle and person; partial
indexes serve the staff list, the requester's list and the 24-hour wait after a
decline. Accepting uses the join lock order (requester, circle, members) and
checks capacity, the 10-circle limit and the profile again. Archiving the circle
or closing the account cancels pending requests; erasure deletes the person's
rows and clears them as the decider. Notices `circle_join_requested` (to staff,
configurable) and `circle_join_resolved` (to the requester, always on) point at
the circle.

#### `user_blocks` and `chat_reports` (F-004 T102; migration `000039`)

[ADR-042](adr/ADR-042-chat-reports-and-blocks.md) adds report and block in chat
(OQ-072). `user_blocks` holds one row per blocker and blocked person while the
block lasts (primary key on the pair, no self-block, index on the blocked person
for the two-way check). The blocker stops seeing the blocked person's group
messages, live events, notices and media links; the direct-pair check requires
that neither has blocked the other, so direct messages, uploads and media
renewal stop both ways. `chat_reports` stores a report about one message
(`message_id`) or one person (`message_id` null) with a fixed `reason`
(`spam`, `harassment`, `inappropriate`, `other`), an optional `note` of at most
300 characters, and `status` `open` or `reviewed` with `reviewed_at`. Content is
never copied. One report per reporter and message; one open report per reporter
and person. Erasure deletes a person's blocks both ways and every report about
them; a report they made stays with `reporter_user_id` and `note` cleared
(migration `000041`, OQ-077). Staff are alerted when a report has waited 24
hours (OQ-073).

#### Account moderation (F-022; migration `000044`)

[ADR-045](adr/ADR-045-account-moderation.md) lets app staff (`users.is_staff`,
set on the server only) review reports in the app. `chat_reports` stores the
decision (`outcome`, `reviewed_by`) and the reporter's role when they reported.
`account_actions` holds each warning (90 days) and closure with its reason, and
the reversal. `users.closed_by_staff_at` marks an account that only staff may
open; it always comes with `deleted_at`, so every closed-account check applies.
A circle whose owner staff closed can be taken over at once.
`closed_email_fingerprints` keeps a keyed hash of the email for one year after
such an account is erased. Notices `report_received` (source `report`) and
`account_warning` (source `account_action`) are always on.

[ADR-041](adr/ADR-041-erased-list-export-and-circle-takeover.md) adds no table
or column. The erasure worker writes the pending and recently erased list off
the server when it changed; restore step 4 re-applies it with
`api reapply-erased-list` and archives circles still owned by a listed person.
A current teacher or supervisor of such a circle may take it over once its owner
is erased or closed by staff (`POST /circles/{circleId}/takeover`). Always-on notices
`circle_takeover_available` (to that circle's staff) and `circle_reopened` (to
its members) point at the circle.

#### `users`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK, DEFAULT gen_random_uuid() | Unique user identifier |
| firebase_uid | TEXT | UNIQUE; nullable after F-001 deletion migration | Firebase UID while active or pending backend-owned identity cleanup; NULL after removal |
| email | TEXT | UNIQUE; nullable after F-001 deletion migration | Erased with the other personal data |
| deleted_at | TIMESTAMPTZ | NULL; F-001 deletion migration | Access is closed since this time; never an active principal while set |
| erase_after | TIMESTAMPTZ | NULL; migration `000030` | Erasure date of a deletion request; NULL for a deactivated account |
| erased_at | TIMESTAMPTZ | NULL; migration `000030` | Database erasure finished. Only now may the worker delete the Firebase identity |
| keep_name | BOOLEAN | NOT NULL DEFAULT FALSE; migration `000030` | The person agreed at deletion to leave their display name |
| terms_version | VARCHAR(20) | NULL; migration `000042` | Version of the terms of use the person accepted ([ADR-043](adr/ADR-043-terms-of-use-acceptance.md), OQ-078); erased |
| terms_accepted_at | TIMESTAMPTZ | NULL, set with `terms_version`; migration `000042` | When they accepted it; erased |
| created_at | TIMESTAMPTZ | NOT NULL DEFAULT NOW() | |
| updated_at | TIMESTAMPTZ | NOT NULL DEFAULT NOW() | |

`profiles` (created by F-001 migrations) is the 1:1 extension keyed by `user_id` with `display_name`, `full_name`, `country`, `phone`, `bio`, `avatar_url`, `preferred_language`, and completion/audit timestamps. F-006 adds a stored IANA `timezone` there, with `UTC` backfill for existing profiles and additive `/auth/me` read/update; F-001 adds a nullable `birth_year` for the 13-and-over rule (OQ-069, [ADR-040](adr/ADR-040-profile-birth-year.md)): `PUT /auth/me` takes the full `birth_date`, checks 13 years to the day in UTC and stores only the year, never the date; the year is returned only to its owner and erased with the profile; `avatar_url` is no longer written (the first release shows the first letter of the name, F-001 T156) and stays only so erasure clears it; the viewer's stored zone determines the calendar month and local display. Account deletion retains `display_name` for authorized history attribution, clears all non-retained profile fields, resets the language preference, and resets timezone to `UTC`. `users.id` remains for historical foreign keys. The deletion migration/worker protocol is defined by [ADR-024](adr/ADR-024-account-deletion-tombstone-and-firebase-cleanup.md); `DELETE /auth/me` is implemented for eligible student accounts.

#### Account closure (F-001; ADR-035; migration `000030`)

- `users` allows four states: open, deactivated (`deleted_at`), waiting for erasure (`erase_after`), and erased (`erased_at`). Check constraints refuse any other combination. Accounts closed before the migration become due at once.
- `circle_ownership_transfers` holds requests to take over a circle, with one pending row per circle. A request expires by its `expires_at` when it is read; no job updates it.
- `chat_uploads.purged_at` records that every stored version of a file is gone. `messages.content` may be null in a deleted text message.
- A null `attendance_corrections.reason`, or `recitation_grade_changes.notes_erased`, means that the text was erased.

The cleanup worker selects on `erased_at`, so a backend older than this migration must not run after it. The down migration refuses to run while a closed account or a transfer exists.

**In progress:** accounts without a staff role or an owned circle can deactivate or ask for deletion, which closes access and erases nothing. A deactivated person returns by signing in, and a person waiting for erasure can restore the account until `erase_after`. No job erases the data when `erase_after` passes (T123–T131), so a release must not ship before F-001 phase 14. Owners, teachers, and supervisors are refused until T140.

#### `device_tokens` (F-008 / ADR-027; schema in migration 000021)
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK, DEFAULT gen_random_uuid() | Device-token row ID |
| user_id | UUID | FK → users.id NOT NULL | Authenticated token owner |
| token | TEXT | NOT NULL | FCM registration token; write-only and redacted from logs |
| platform | VARCHAR(16) | CHECK IN ('android','ios','web') NOT NULL | Push target platform |
| device_label | VARCHAR(100) | | Optional non-sensitive label |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | The `created_at` of the session that first registered the token |
| last_seen_at | TIMESTAMPTZ | DEFAULT NOW() | Refreshed on registration/token refresh |
| UNIQUE | (user_id, token) | | Idempotent registration |

Invalid/unregistered tokens are removed through the authenticated device-token owner boundary. The migration removes all rows transactionally when a user's account is tombstoned. The authenticated `/auth/fcm-token` handler is pending; see [ADR-027](adr/ADR-027-notification-history-and-fcm-delivery.md).

#### `user_sessions`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| session_id | UUID | PK, server-generated | Opaque current-device session identifier; supplied as `X-Halaqaty-Session-ID` |
| user_id | UUID | FK → users.id NOT NULL ON DELETE CASCADE | Session owner |
| device_name | VARCHAR(100) | NULL | Optional user-visible device label; not a credential |
| last_activity_at | TIMESTAMPTZ | NOT NULL | Updated by authenticated requests; used for the 30-day inactivity rule |
| expires_at | TIMESTAMPTZ | NOT NULL | Absolute backend-session expiry |
| revoked_at | TIMESTAMPTZ | NULL | Set on current-device logout or account revocation |
| created_at | TIMESTAMPTZ | NOT NULL DEFAULT NOW() | When the person signed in: the Firebase token's `auth_time`, or the database time if it is missing. Compared with Firebase's `tokensValidAfter` after a password reset |

> Firebase refresh tokens are never stored in this table. Firebase owns their rotation and reuse detection.

#### `circles`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK | |
| name | VARCHAR(100) | NOT NULL | Circle display name |
| description | TEXT | | Circle description |
| rules | TEXT | | Circle rules/guidelines |
| teacher_id | UUID | FK → users.id NOT NULL | The circle's one owner; an active teacher membership. Changes only by an accepted ownership transfer (OQ-006) |
| invite_code | VARCHAR(20) | UNIQUE NOT NULL | Join code (e.g., HLQ-7X2K) |
| max_capacity | INTEGER | DEFAULT 30 | Maximum student capacity (min 2, max 30; migration `000034` lowered larger values to 30 without removing members) |
| is_private | BOOLEAN | DEFAULT FALSE | Whether circle requires invite to join |
| join_policy | VARCHAR(20) | CHECK IN ('open','approval') NOT NULL DEFAULT 'open' | `approval`: joining waits for a teacher or supervisor ([ADR-039](adr/ADR-039-circle-join-requests.md); migration `000038`) |
| gender_restriction | VARCHAR(20) | CHECK IN ('male','female','mixed','unspecified') DEFAULT 'unspecified' | Student-audience setting; independent of teacher gender |
| language | VARCHAR(10) | DEFAULT 'ar' | Primary language |
| grading_policy | VARCHAR(20) | CHECK IN ('required','optional') DEFAULT 'required' | Whether grading is required after each completed turn |
| is_archived | BOOLEAN | DEFAULT FALSE | |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | |

#### `circle_members`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| circle_id | UUID | FK → circles.id NOT NULL | |
| user_id | UUID | FK → users.id NOT NULL | |
| role | VARCHAR(20) | CHECK IN ('teacher','student','supervisor') | Per-circle role |
| joined_at | TIMESTAMPTZ | DEFAULT NOW() | |
| PK | (circle_id, user_id) | | One membership per user per circle |

#### `sessions`

F-005 owns the complete base `sessions` table and its lifecycle/media invariants.
The F-005 migration creates the circle/creator keys, `scheduled_at` boundary,
`scheduled → active → ended` status, `actual_start`/`actual_end`, audio-only
`media_mode`, unique opaque `media_room_ref`, `is_locked`, `end_reason`,
`participant_count`, and audit timestamps. F-003 and F-006 extend this table
only through later paired migrations for queue and attendance concerns.

F-003 extends the session with the closed queue-policy values defined by
[ADR-018](adr/ADR-018-configurable-session-queue-policy.md) using five closed
policy columns and a monotonic policy version, as detailed in the F-003 table
section below. It does not alter F-005 lifecycle or make session end depend on
queue cleanup.
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK | |
| circle_id | UUID | FK → circles.id NOT NULL | |
| scheduled_at | TIMESTAMPTZ | | Planned start time; NULL for ad-hoc sessions |
| actual_start | TIMESTAMPTZ | | When teacher actually started |
| actual_end | TIMESTAMPTZ | | When session actually ended |
| end_reason | VARCHAR(20) | CHECK IN ('manual','duration_limit','idle_timeout') NULL | Why the session ended; NULL until ended |
| status | VARCHAR(20) | CHECK IN ('scheduled','active','ended') | |
| media_mode | VARCHAR(20) | CHECK IN ('audio_only','audio_video'), DEFAULT 'audio_only' | Session media policy (MVP always audio_only) |
| media_room_ref | VARCHAR(200) | UNIQUE | Opaque media-adapter room reference; LiveKit-backed in MVP |
| is_locked | BOOLEAN | NOT NULL DEFAULT false | Prevents new joins while true |
| created_by | UUID | FK → users.id NOT NULL | Teacher who created the session |
| participant_count | INTEGER | DEFAULT 0 | Running count updated on join/leave |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | |

#### `session_participant_presence`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK | |
| session_id | UUID | FK → sessions.id NOT NULL | |
| user_id | UUID | FK → users.id NOT NULL | |
| first_joined_at | TIMESTAMPTZ | NULL | First observed authorized room join |
| last_joined_at | TIMESTAMPTZ | NULL | Most recent authorized room join or reconnect |
| last_left_at | TIMESTAMPTZ | NULL | Most recent room leave |
| reconnect_count | INTEGER | NOT NULL DEFAULT 0 | Reconnects after the first join |
| is_currently_present | BOOLEAN | NOT NULL DEFAULT false | Authoritative current-presence state |
| removed_at | TIMESTAMPTZ | NULL | Set when moderation removes the participant |
| hand_raised_at | TIMESTAMPTZ | NULL | Current standalone hand state; NULL when lowered |
| UNIQUE | (session_id, user_id) | | |

#### `session_attendance` (F-006)

F-006 owns attendance classification and manual overrides. It derives its policy
from F-005 participant-presence facts and must not alter them. `session_attendance`
is keyed by `(session_id,user_id)` and stores the eligible roster source, first
presence, base status, effective status and finalization time. Start snapshots
active students; a later-enrolled student's authorized join transaction persists
eligibility immediately, so subsequent membership removal cannot rewrite history.
End/recovery finalizes Present through `actual_start + 10m`, Late afterward, and
Absent for eligible nonparticipants. Append-only `attendance_corrections` stores
the teacher or supervisor, time, reason, previous and new status; latest
correction survives replay. Nobody corrects their own attendance. When an excuse
decision changes a status, the reason is the fixed code `excuse_approved` or
`excuse_withdrawn` and `excuse_decision_id` links the decision.

#### `recitation_queue`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK | |
| session_id | UUID | FK → sessions.id NOT NULL | |
| round_number | INTEGER | NOT NULL | Round 1, 2, 3... |
| round_type | VARCHAR(30) | CHECK IN ('new_memorization','revision','old_revision','test') | |
| surah_id | INTEGER | FK → quran_surahs.id NOT NULL | Surah where the range starts; name derived via JOIN |
| to_surah_id | INTEGER | FK → quran_surahs.id NULL | Surah where the range ends (ADR-033, migration `000028`); null when it is `surah_id` |
| from_ayah | INTEGER | NOT NULL | Starting Ayah number (validated ≥ 1) |
| to_ayah | INTEGER | NOT NULL | Last Ayah of the range, in the Surah where it ends. `ck_recitation_queue_ayah_range`: both Ayahs > 0, and the end never before the start |
| grading_required | BOOLEAN | NOT NULL | Required for this round |
| lifecycle | VARCHAR(16) | CHECK IN ('prepared','active','finalized') | Separate from queue-entry state |
| selected_entry_id | UUID | FK → recitation_queue_entries.id NULL | Manager selection; does not start recitation |
| version | BIGINT | NOT NULL DEFAULT 1 CHECK > 0 | Optimistic/realtime version |
| created_by | UUID | FK → users.id NOT NULL | Audit attribution |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | |
| activated_at | TIMESTAMPTZ | NULL | |
| finalized_at | TIMESTAMPTZ | NULL | |
| UNIQUE | (session_id, round_number) | | Sequential numbering |
| PARTIAL UNIQUE | (session_id) WHERE lifecycle = 'active' | | One active round |

#### `recitation_queue_preorder`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| queue_id | UUID | FK → recitation_queue.id NOT NULL | Prepared round |
| student_id | UUID | FK → users.id NOT NULL | Active student candidate |
| position | INTEGER | NOT NULL CHECK > 0 | Durable pre-set relative order |
| added_by | UUID | FK → users.id NOT NULL | Manager attribution |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | |
| UNIQUE | (queue_id, student_id), (queue_id, position) | | No duplicate candidate/order |

#### `recitation_queue_entries`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK | |
| queue_id | UUID | FK → recitation_queue.id NOT NULL | |
| student_id | UUID | FK → users.id NOT NULL | |
| position | INTEGER | NOT NULL | Order in queue (1, 2, 3...) |
| status | VARCHAR(20) | CHECK IN ('waiting','reciting','completed','skipped','opted_out') | |
| grade | VARCHAR(30) | CHECK IN ('excellent','good','acceptable','needs_review','repeat') | Nullable until teacher submits grade |
| teacher_notes | VARCHAR(500) | | Optional teacher note |
| version | BIGINT | NOT NULL DEFAULT 1 CHECK > 0 | Optimistic mutation version |
| started_at | TIMESTAMPTZ | | When recitation began |
| completed_at | TIMESTAMPTZ | | When recitation ended / was graded |
| resolved_by | UUID | FK → users.id NULL | Manager responsible for terminal transition |
| created_at, updated_at | TIMESTAMPTZ | NOT NULL | UTC timestamps |
| UNIQUE | (queue_id, student_id), (queue_id, position) | | One position/student and contiguous order target |
| PARTIAL UNIQUE | (queue_id) WHERE status = 'reciting' | | One active reciter |

#### `queue_opt_out_requests`

Durable request records use `pending`, `approved`, or `declined`; these are
request outcomes, not queue-entry states. Each row references one entry and
stores requester/decider attribution and UTC timestamps. A partial unique index
allows at most one pending request per entry.

#### `queue_command_receipts`

Optional client idempotency keys are stored by `(session_id, actor_id,
idempotency_key)` with a closed command name, resulting resource ID/version, and
timestamp. Receipts never store request bodies, grades, notes, media values, or
response secrets.

#### `queue_event_outbox`

Each committed queue mutation inserts a redacted-metadata event intent containing
a stable event ID, session/round/resource IDs, closed event type, round version,
non-sensitive transition/order facts, retry schedule, and delivery timestamp.
The worker reconstructs visibility-sensitive fields from PostgreSQL; the outbox
stores no grades, notes, names, media values, URLs, credentials, or provider
identifiers.

For T056, new outbox rows also store immutable `source_event_at TIMESTAMPTZ`
and version-1 `event_metadata.prompt_occurrences` (an explicit array, including
empty). The source timestamp is captured once from PostgreSQL during the
serialized queue mutation at microsecond precision; it is not the mutable retry
schedule. Existing rows remain unversioned with NULL source time; no backfill
from current queue state is permitted. The entire versioned-row CHECK/CASE
must evaluate TRUE, not SQL UNKNOWN: require marker `1`, non-NULL source time, and
`jsonb_typeof(event_metadata -> 'prompt_occurrences') = 'array'`, with the
versioned predicate wrapped in `IS TRUE` (or equivalently `COALESCE(...,
FALSE)`). This rejects both a missing key and JSON `null` while allowing
unversioned legacy rows.

#### `queue_prompt_occurrence_index` (F-003, T056)

An additive F-003-owned lookup table maps each derived prompt event UUID to its
parent outbox event and zero-based occurrence ordinal. It stores the prompt
type, original recipient/queue-entry IDs, and a one-way `invalidated_at` for
`queue.next_soon`; it does not duplicate original prompt facts. The derived
event ID is the primary key, `(parent_event_id, occurrence_ordinal)` is unique,
and a partial unique index permits at most one non-invalidated next-soon
occurrence per queue entry. Foreign keys use NO ACTION. F-003 resolves and
validates derived IDs through this index; F-008 does not read or mutate queue
outbox/index storage. Parent row, immutable facts, and lookup rows commit
atomically. Legacy rows remain unresolved rather than being backfilled. Because
the foreign keys use NO ACTION, any separately authorized cleanup deletes
dependent index rows first, then the referenced outbox, recipient, or queue
entry rows in the same transaction; it never cascades or authorizes deletion
of queue history.

Queue pushes use the ordinary 24-hour deadline from `source_event_at`; T056
adds no earlier queue-specific cutoff. Reset uses two transactions: the first
finalization transaction invalidates the old next-soon occurrence and creates
no new occurrence; only a later successful activation transaction can create
the new occurrence. Permanent occurrence invalidation is limited to the F-003
queue mutation that makes a `queue.next_soon` student cease to be next.
External membership loss is a volatile eligibility failure, not permanent
occurrence/history invalidation or an F-002/F-003 mutation hook. F-008 first
authenticates immutable source facts and creates history for the original
recipient; it evaluates current source eligibility separately for push,
including at source registration and token-registration wake.
Recheck exact eligibility at token-registration wake, dispatch, and immediately
before every device attempt, including retries. Check ordinary preference only
before the first push and quiet hours before each device send. Release database
locks before FCM calls; eligibility can change after the final check, and an
already in-flight send cannot be recalled. Failed membership checks follow
existing F-008 push-suppression behavior without changing occurrence validity
or history. This does not add a
media-presence requirement to F-008 delivery; F-005's WebSocket topic
subscription retains its existing presence authorization.

For rollout, quiesce old queue mutations first using deployment/traffic
controls, not an assumed application flag, while the old shared dispatcher
continues draining pending, parked, and in-flight queue work. After recording
drain outcomes, quiesce the old F-008 push dispatcher, finish and record
in-flight FCM calls, and stop/verify all old F-008 dispatch processes before
legacy-source suppression is enabled. Then stop/verify every old queue
writer/reader/dispatcher, including startup replay, before the additive
migration and complete v1-aware deployment. Keep queue traffic stopped until
all old processes are absent and the new deployment is ready.

#### F-003 session queue policy

F-003 adds five CHECK-constrained columns to `sessions`:
`queue_population_policy`, `queue_finalization_policy`,
`queue_opt_out_policy`, `queue_grade_visibility`, and
`queue_grade_correction`, plus positive `queue_policy_version`. Defaults and
allowed values are defined by ADR-018.
Policy changes are prospective, do not rewrite history, and are authorized by
current active teacher/supervisor circle roles. Session creation is audit
attribution rather than a permanent authorization grant.

F-005 end commits independently. F-003 finalizes the round idempotently after
end; a queue failure cannot delay or roll back the
ended session.

#### `messages`

> **F-004 approval:** ADR-021 was accepted by Karim on 2026-09-06. Migration `000018_real_time_chat` remains subject to Spec-Kit analysis, contract validation, migration tests, and manual security review.

| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK | |
| circle_id | UUID | FK → circles.id | NULL for direct messages |
| CHECK | exactly one of circle_id, dm_recipient_id | | One group or direct context |
| dm_recipient_id | UUID | FK → users.id | For direct messages |
| sender_id | UUID | FK → users.id NOT NULL | |
| idempotency_key | VARCHAR(128) | NOT NULL, UNIQUE with sender_id | Stable retry identity |
| content | TEXT | | Text content (empty for voice/image/file) |
| message_type | VARCHAR(20) | CHECK IN ('text','voice','image','file') NOT NULL | |
| upload_id | UUID | UNIQUE FK → chat_uploads.id | Required for media; signed URLs are never persisted |
| reply_to_id | UUID | FK → messages.id | Threaded reply target |
| is_pinned | BOOLEAN | DEFAULT FALSE | |
| pinned_by | UUID | FK → users.id | Current teacher/supervisor; group only |
| pinned_at | TIMESTAMPTZ | | Present with pinned_by |
| sent_at | TIMESTAMPTZ | NOT NULL DEFAULT NOW() | Message send timestamp; maps to API field `sent_at` |
| deleted_at | TIMESTAMPTZ | | Soft delete |

#### `message_reads`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| message_id | UUID | PK, FK → messages.id | |
| user_id | UUID | PK, FK → users.id | Cannot equal sender |
| read_at | TIMESTAMPTZ | NOT NULL DEFAULT NOW() | |

#### F-004 chat support tables

- `chat_uploads` binds a private RustFS object key to its uploader and validated group or DM target. It records server-detected MIME, sanitized display name, size, optional voice duration, single-use attachment, and `staged → attached → revoked` state. New chat clients use the opaque upload ID; legacy unbound uploads cannot attach to F-004 messages.
- `chat_event_outbox` stores identifier-only `chat.message`, `chat.message_read`, and `chat.message_deleted` work in the same transaction as authoritative state. Workers claim with `FOR UPDATE SKIP LOCKED`, apply bounded backoff with jitter, rebuild the current audience, reauthorize each target user/session immediately before socket write, and park after five failures. Group events use `circle.{id}`; DM events target eligible authenticated-user connections directly and never select a qualifying circle. (Implementation status: the schema and dispatcher accept all three types; the current backend only projects `chat.message` — read/deleted projection lands with F-004 Phases 8/10.)
- `message_moderation_audits` is an append-only, content-free record of teacher deletions. It is the narrow F-004 exception to ADR-012's deferred durable audit and requires ADR-021 acceptance.
- Circle history and search require current or retained membership and `messages.sent_at >= circle_members.joined_at`. A rejoin starts a new visibility period. A DM is the unordered user pair and exposes its complete retained history only while a currently active shared circle has a teacher-student or supervisor-student role pairing.
- Text search uses an Arabic-normalized generated `tsvector`, PostgreSQL `simple` configuration, and a partial GIN index over non-deleted group text.
- Pin, unpin, and pinned-message deletion lock the owning `circles` row before counting/updating active pins, serializing the five-pin invariant.
- Attachment deletion creates a RustFS delete marker before database soft deletion. Reconciliation removes only the latest internal marker when the message remains active, restoring versionless access, and creates a marker when a deleted message lacks one. It checks recent messages every 30 seconds and all of them at each start and once a day (ADR-021). Version IDs never leave the backend.

#### `memorization_progress`
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK | |
| student_id | UUID | FK → users.id NOT NULL | No cascade; progress history survives unless explicitly erased (ADR-019) |
| circle_id | UUID | FK → circles.id NOT NULL | |
| session_id | UUID | FK → sessions.id NOT NULL | Source session; always known — only the completion transaction inserts |
| queue_entry_id | UUID | FK → recitation_queue_entries.id NOT NULL UNIQUE | Source queue entry; NOT NULL UNIQUE enables idempotent re-grade upsert |
| surah_id | INTEGER | FK → quran_surahs.id NOT NULL | Surah where the recited range starts (replaces deprecated `surah_name`) |
| to_surah_id | INTEGER | FK → quran_surahs.id NULL | Surah where the recited range ends (ADR-033, migration `000028`); null when it is `surah_id` |
| surah_name | VARCHAR(100) | DEPRECATED | Use `surah_id`; retained until v1.1 for in-flight client compat (F-007-SPEC OQ-032) |
| from_ayah | INTEGER | NOT NULL | Starting Ayah of the recited range |
| to_ayah | INTEGER | NOT NULL | Last recited Ayah, in the Surah where it ends. The recited range may differ from the round's. `ck_progress_ayah_range` applies the same rule as the queue |
| type | VARCHAR(30) | CHECK IN ('new_memorization','revision','old_revision','test') | Completed `test` records remain practice history but do not change Quran-map memorization/revision status |
| grade | VARCHAR(30) | CHECK IN ('excellent','good','acceptable','needs_review','repeat') NULLABLE | NULL when `grading_required = false` on the round |
| notes | VARCHAR(500) | | Teacher notes — same bound as `recitation_queue_entries.teacher_notes` |
| date | DATE | NOT NULL | Session date |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | |
| updated_at | TIMESTAMPTZ | | Set when a correction changes the grade or note; an unchanged resubmission leaves it alone |

Read indexes (migration `000025`): `(student_id, surah_id)` and `(circle_id, student_id)`. `session_attendance` also gains `(user_id, session_id)`.

#### F-007 progress history (ADR-029; migration `000025`)

All foreign keys use `NO ACTION`. The [F-007 data model](../../../specs/007-student-progress-tracking/data-model.md) holds the full rules.

- `circle_staff_periods` records when a person served as teacher or supervisor. A trigger on `circle_members` opens and closes `membership` periods in the writer's transaction, with at most one open period per circle and person. The migration backfills current staff from `joined_at`. For people who had already left, it adds one closed `activity` period with no role, from sessions they created, turns they resolved for someone else, and attendance corrections. Former-staff access ends at the latest `ended_at`.
- `recitation_grade_changes` is append-only. The F-003 correction transaction writes the previous and new grade and note, the actor, and the time, only when a value differs.
- `surah_assessments` is append-only and holds a teacher's `memorized`, `needs_revision`, or `deferred` decision. `(assessed_by, idempotency_key)` is unique.

Surah status, coverage, and rates are computed on read; nothing stores them. The down migration refuses to run while assessments, grade changes, or closed `membership` periods exist.

#### F-021 next assignment (ADR-044; migration `000043`)

`next_assignments` holds what a student prepares for next time in a circle: at most one range for each of `new_memorization`, `revision`, and `old_revision` (primary key circle, student, part). It holds current values only and never counts as progress. The row belongs to the membership and is deleted with it (`ON DELETE CASCADE`); account erasure deletes it too. Whether a part was recited, and what is left of it, is computed on read from turns of that type in sessions that started after `set_at`, leaving out turns graded `repeat`.

#### F-007 excuses (ADR-029; migration `000026`)

- `attendance_excuse_requests` holds one request per student and occurrence: a schedule with its original date for recurring occurrences, or a session for one-off and ad hoc ones. `version` protects edits and decisions. `reason` is private to the student and the circle's current staff. A trigger on `users.erased_at` erases it in the transaction that erases the account (migration `000030`).
- `attendance_excuse_decisions` is append-only. Approval changes only an Absent status. Rejecting an approved request restores the status recorded before Excused. The first finalization of a session applies earlier approvals; recovery passes never do.
- Excuse transactions lock in this order: circle (shared), session, users by ID, memberships, request, attendance. Session start and attendance correction also lock the circle before the session (ADR-011). Member removal and account closure lock users before the circle, so attendance and excuse transactions retry once after a deadlock.

The down migration refuses to run while excuse requests, or notifications and preferences of the two excuse types, exist.

#### `quran_divisions` *(Reference — Static Seed Data; table in migration `000027`, boundaries in `000029`)*
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | SERIAL | PK | |
| surah_id | INTEGER | FK → quran_surahs.id NOT NULL | |
| from_ayah | INTEGER | NOT NULL CHECK ≥ 1 | Start of this division segment |
| to_ayah | INTEGER | NOT NULL CHECK ≥ from_ayah | End of this division segment |
| juz_number | INTEGER | NOT NULL CHECK 1–30 | Juz containing this segment |
| hizb_number | INTEGER | NOT NULL CHECK 1–60 | Hizb (half-juz) containing this segment |
| rub_number | INTEGER | NOT NULL CHECK 1–240 | Rub' (quarter-hizb) number — 240 total |
| UNIQUE | (surah_id, from_ayah) | | |

> **Usage:** One row per Surah segment of each of the 240 Medina Mushaf Rub', so a Rub' that crosses Surahs has several rows (ADR-029). Never modified by the application. The boundaries come from Tanzil's Quran Metadata 1.0 (CC BY 3.0) with one correction: Rub' 106 starts at 15:49, as in the Medina Mushaf, not 15:50. `backend/scripts/quran_divisions` generates the migration from that file. Enables teacher grading UI to offer a Rub'/Hizb/Juz picker and powers Surah coverage segment bars for long Surahs (e.g., Al-Baqarah spans 3 Juz and 6 Hizb).

#### `notifications` (F-008 / ADR-027; schema in migration 000021)
One row is the recipient-scoped history item and durable push intent for one approved source event. It has a UUID, recipient FK, allowlisted event type, stable source-event ID and typed source reference, generic lock-screen-safe display projection (stored in English; a push is sent in the recipient's profile language), created/read timestamps, preference-override marker, and bounded dispatch state. Unique `(user_id, type, source_event_id)` prevents duplicate history on replay. Source content is loaded only after normal source authorization; FCM acceptance is not delivery/read proof. A rolling 30-day history view is enforced independently from pending required dispatch retention.

#### `notification_device_attempts` (F-008 / ADR-027; schema in migration 000021)
Per-device dispatch status references a notification and device-token row, not a copied raw token. It records bounded attempt count, next attempt, provider acceptance/suppression/exhaustion state, and a safe error class for partial multi-device outcomes. No provider payload or token is logged.

#### `notification_preferences` (F-008 / ADR-027; schema in migration 000021)
Stores only explicit user overrides for configurable notification types, unique by user and type, defaulting to enabled when absent. Quiet-hours start/end use local wall-clock times and the profile's existing IANA timezone at evaluation. Always-on types are not mutable to false. See [F-008 data model](../../../specs/008-notification-system/data-model.md).

#### `schedules`

The approved [ADR-026](adr/ADR-026-schedule-occurrence-and-attendance-persistence.md)
and [F-006 data model](../../../specs/006-schedule-calendar-attendance/data-model.md)
define the pending additive migration. `schedules` holds circle identity, creator,
current version and optional stop date. `schedule_revisions` holds effective-dated
weekday/biweekly, positive day/week interval, or selected-date rules, retained
local start/end clocks, 1–44,640 minute planned duration, IANA planning zone and
optional inclusive end date. `schedule_selected_dates` and
`schedule_occurrence_exceptions` persist finite dates and one-occurrence edits or
cancellations. Open-ended occurrences are computed for the requested month with
a duration-based lookback and arithmetic jump from the anchor, without a future
scheduling horizon.

An occurrence keeps `(schedule_id, original_local_date)` as its logical identity.
Recurring start locks the parent schedule and performs materialization plus the
existing F-005 media/activation/admission flow in one transaction; cancellation
and series edit take the same lock. `planned_session_details` carries local clock
inputs, resolved end, zone, recurrence key and separate cancellation; one-offs
have no schedule key. F-005's `scheduled → active → ended` status and raw presence
facts remain unchanged. `schedule_request_replays` provides scoped idempotency,
also for attendance corrections and for creating circles and ad-hoc sessions (ADR-048);
unique occurrence/attendance keys and schedule-version CAS protect retries.
The migration remains unapplied until its paired up/down scripts and tests exist.
The migration indexes revisions by `(schedule_id, effective_local_date DESC,
version DESC)`, selected dates by local date, attendance by
`(session_id,effective_status)`, and correction history by
`(session_id,user_id,at,id)`; the exact FK/check/index definitions live in the
F-006 data model and must be verified on fresh and upgraded schemas.

#### `parent_links`
Removed from MVP scope. The product currently supports direct student and teacher accounts without parent-linked account management.

#### `institutions` *(Future)*
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK | |
| name | VARCHAR(200) | NOT NULL | Institution name |
| description | TEXT | | |
| admin_user_id | UUID | FK → users.id NOT NULL | Primary admin |
| logo_url | TEXT | | RustFS URL |
| is_verified | BOOLEAN | DEFAULT FALSE | Admin approval |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | |

#### `institution_members` *(Future)*
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | UUID | PK | |
| institution_id | UUID | FK → institutions.id | |
| user_id | UUID | FK → users.id | |
| role | VARCHAR(20) | CHECK IN ('admin','teacher','student') | |
| created_at | TIMESTAMPTZ | DEFAULT NOW() | |

#### `quran_surahs` *(Reference — Static Seed Data)*
| Column | Type | Constraints | Description |
|--------|------|-------------|-------------|
| id | INTEGER | PK | Surah number 1–114 |
| name_arabic | VARCHAR(100) | NOT NULL | Arabic name (e.g., البقرة) |
| name_transliterated | VARCHAR(100) | NOT NULL | Latin transliteration (e.g., Al-Baqarah) |
| ayah_count | INTEGER | NOT NULL | Total Ayahs in this Surah |

> **Usage:** Pre-populated by seed migration (all 114 Surahs). Never modified by the application. Ayah range validation in queue API uses this table. Each end of a range is checked against its own Surah: `from_ayah` against `surah_id`, and `to_ayah` against `to_surah_id`, or against `surah_id` when the range stays in one Surah. The end may not come before the start. Invalid ranges return HTTP 422.

---

## 5. API Endpoint Planning

> **Legend:** ✅ Built · 🔲 Not built. `docs/contracts/openapi.yaml` is the contract; an endpoint missing there must be added through its spec before implementation (Constitution §III)

### Base URL: `https://api.halaqaty.app/api/v1`

### Authentication: Firebase identity plus backend device session

Flutter Firebase Auth owns email/password validation, identity creation, sign-in, and
Firebase ID-token refresh. The Go backend never receives passwords and never issues
Firebase ID or refresh tokens. `POST /auth/register` provisions a just-created Firebase
identity locally; `POST /auth/sessions` creates a backend session after Firebase sign-in.
Both require `Authorization: Bearer <firebase-jwt>`. All other protected routes require
that bearer token plus `X-Halaqaty-Session-ID`, an opaque backend-issued current-device
session identifier. A revoked or inactive session is rejected even while its Firebase ID
token remains valid.

In each app one file holds the provider's sign-in library and its error codes
([ADR-049](adr/ADR-049-google-sign-in-and-identity-boundary.md)).

---

### `/auth`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| POST | `/auth/register` | ✅ | Create user profile after Firebase registration |
| POST | `/auth/sessions` | ✅ | Create backend session after Firebase sign-in |
| POST | `/auth/logout` | ✅ | Revoke the current backend device session |
| POST | `/auth/fcm-token` | ✅ | Register or update a device FCM token (upsert by user_id + token). Checks with Firebase that the sign-in was not revoked |
| GET | `/auth/me` | ✅ | Get current user profile |
| PUT | `/auth/me` | ✅ | Update profile (name, avatar, language) |
| DELETE | `/auth/me` | ✅ | Close my account and set its erasure date 30 days ahead; 202 with the date. Owners and staff get 409 until T140 enables their closure (ADR-035) |
| POST | `/auth/me/deactivation` | ✅ | Pause my account with no time limit; same checks and the same limit for owners and staff |
| GET | `/auth/me/closure` | ✅ | What I must settle before closing: my circles, their sessions, and their transfer requests |

### `/circles`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| GET | `/circles` | ✅ | List my circles (teacher + student) |
| POST | `/circles` | ✅ | Create a new circle |
| GET | `/circles/{id}` | ✅ | Get circle details |
| PUT | `/circles/{id}` | ✅ | Update circle settings (teacher only) |
| DELETE | `/circles/{id}` | ✅ | Archive circle (teacher only) |
| POST | `/circles/join` | ✅ | Join a circle by invite code `{ invite_code }` |
| GET | `/circles/{id}/members` | ✅ | List members with roles |
| DELETE | `/circles/{id}/members/{userId}` | ✅ | Remove member from circle (teacher only) |
| POST | `/circles/{id}/leave` | ✅ | Leave a circle (OQ-067); the owner must first transfer (accepted) or archive the circle (OQ-006) |
| PUT | `/circles/{id}/members/{userId}/role` | ✅ | Teacher or supervisor changes another member's circle role |
| POST | `/circles/{id}/invite-code/refresh` | ✅ | Generate new invite code |
| GET | `/circles/discover` | ✅ | Discover public circles |
| POST | `/circles/{id}/join` | ✅ | Join a public circle |
| GET/POST | `/circles/{id}/invitations` | ✅ | List or send named invitations |
| DELETE | `/circles/{id}/invitations/{invitationId}` | ✅ | Revoke a pending invitation |
| POST/DELETE | `/circles/{id}/ownership-transfer` | ✅ | Owner asks a teacher or supervisor to take the circle, or cancels the pending request |
| GET | `/users/me/ownership-transfers` | ✅ | Requests waiting for my answer |
| POST | `/ownership-transfers/{transferId}/accept` or `/refuse` | ✅ | The named recipient answers |
| GET | `/users/me/circle-invitations` | ✅ | My invitations |
| POST | `/circle-invitations/{invitationId}/accept` | ✅ | Accept a named invitation |

### `/sessions`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| GET | `/circles/{id}/sessions` | ✅ | List sessions for a circle |
| POST | `/circles/{id}/sessions` | ✅ | Create an ad-hoc F-005 session (teacher or supervisor) |
| POST | `/sessions/{id}/start` | ✅ | Teacher or supervisor starts session and receives their participant-specific media connection |
| POST | `/sessions/{id}/join` | ✅ | Join an active session and receive the caller's media connection (members only) |
| POST | `/sessions/{id}/end` | ✅ | Teacher or supervisor ends session; duration/idle endings are system-attributed |
| GET | `/sessions/{id}` | 🔲 | Get session details |
| POST | `/sessions/{id}/leave` | ✅ | Record that the caller left the session |
| GET | `/sessions/{id}/participants` | ✅ | List session participants |
| POST | `/sessions/{id}/participants/mute-all` | ✅ | Mute every participant |
| POST | `/sessions/{id}/participants/{userId}/mute` | ✅ | Mute a participant |
| POST | `/sessions/{id}/participants/{userId}/speak-request` | ✅ | Ask a participant to open their own microphone; nobody can unmute another person |
| POST | `/sessions/{id}/participants/{userId}/remove` | ✅ | Remove participant from session |
| POST | `/sessions/{id}/lock` | ✅ | Lock session (no new joiners) |

### `/realtime`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| POST | `/realtime/tickets` | ✅ | Issue a short-lived authenticated ticket for authorized circle and session topics |

### `/queue`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| GET | `/sessions/{id}/queue` | ✅ | Get current queue state |
| POST | `/sessions/{id}/queue/rounds` | ✅ | Prepare or activate a round |
| POST | `/sessions/{id}/queue/reset` | ✅ | Finalize current history and create next round |
| POST | `/sessions/{id}/queue/advance` | ✅ | Select next waiting entry without starting it |
| PUT | `/sessions/{id}/queue/entries/{entryId}/status` | ✅ | Start, skip, or atomically complete |
| POST | `/sessions/{id}/queue/entries/{entryId}/move` | ✅ | Move one waiting entry |
| PUT | `/sessions/{id}/queue/order` | ✅ | Reorder waiting entries/pre-set candidates |
| POST | `/sessions/{id}/queue/entries/{entryId}/grade` | ✅ | Audited completed-entry correction, never of the caller's own turn |
| POST | `/sessions/{id}/queue/opt-out` | ✅ | Request or auto-approve student opt-out |
| POST | `/sessions/{id}/queue/opt-out-requests/{requestId}/decision` | ✅ | Approve/decline pending opt-out |
| PATCH | `/sessions/{id}/queue/policy` | ✅ | Change closed policy values prospectively |

Late-join append is driven by the committed F-005 participant join fact; F-003
does not expose separate add/delete entry controls.

### `/messages`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| GET | `/circles/{id}/messages` | ✅ | List circle messages (paginated) |
| POST | `/circles/{id}/messages` | ✅ | Send a message |
| DELETE | `/circles/{id}/messages/{msgId}` | ✅ | Delete a message |
| GET | `/circles/{id}/messages/pinned` | ✅ | List active pinned messages |
| POST | `/circles/{id}/messages/{msgId}/pin` | ✅ | Pin a message |
| DELETE | `/circles/{id}/messages/{msgId}/pin` | ✅ | Unpin a message |
| POST | `/circles/{id}/messages/{msgId}/read` | ✅ | Mark message as read in an active circle |
| POST | `/circles/{id}/messages/read` | ✅ | Mark the listed messages as read, up to 100 |
| GET | `/circles/{id}/messages/search` | ✅ | Search visible circle history |
| GET | `/dm/{userId}` | ✅ | List DM conversation with a user |
| POST | `/dm/{userId}` | ✅ | Send a direct message |
| DELETE | `/dm/{userId}/messages/{msgId}` | ✅ | Delete own direct message within 10 minutes |
| POST | `/dm/{userId}/messages/{msgId}/read` | ✅ | Mark direct message as read |
| POST | `/dm/{userId}/messages/read` | ✅ | Mark the listed direct messages as read, up to 100 |
| POST | `/messages/{msgId}/media-url` | ✅ | Reauthorize and renew short-lived media access |

### `/progress`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| GET | `/students/me/circles/history` | ✅ | My current and former circles, with attendance and practice counts |
| GET | `/students/me/progress` | ✅ | My Quran map: all 114 Surahs, combined or for one circle |
| GET | `/students/me/progress/surahs/{surahId}` | ✅ | One Surah: coverage, recitations, and assessments |
| GET | `/students/me/recitations/{recitationId}` | ✅ | One of my recitations; destination of a grade notification |
| GET | `/students/me/sessions/history` | ✅ | My sessions with attendance and completed recitations |
| GET | `/students/me/progress/stats` | ✅ | My analytics — Ayahs per week or month, attendance %, practice % |
| GET | `/students/me/progress/divisions` | ✅ | My coverage by Juz, Hizb, or Rub' |
| GET | `/quran/divisions` | ✅ | Medina Mushaf division segments and Juz names |
| GET | `/progress/former-circles` | ✅ | Circles I once taught or supervised, with the access end date |
| GET | `/circles/{id}/progress` | ✅ | Each student's 30-day summary (current and former staff) |
| GET | `/circles/{id}/progress/{userId}` | ✅ | One student's Quran map; `scope=all` only for a current teacher of a current student |
| GET | `/circles/{id}/progress/{userId}/sessions` | ✅ | One student's sessions and recitations; `scope=all` never adds other circles' attendance |
| GET | `/circles/{id}/progress/{userId}/surahs/{surahId}` | ✅ | One student's Surah detail |
| GET | `/circles/{id}/progress/{userId}/divisions` | ✅ | One student's coverage by Juz, Hizb, or Rub' (same access as the map) |
| GET | `/circles/{id}/progress/{userId}/stats` | ✅ | One student's statistics in this circle only |
| POST | `/circles/{id}/progress/{userId}/surahs/{surahId}/assessments` | ✅ | Record a memorization assessment (current teacher of a current student, unarchived circle; idempotency key required) |
| GET | `/circles/{id}/surah-insights` | ✅ | Surahs ranked by weak grades over 30 days (current and former staff) |

**Access (ADR-029).** One resolver in `backend/internal/progress/` decides every progress read, for one student or for a whole circle, and each query takes the resulting scope. Access is denied by default.

| Caller | Scope |
|--------|-------|
| Student | Own records in every circle, including circles they left |
| Current teacher | The whole circle. Other circles' recitations and the combined map only for a current student in an unarchived circle |
| Current supervisor | The whole circle; no assessment and no other circles |
| Former teacher or supervisor | That circle up to the latest `circle_staff_periods.ended_at`, only for students with a record by then. If the grade or note changed later, both are withheld |
| Anyone else | `403` with no record detail |

Attendance and excuses never cross circles for staff.

> **Note:** `POST /circles/{id}/progress` (manual student self-logging) was explicitly decided out of scope (OQ-020). All progress records are auto-generated from session-based recitations only.

### `/schedule`

F-006 owns these endpoints. Active teachers and supervisors
manage plans. Same- and cross-circle overlaps warn with authorized circle/time
details, and newly detected conflicts require renewed confirmation. Students
receive warnings for their own calendar only. Current membership gates all reads.

| Method | Path | Status | Description |
|--------|------|--------|-------------|
| GET/POST | `/circles/{circleId}/schedules` | ✅ | List/create versioned circle schedules |
| PATCH | `/circles/{circleId}/schedules/{scheduleId}` | ✅ | Change or stop future series occurrences |
| PATCH | `/circles/{circleId}/schedules/{scheduleId}/occurrences/{localDate}` | ✅ | Edit or cancel one unstarted occurrence |
| POST | `/circles/{circleId}/schedules/{scheduleId}/occurrences/{localDate}/start` | ✅ | Materialize and start through F-005, returning its media response |
| POST | `/circles/{circleId}/planned-sessions` | ✅ | Create a one-off planned session |
| PATCH | `/sessions/{sessionId}/planned-details` | ✅ | Edit or cancel an unstarted one-off |
| GET | `/calendar/me` | ✅ | One month in the viewer's stored timezone |
| GET | `/sessions/{sessionId}/attendance` | ✅ | Role-filtered attendance |
| PATCH | `/sessions/{sessionId}/attendance/{userId}` | ✅ | Teacher or supervisor correction with audit, never of their own attendance |
| GET | `/circles/{circleId}/excuse-requests` | ✅ | Every request for current staff; only their own for a student, also after leaving (F-007) |
| POST | `/circles/{circleId}/excuse-requests` | ✅ | Ask to be excused from one session (current student, unarchived circle) |
| GET | `/excuse-requests/{requestId}` | ✅ | One request, for its student or current staff |
| PATCH | `/excuse-requests/{requestId}` | ✅ | Edit a pending reason, or explain again after a rejection |
| POST | `/excuse-requests/{requestId}/decisions` | ✅ | Approve or reject another person's request (current teacher or supervisor) |

### `/config`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| GET | `/config/features` | 🔲 | Get feature flags for the authenticated user; deferred until the first feature that needs a flag (ADR-032) |

### `/uploads`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| POST | `/uploads/avatar` | 🔲 | Upload user avatar → returns presigned RustFS URL |
| POST | `/uploads/voice` | ✅ | Upload voice message → returns RustFS object key |
| POST | `/uploads/image` | ✅ | Upload image attachment → returns RustFS object key |
| POST | `/uploads/file` | ✅ | Upload file attachment (PDF) → returns RustFS object key |

### `/notifications`
| Method | Path | Status | Description |
|--------|------|--------|-------------|
| GET | `/notifications` | ✅ | List my notifications (paginated) |
| PUT | `/notifications/{id}/read` | ✅ | Mark notification as read |
| PUT | `/notifications/read-all` | ✅ | Mark all as read |
| GET | `/notifications/preferences` | ✅ | Get notification preferences |
| PUT | `/notifications/preferences` | ✅ | Update preferences |

---

## 6. Security Considerations

### 6.1 Authentication & Authorization

- **Identity:** Firebase Auth issues JWTs; our Go backend validates them on every request
- **Authorization:** Role-based per circle. After JWT validation, Go backend checks `circle_members` table for user's role in the requested circle
- **Firebase token lifecycle:** Firebase ID tokens expire after 1 hour; the Flutter Firebase SDK refreshes them silently. Firebase owns refresh-token rotation and reuse detection.
- **Backend session lifecycle:** The backend creates one opaque session per device after a verified Firebase sign-in. Every protected request includes its session ID; session activity extends the 30-day inactivity window. Current-device logout revokes only that session. A sign-in after a password reset revokes the sessions created before it and stops their push tokens (F-001 FR-063). After a sign-in is stored, the server reads once more when Firebase last ended the person's sign-ins, and revokes the new session if the sign-in is older or Firebase does not answer. The logout-all-devices operation (F-025, ADR-049) ends the Firebase sign-ins first and then every session and push token of the user, and takes them out of a live room. Firebase counts whole seconds, so it waits for the next one; this needs a synchronized server clock. Backend sessions do not mint access or refresh tokens.
- **Media credentials:** Generated exclusively by the Go backend through the LiveKit MVP adapter; never by the Flutter client, persisted client-side, logged, or broadcast. Authorized students receive non-admin audio-publish scope; video remains disabled. F-003 does not alter that scope.
- **Circle role lifecycle:** Roles are stored only in `circle_members`. The creator starts as teacher. Another person becomes a teacher only after accepting a named invitation. Additional teachers and supervisors are optional, and there is no distinct backup-teacher role. The owner (`teacher_id`) cannot be demoted or removed (409 `ERR_CIRCLE_OWNER_PROTECTED`), and accepting a teacher invitation never changes it; ownership moves only by an accepted `circle_ownership_transfers` request (OQ-006). Managers may change another member between student and supervisor but cannot change their own role. Any member may leave (`POST /circles/{id}/leave`, OQ-067), and the leaver's history stays. The owner (`teacher_id`) is refused until the circle is transferred to someone who accepts or archived (OQ-006); leaving never transfers ownership. See ADR-010.

#### Circle permission matrix

All rows below require `Authorization: Bearer <firebase-jwt>` and `X-Halaqaty-Session-ID`, except `/auth/register` and `/auth/sessions`, which require only the Firebase bearer token.

| Action | Required role | Expected rejection |
|--------|---------------|--------------------|
| List/read own circles and joined circle details | active member | `401` invalid credentials, `403` non-member, `404` missing circle |
| Create circle | authenticated user | `401` invalid credentials, `400` invalid role assignment input |
| Join by invite | authenticated user | `401` invalid credentials, `404` invalid invite, `409` already member |
| Update circle settings, archive circle, remove member | teacher | `401` invalid credentials, `403` non-teacher, `404` missing circle/member, `409` archiving a circle that has an active session |
| Create/start/end ad-hoc session; manage F-006 schedules and planned sessions | teacher or supervisor for F-005 ad-hoc lifecycle and F-006 planning; only current active circle managers may act | `401` invalid credentials, `403` unauthorized role, `404` missing circle/session |
| Join live session, list members, read queue/chat | active member | `401` invalid credentials, `403` non-member, `404` missing resource |
| Correct attendance, decide an excuse request | teacher or supervisor, never for themselves | `401` invalid credentials, `403` own record or unauthorized role, `404` missing or hidden record |
| Submit or edit an excuse request | active student, own requests only | `401` invalid credentials, `403` other role, former member or archived circle, `404` missing session or request |
| Grade recitation | teacher or supervisor | `401` invalid credentials, `403` student/non-member, `404` missing queue entry, `409` archived circle |
| Change another member role | teacher or supervisor | `401` invalid credentials, `403` self-change/final-teacher/student/non-member/cross-circle, `404` missing member |

### 6.2 Authentication & Authorization Flow

```mermaid
sequenceDiagram
    participant U as User
    participant App as Flutter App
    participant FB as Firebase Auth
    participant API as Go Backend
    participant DB as PostgreSQL circle_members

    Note over U,DB: Phase 1 — Identity (Authentication)
    U->>App: Sign in (Google / Apple / Email)
    App->>FB: signInWith(provider)
    FB-->>App: Firebase ID Token (JWT, 1hr expiry)
    App->>API: POST /auth/register { display_name }<br/>[Authorization: Bearer firebase_jwt]
    API->>FB: VerifyIDToken(jwt) → uid ✓
    API->>DB: INSERT users + user_sessions (firebase_uid, display_name, ...)
    API-->>App: { user, session_id, expires_at }

    Note over U,DB: Phase 2 — Authorization (per-circle role check)
    App->>API: GET /circles/{id}<br/>[Authorization: Bearer firebase_jwt, X-Halaqaty-Session-ID]
    API->>FB: VerifyIDToken(jwt) → uid ✓
    API->>DB: SELECT role FROM circle_members<br/>WHERE circle_id=$1 AND user_id=$2
    DB-->>API: role = "teacher"
    API-->>App: 200 Circle { ... }

    Note over API,DB: ⚠️ No Firebase custom claims for authz.<br/>All roles are per-circle from circle_members.<br/>Role changes take effect immediately — no cache delay.
```

### 6.3 Media Room Security (MVP LiveKit)

- Each session generates a stable opaque, non-guessable `media_room_ref` mapped to a LiveKit room by the MVP adapter
- Room names are not publicly guessable
- Each participant needs a JWT from Go backend to join — no anonymous access
- Teacher's JWT includes `RoomAdmin: true` (can mute, remove)
- Student's JWT includes `CanPublish: true`, `CanPublishVideo: false`, and never includes `RoomAdmin`
- F-003 records voluntary recitation order only; teachers/supervisors retain explicit F-005 mute, mute-all, remove, lock, and end controls
- Room is deleted from LiveKit server when session ends

### Rate Limiting

- REST API: rate limited by IP and by user ID
- WebSocket: connections limited per user (max 3 active connections per user; at the limit, connections that do not answer a ping within 3 seconds are closed first) and inbound frames per connection (max 30 per minute); the realtime hub reads both from `AUTH_WS_MAX_CONNECTIONS_PER_USER` and `AUTH_WS_MAX_MESSAGES_PER_MIN`
- Message sending: max 30 messages per minute per user per circle
- File uploads: max 10 uploads per hour per user

### 6.4.1 Database Indexing Strategy

**Canonical indexing policy:**

1. **Foreign key indexes (not automatic):** Create indexes on FK columns when they’re used in joins/filters or to avoid FK-related lock contention (PostgreSQL does not add these indexes for you).
2. **Search & filtering:** Columns in WHERE clauses must be indexed (e.g., `circle_id`, `user_id`, `session_id`, `surah_id`).
3. **Sorting:** Columns in ORDER BY clauses should have indexes (e.g., `created_at`, `sent_at`).
4. **Partial indexes:** Use for soft-deletes and status filters (e.g., WHERE `deleted_at IS NULL`).

**Index naming convention:**
```
idx_<table>_<column>                    -- simple
idx_<table>_<col1>_<col2>               -- composite
idx_<table>_<col>_partial_<condition>   -- partial (e.g., idx_messages_circle_id_partial_not_deleted)
```

**Index review checklist (before merge):**
- [ ] Query uses indexed columns in WHERE/JOIN/ORDER BY
- [ ] Composite indexes follow query predicate order
- [ ] Partial indexes used for soft-deletes and status filters
- [ ] No redundant indexes (e.g., don't index both `col` and `(col, col2)` unless both are used)
- [ ] Index size estimated (large indexes slow writes)

**Periodic audit:** Run `EXPLAIN ANALYZE` on top 10 queries monthly and recommend new indexes.

### 6.4.2 Column Versioning (`updated_at` Coverage)

**Policy:** All tables containing user-modifiable data should have an `updated_at TIMESTAMPTZ DEFAULT NOW()` column.

**Current coverage:**
- ✅ users, circles, circle_members, circle_invites, sessions, messages, memorization_progress
- ✅ schedules, schedule_occurrence_exceptions, session_attendance (migration 000020)
- ⚠️ **Audit required:** recitation_queue, recitation_queue_entries, planned_session_details, device_tokens, message_reads

**Tables that should NOT have `updated_at`:**
- Reference data (quran_surahs, quran_divisions) — immutable
- Audit logs (session_participant_presence) — append-only
- Event logs — append-only
- Progress history (circle_staff_periods, recitation_grade_changes, surah_assessments, attendance_excuse_decisions) — trigger-maintained or append-only

**Migration plan:** Create migration to add `updated_at` to missing tables; update repository methods to set `updated_at = NOW()` on all UPDATEs.

### 6.5 Input Validation

- All API inputs validated and sanitized server-side (never trust client)
- Ayah numbers validated against `quran_surahs` reference table (e.g., Al-Baqarah has 286 Ayahs; `to_ayah: 300` returns HTTP 422)
- File type validation (MIME type, not just extension)
- Max file sizes enforced server-side (not just client-side)
- SQL injection prevention via parameterized queries (Go `database/sql` with `pgx`)
- XSS prevention: message content stored as plain text; HTML escaped on display

### 6.6 Data Privacy

- Chat media is stored by private object key in a versioned RustFS bucket; signed URLs and version IDs are never persisted or logged
- Message media URLs are short-lived projections renewed only after current group/DM authorization; attachment deletion fails closed unless a delete marker revokes versionless access, and reconciliation repairs marker-before-database-commit crashes while retained bytes await parent cleanup
- Personal data (email, phone) not returned in group-visible APIs
- Live-session recording is disabled in MVP (no session audio/video capture/storage). User-initiated F-004 chat voice notes are discrete access-controlled message attachments and do not use `FEATURE_RECORDING_ENABLED`.

### 6.7 Transport Security

- HTTPS enforced everywhere (TLS 1.2+, Cloudflare handles certificates)
- WebSocket connections over WSS (TLS)
- LiveKit WebRTC streams encrypted with DTLS/SRTP (built into WebRTC protocol)
- HSTS headers set

### 6.8 Future Security Improvements

- **End-to-end encryption** for direct messages (P3)
- **Two-factor authentication** for teacher accounts (P2)
- **Broader audit logging** for sensitive actions beyond F-004's required durable teacher-deletion record
- **GDPR data export** — allow users to download all their data

### 6.9 Privacy Risk Register for Live-Session Recording (Post-MVP)

- Live-session recording introduces high privacy sensitivity, especially for circles with minors.
- Any future live-session recording rollout requires explicit participant consent UX, retention limits, and strict access controls.
- `FEATURE_RECORDING_ENABLED` must remain OFF until that privacy/legal framework is approved; it does not govern F-004 voice-note attachments.

### 6.10 Firebase Auth Availability & Degraded Mode

Firebase Auth has a 99.95% SLA but has experienced brief outages historically. Behavior during unavailability:

| Scenario | System Behavior |
|----------|----------------|
| Firebase down — active session in progress | Valid JWTs (< 1 hour old) continue to work; sessions are uninterrupted |
| Firebase down — new login attempt | Login fails gracefully: "Authentication temporarily unavailable, try again shortly" |
| Token refresh fails (Firebase down) | Go backend returns HTTP 401; Flutter SDK retries up to 3× before prompting re-login |
| Firebase down — token < 1 hour old | User continues uninterrupted (cached token still valid) |
| Extended outage (> 1 hour) | Users with expired tokens must wait for Firebase recovery before re-authenticating |

**Cached Token Policy:** Firebase tokens have a 1-hour TTL. The FlutterFire SDK caches and auto-refreshes silently. During a brief outage, users authenticated within the last hour are unaffected.

**Migration Path Away from Firebase Auth:** Firebase Auth is the identity layer only (ADR-001). Authorization lives in our PostgreSQL `users` table. Migrating to another provider (e.g., Auth0, Supabase Auth, custom JWT) requires:
1. New JWT validation middleware in Go (swap Firebase public key URL)
2. New Flutter auth package
3. One-time migration of `users.firebase_uid` values

Today about 30 files of the Flutter app and 5 of the web app call Firebase sign-in directly, so a move would touch all of them. F-025 puts one boundary in each app first; the server already has one ([ADR-049](adr/ADR-049-google-sign-in-and-identity-boundary.md)). Push notifications stay on Firebase either way.

---

## 7. Dependency Version Matrix

`mobile/pubspec.yaml` and `backend/go.mod` are authoritative. Update this table when bumping a dependency listed here.

### Flutter

| Package | Pinned Version | Notes |
|---------|---------------|-------|
| `livekit_client` | `^2.16.0` | Official LiveKit Flutter SDK; breaking changes between major versions |
| `firebase_auth` | `^7.1.0` | Firebase Auth (FlutterFire) |
| `firebase_messaging` | `^17.1.0` | FCM push notifications |
| `flutter_riverpod` | `^2.6.0` | State management (ADR-003) |
| `go_router` | `^14.6.0` | Navigation |
| `record` | `^7.1.1` | User-initiated chat voice-note capture and amplitude samples |
| `just_audio` | `^0.10.6` | Foreground chat voice-note preview and playback |
| `image_picker` | `^1.2.3` | Native JPEG/PNG selection |
| `file_picker` | `^13.6.3` | Native PDF selection; moves with `flutter_secure_storage`, both pin `win32` |
| `flutter_secure_storage` | `^11.2.0` | Session id, pending cleanup marks, unsent messages and device choices |

### Go Backend

| Module | Pinned Version | Notes |
|--------|---------------|-------|
| `net/http` | Go 1.27 standard library | HTTP server and routing (ADR-031) |
| `livekit/server-sdk-go/v2` | `v2.20.1` | LiveKit room + token management |
| `gorilla/websocket` | `v1.5.4` pre-release | WebSocket upgrades |
| `jackc/pgx/v5` | `v5.14.1` | PostgreSQL driver |
| `golang-migrate` CLI | Not in `go.mod` | Schema migrations (ADR-006) |
| `firebase.google.com/go/v4` | `v4.23.0` | Firebase Admin SDK (identity and FCM) |
| `minio/minio-go/v7` | `v7.4.1` | Narrow S3-compatible chat object/versioning client; talks to RustFS |

### Infrastructure

| Component | Minimum Version | Notes |
|-----------|----------------|-------|
| LiveKit Server | `v1.14.1` | Pinned in `docker-compose.yml` |
| PostgreSQL | `18.x` | Requires `gen_random_uuid()` (PG 13+) |
| RustFS | `1.1.0` | Pinned by digest in `docker-compose.yml` (ADR-047); private chat bucket uses versioning |
| Docker | `26.x` | Local dev and production |

> **Policy:** Use `^` (caret) constraints in `pubspec.yaml`; `go.mod` records exact versions. Pin LiveKit Server version explicitly in `docker-compose.yml`. Version bumps require test run and PR description callout.

---

*This document is the source of truth for technical architecture.*

*See [DEPLOYMENT.md](../deployment/DEPLOYMENT.md) for infrastructure and deployment details.*

