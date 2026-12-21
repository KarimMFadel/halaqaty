# Data Model: F-020 Live Circle Room

No migration, table, or column.

## Queue state additions (read only)

| Field | Who sees it | Source |
|---|---|---|
| `next_prepared_round` | Teachers and supervisors; missing for students | The lowest prepared round of the session, while another round is active |
| `entries[].skipped_by_finish` | Whoever sees the entry | True when the entry is `skipped`, its round is `finalized`, `updated_at` equals the round's `finalized_at`, and `resolved_by` is set |

The two timestamps are equal because the finish transaction sets both with `NOW()`. A turn
skipped by hand has an earlier `updated_at`. When the session ends, the same policy leaves
`resolved_by` empty, so those turns are not reported as an early finish. Under
`preserve_last_state` an unfinished turn stays `waiting` or `reciting` in a finalized round; the
app shows that the round finished. A later grade correction never touches a skipped
entry.

## State rules

**Round:** `prepared → active → finalized`, unchanged. Only one round is active.

| Command | Allowed when | Result |
|---|---|---|
| Finish | The named round is active and its version matches | Finalized under the session policy; the lowest prepared round becomes active |
| Finish, repeated with the same key and round | The first one succeeded | The current round, with no second effect |
| Finish, otherwise | | `409`, nothing changes |

**Skip request:** `pending → approved | declined`, unchanged.

| Event | Effect on a pending request |
|---|---|
| The recitation starts | `declined`, decided by the teacher who started; the turn is kept |
| The teacher answers | Approval needs a waiting entry; today the server does not check this |
| The round is finished | It stays `pending` in history and can no longer be answered, as today |

A new request needs an entry with status `waiting`. Being chosen does not change that status.

**Late joiner:** joining raises the round version. A press on "Start round 2" made before the
join is therefore refused, and the teacher sees the new student first.
