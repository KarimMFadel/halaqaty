# F-008 Data Model

This model describes the approved F-008 persistence in paired migration `backend/migrations/000021_notification_system.up.sql` / `.down.sql`. PostgreSQL is authoritative; FCM is an external transport only. F-003 queue occurrence persistence is separately owned by migration 000023 and is not part of F-008's schema or storage access.

## Notification

One row represents one approved event for one recipient, regardless of the number of delivery channels.

- `id`: UUID primary key.
- `user_id`: recipient FK to `users.id`; access is always scoped to the authenticated recipient.
- `type`: stable allowlisted event type from the feature-local event catalog.
- `source_event_id`: stable source-owned event identifier; never a copied source payload.
- `source_ref`: typed opaque reference sufficient to navigate to authorized source details.
- `push_expires_at`: UTC deadline from source event time, capped at 24 hours for ordinary events or 30 days for mandatory manager-deletion notices, shortened by any earlier source-specific cutoff.
- `created_at`: UTC timestamp used for 30-day history ordering/visibility.
- `is_read`, `read_at`: read state. A preference-muted notice remains unread until an explicit read action.
- `delivery_state`: pending-no-device, pending-attempt, accepted-by-provider, suppressed-preference, suppressed-quiet-hours, expired, or exhausted; describes push state only and never claims handset receipt.
- `next_attempt_at`, `attempt_count`, `last_error_class`: bounded retry scheduling and operational diagnosis without sensitive provider payloads.
- `preference_override`: true only for the required manager-deletion notice, which bypasses ordinary circle-archive preference.
- Unique `(user_id, type, source_event_id)` constraint prevents duplicate history/intents on replay.

Message text and grades are not duplicated. The stored display projection uses generic lock-screen-safe text and typed navigation metadata. Authorized details load from their source after opening.

Active projection types follow the notification matrix: `session_reminder`, `group_message`, `private_message`, `grade_posted`, `circle_invitation`, `queue_next_soon`, `queue_your_turn`, `student_joined_circle`, `circle_archived`, `session_started`, and `session_ended`. `student_joined_circle` is active. `student_joined_session` may remain a reserved event type, but its projection is deferred until F-005 defines recipient scope; it is not an active matrix obligation or projection trigger. `circle_invitation` is projected only from F-002's authorized named-invitation send and its recipient-scoped transactional notification projection.

## DeviceToken

Owned by authenticated account/device registration boundary.

- `id`: UUID; `user_id`: account FK; `token`: secret registration value; `platform`: allowlisted Android/iOS/web; optional non-identifying device label; created/last-seen timestamps.
- Unique `(user_id, token)`. Token is never returned in notification history and is redacted from logs.
- Invalid/unregistered FCM tokens are deleted through the same owner boundary. Authenticated clients can detach one token before logout/account switch; account closure removes all tokens.

## NotificationPreference

One user-level setting per configurable type, plus one quiet-hours configuration.

- `(user_id, type)` unique; `enabled` defaults true for configurable types.
- Always-on types are not represented as mutable false values and API validation rejects attempts to disable them.
- Quiet-hours start/end are local wall-clock times with default 22:00–07:00; interpret with the user's current stored profile IANA timezone at evaluation time. Reject invalid/equal interval values according to contract; overnight interval is supported.
- Missing preference rows resolve to the matrix default ON; avoid pre-seeding every user/type.

## NotificationDeviceAttempt

One row tracks one notification on one registered device, allowing independent outcomes for users with multiple tokens. It references the notification and `device_tokens.id`; it never duplicates the raw token. It stores provider state (pending, accepted, suppressed, exhausted), attempt count, next-attempt timestamp, and a safe error class. Attempts are bounded and use the existing retry/parking pattern.

## State and retention

