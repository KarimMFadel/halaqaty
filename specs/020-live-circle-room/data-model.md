# Data Model: F-020 Live Circle Room

No migration, table, or column.

## Queue state additions (read only)

| Field | Who sees it | Source |
|---|---|---|
| `next_prepared_round` | Teachers and supervisors; missing for students | The lowest prepared round of the session, while another round is active |
| `entries[].skipped_by_finish` | Whoever sees the entry | True when the entry is `skipped`, its round is `finalized`, and `updated_at` equals the round's `finalized_at` |

The two timestamps are equal because the finish transaction sets both with `NOW()`. A turn
skipped by hand has an earlier `updated_at`. A later grade correction never touches a skipped
entry.

## State rules

**Round:** `prepared → active → finalized`, unchanged. Only one round is active.

| Command | Allowed when | Result |
|---|---|---|
| Finish | The named round is active and its version matches | Finalized under the session policy; the lowest prepared round becomes active |
| Finish, repeated with the same key | The first one succeeded | The current state, with no second effect |
| Finish, otherwise | | `409`, nothing changes |

**Skip request:** `pending → approved | declined`, unchanged.

| Event | Effect on a pending request |
|---|---|
| The recitation starts | `declined`, decided by the teacher who started; the turn is kept |
| The teacher answers | As today, only while the entry is waiting |
| The round is finished | It stays `pending` in history and can no longer be answered, as today |

A new request needs an entry with status `waiting`. Being chosen does not change that status.

**Late joiner:** joining raises the round version. A press on "Start round 2" made before the
join is therefore refused, and the teacher sees the new student first.
