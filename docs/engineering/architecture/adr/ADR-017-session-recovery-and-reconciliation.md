# ADR-017: Session Recovery and Reconciliation

**Status:** Accepted  
**Date:** 2026-08-19  
**Deciders:** Karim (product owner)

> **Amended 2026-12-22 (F-005 T116, technical, no product change):** the app
> does not refresh a media credential with a timer. While connected, the
> LiveKit server pushes each participant a fresh token about every 5 minutes
> (`tokenRefreshInterval` in LiveKit's `pkg/service/roommanager.go`, valid for
> at least 10 minutes), and the SDK uses it for its own reconnects; the SDK
> offers the app no way to set a token. Every reconnect the app makes asks the
> server for a new credential through authenticated join. Test:
> `mobile/test/features/sessions/application/session_microphone_controller_test.dart`,
> "after a short credential runs out, Retry connects with a new one". This
> replaces "refreshed through authenticated start/join" under Decision.

> **Amended 2026-12-31 (OQ-052, approved by Karim):** the app no longer stops
> after three attempts. Someone who was in the room is brought back
> automatically, with waits of 1, 2, 4, 8, 16, then 20 seconds plus up to half
> at random, so at most 30 seconds apart. While audio is live, an attempt
> reads the participants and queue and opens a new realtime connection. When
> audio is lost, it repeats the authenticated join, with the microphone off and
> only while the app is on screen: Android refuses the lasting notification
> to a hidden app (FR-017a), so on a locked phone the join waits until the app
> is shown. It stops on leaving, removal, sign-out, the session's end, or
> `401`, `403` or `404`. It also stops when LiveKit reports an entry on another
> device (`duplicateIdentity`), because each device would end the other in
> turn. A device that was offline then gets no such report: when it returns
> with the app on screen, it takes the session over once. The waits start
> short again only after a connection worked for 10 seconds. If the server does not count
> the person as present, the app keeps waiting, because the server would refuse
> their session topic; the server restores them once it sees their audio.
> This replaces "stops automatic retries" and, for someone already inside, "never
> performs an unbounded REST retry loop" under Decision. A first entry that
> fails still waits for Retry. Test:
> `mobile/test/features/sessions/application/session_room_reconnect_test.dart`.

> **Amended 2026-12-31 (technical, no product change): which sessions a sweep
> looks at, and the limit of 25.** The sweep selected every ended session and
> wrote its attendance again every 30 seconds.
>
> - *Ended sessions:* the first sweep after each start lists all of them. Later
>   sweeps list only those that ended since the last successful listing, with
>   an overlap of 65 minutes, and those whose attendance is not final. A room
>   is closed in each sweep until 65 minutes after the ending, because a
>   credential issued before it can reopen the room, and then once more.
> - *Attendance* is written only while it is not final. Ending a session
>   already makes it final in the same transaction, so this is a repair.
> - *Failures:* a session whose closing or attendance failed, or that was busy,
>   stays on a list in memory until it succeeds, however long ago it ended.
>   After a restart the first sweep finds it again. Still no recovery table or
>   retry columns.
> - *The limit:* 25 is the page size, not the most a healthy sweep does.
>   Scheduled and active sessions are walked up to 100 pages, because an
>   automatic ending must not wait for its turn. Ended sessions have no such
>   cap: with 25 in each sweep, the first pass over 10,000 sessions would take
>   over three hours, and a room left open by the process before it could stay
>   open that long. While closing fails, a sweep stops after 25 ended sessions
>   and the next one goes on after them, so an outage costs at most 25
>   attempts of 3 seconds. Attendance has its own 25.

## Context

F-005 crosses a PostgreSQL lifecycle transaction with LiveKit room creation,
credential issuance, participant presence, and room closure. A process can stop
between either side of those operations. The existing F-005 artifacts also
contained contradictory recovery wording: provider outage was terminal in the
specification but retryable in the product journey and canonical `503` REST
contract; the current implementation generated a new random room reference on
each start attempt even though ADR-015 requires deterministic reconciliation;
and a provider close failure could be returned after `ended` had already been
committed.

## Decision

- PostgreSQL remains authoritative for lifecycle, membership, presence, lock,
  removal, and participant count.
- The provider room reference is a stable, opaque, non-guessable value derived
  from the session UUID with a backend-only HMAC key. It is never a literal
  session/circle/user ID, public response field, event field, log field, or
  metric label.
- A session-scoped PostgreSQL advisory lock covers start, join/reconnect through
  credential issuance, end, and reconciliation. Foreground operations take the
  blocking lock; the background worker uses a transaction-scoped try-lock and
  skips busy sessions.
- The reconciler runs once at startup and every 30 seconds thereafter. It scans
  at most 25 scheduled, active, and ended candidates per state. Each candidate
  receives one provider attempt with a 3-second child context; failures are
  retried on a later sweep. No recovery table or retry columns are added in MVP.
- Scheduled rows with no persisted room reference are checked for the
  deterministic orphan candidate; active rows are ensured against their
  persisted reference; ended rows are closed idempotently. A missing provider
  room is treated as an idempotent close success.
- Provider outage is recoverable, not a lifecycle terminal state. Start/join
  return `503 ERR_MEDIA_UNAVAILABLE` with no credential and no presence/count
  mutation. The client offers Retry/Leave and never performs an unbounded REST
  retry loop.
- End persists `ended` and its allowed reason before cleanup. The end response
  returns the committed ended session even if provider close fails; cleanup is
  redacted telemetry plus background reconciliation.
- WebSocket transport retries at 1s, 2s, and 4s. After those attempts the
  client stops automatic retries and offers “Tap to rejoin.” A media credential
  within two minutes of expiry is refreshed through authenticated start/join.
- The server selects a fresh join or an eligible pre-lock reconnect from
  durable presence. Clients do not choose the path with a recovery flag.

## Alternatives rejected

- A recovery table or outbox in MVP: adds durable state and replay machinery
  before scale requires it; repeated idempotent sweeps are sufficient.
- Literal session IDs as room names: conflicts with the non-guessable room
  security requirement.
- Random room references per retry: makes crash orphan identification
  impossible.
- Automatic ending on provider outage: invents a lifecycle reason and loses the
  distinction between infrastructure failure and session policy.
- Infinite synchronous retries or a job framework: risks request hangs and
  speculative infrastructure.

## Consequences

The implementation must add the HMAC room-reference derivation, shared
session-lock boundary, durable reconnect selection, bounded reconciler, `503`
error mapping, and cleanup tests before Phase 4 can pass. Repeated scans and
metrics for lock contention, provider outcomes, reconciliation latency, and
oldest pending cleanup are accepted MVP costs. Credentials, room references,
Firebase tokens, backend session IDs, and user IDs remain excluded from logs
and metric labels.
