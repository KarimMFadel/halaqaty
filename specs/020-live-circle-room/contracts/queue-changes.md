# Contract Changes: F-020

Proposal. The first server task merges it into `docs/contracts/openapi.yaml` and
`docs/contracts/ws_events.md`; those files then decide.

## REST

### `POST /sessions/{sessionId}/queue/rounds/{roundId}/finish` (new)

- `operationId`: `finishQueueRound`. Current teachers and supervisors only.
- Header: `Idempotency-Key`, optional, as for the other queue commands.
- Body: `{ "expected_version": 7 }`, required, minimum 1.
- `200`: `QueueState` of the round that is now current: the one that started, or the finished one when none was prepared.
- `409`: the round is not active, or its version changed. Nothing changed.
- `400`, `401`, `403`, `404`, `422`, `429`: as for `advance`. A round of another session is `404`.

### `QueueState` (changed)

```yaml
next_prepared_round:        # optional; teachers and supervisors only
  type: object
  required: [round_id, round_number, round_type, version, surah_id, from_ayah, to_ayah, grading_required]
```

It uses the same range and Surah name fields as `QueueState`, including the optional
`to_surah_*` fields, and adds `preorder`, so that its order can be changed with the existing
`PUT /queue/order`.

`PUT /queue/order` already changes the lowest prepared round (`LowestPreparedRound` in
`handler.go`), so it needs no new parameter.

### `QueueEntry` (changed)

`skipped_by_finish: boolean`, present only when true.

### Existing operations

| Operation | Change |
|---|---|
| `POST /queue/reset` | A stale `expected_version` now gives `409` |
| `POST /queue/opt-out` | `409` once the recitation has started. A repeat of an existing request still returns it |
| `PUT /queue/entries/{entryId}/status` to `reciting` | Declines a pending skip request |

## WebSocket

### `queue.round_prepared` (new, teachers and supervisors only)

Sent when a round is prepared while another is active. Payload: `session_id`, `round_id`,
`round_number`, and `version`, all of the prepared round. The app then reads the queue state.

### Changed meaning

- `queue.round_finalized`: gains the reason `finished`.
- `queue.opt_out_declined`: also sent when the recitation starts while a request is waiting.