- Creation transaction writes the history row and pending intent atomically with the source transition (or its existing durable outbox handoff). With no token, state remains pending-no-device until registration or expiry; this does not change history/unread or manager-deletion commit.
- Evaluate ordinary notification preference once before the first push dispatch; if suppressed, that occurrence is terminal. Recheck quiet hours immediately before every per-device send for all F-008 push types, including always-on types, retries, and successive devices; quiet-hours suppression is terminal for that occurrence. The mandatory manager-deletion `preference_override` bypasses only ordinary preference and adds no special quiet-hours retry rule.
- Transient send errors retry with bounded exponential backoff and a terminal exhausted state plus metric/log signal; accepted FCM sends terminate delivery attempts but do not set read state.
- Pending ordinary intents expire no later than 24 hours after source event; required manager-deletion push expires no later than 30 days. Apply earlier source-specific cutoffs only where already approved; F-006 reminder offsets expire when the next closer configured offset becomes due, and the final offset expires at occurrence start. T056 adds no earlier queue-prompt cutoff.
- History API includes only rows with `created_at` inside the rolling 30-day window. A periodic bounded cleanup deletes expired notification rows and related attempt state. Required deletion intents cannot be erased while pending; clean them only after terminal delivery state, preserving no more than the approved 30-day history requirement once delivery has settled.
- Unread count is derived from the recipient's retained unread rows, not FCM callbacks. Read-all and individual-read operations are transactional/idempotent.

## Authorization and privacy

- Every query filters by authenticated `user_id`; source eligibility is checked before creation and rechecked for volatile dispatch eligibility.
- `supervisor_handoffs` is a request-only array of `{circle_id, supervisor_user_id}` objects. Manager deletion validates exactly one active supervisor for each currently owned active circle, with no duplicate or extra selections, inside the closure transaction. These selections are not persisted and do not transfer ownership; they require no new schema.
- `source_ref` is not authorization. Deep-link resolution performs the source feature's normal permission check.
- Private message bodies, grade details, credentials, media endpoints, room references, and raw FCM tokens are excluded from push and diagnostic logs.

## F-003 queue prompt source handoff (T056; current implementation)

F-003 owns immutable versioned prompt facts in its transactional queue outbox and the separate F-003-owned indexed lookup from projected source ID to the exact outbox occurrence. This boundary is implemented in `backend/internal/queue/prompt_occurrence.go`: `Repository.ResolvePromptOccurrence` authenticates indexed immutable facts and returns the original session/source time; `Repository.PromptOccurrenceEligible` checks volatile current eligibility. The queue projector in `backend/internal/queue/outbox.go` and API wiring in `backend/cmd/api/main.go` consume that boundary. F-008 has no direct queue-outbox/index SQL or ownership. The projected `source_event_id` stays the existing UUIDv5 built from the parent outbox event ID, exact prompt type, and recipient; the notification's `source_ref` remains `session` plus the original session UUID. The notification primary key remains independent.

The approved ordinary queue-push deadline is captured immutable `source_event_at + 24 hours`; T056 adds no earlier queue-specific cutoff. Do not extend expiry because projection, token registration, retry, or replay happened later. Separate authenticated original-fact lookup from volatile push eligibility: on projection, authenticate the indexed occurrence and original recipient through F-003, then create history for that recipient even if the occurrence is stale for push. Never reconstruct facts or infer a recipient from mutable queue state. Evaluate volatile eligibility separately at projection/notification registration, then recheck it at token-registration wake, dispatch, and immediately before every individual device attempt, including retries. F-008 verifies the existing notification `source_ref` against the resolver-returned session and delegates current session, membership, and event-specific queue eligibility to F-003. `queue.next_soon` must remain the same uninvalidated next occurrence, and `queue.your_turn` must still refer to the original entry in `reciting`. A stale but authentic occurrence retains original history/read state but cannot push while ineligible. Membership loss is a volatile eligibility failure and suppresses push only; it does not invalidate the occurrence or history. Do not add a media-presence requirement to F-008 notification delivery; F-005's WebSocket topic subscription retains its existing presence authorization. Evaluate ordinary preference only before the first push and quiet hours before each device send. Release database locks before FCM network calls; eligibility can change after the final check, and an already in-flight send cannot be recalled. FCM acceptance remains provider acceptance only.

Reset uses two transactions: the first finalization transaction invalidates the old next-soon occurrence and creates no new occurrence; only a later successful activation transaction creates a new occurrence. Permanent occurrence invalidation is limited to the transactional cease-to-be-next transition for `queue.next_soon`; external F-002 membership loss does not set occurrence `invalidated_at` or require a cross-feature mutation hook. A failed membership check follows existing F-008 push-suppression behavior but does not mutate occurrence validity or history.
