# Data Model: Next Assignment

One new table, proposed in [ADR-044](../../docs/engineering/architecture/adr/ADR-044-next-assignment-storage.md). No existing table changes.

## `next_assignments`

| Column | Type | Rule |
|---|---|---|
| `circle_id` | UUID | Not null |
| `student_id` | UUID | Not null |
| `part` | VARCHAR(30) | `new_memorization`, `revision`, or `old_revision` |
| `surah_id` | INTEGER | Not null, references `quran_surahs` |
| `from_ayah` | INTEGER | Not null |
| `to_surah_id` | INTEGER | Null when the range ends in `surah_id`; references `quran_surahs` |
| `to_ayah` | INTEGER | Not null |
| `set_at` | TIMESTAMPTZ | Not null, `clock_timestamp()`, also on replacement |

- Primary key `(circle_id, student_id, part)`. No other index.
- `(circle_id, student_id)` references `circle_members (circle_id, user_id)` with `ON DELETE CASCADE`.
- Range check as in `ck_progress_ayah_range` (ADR-033). The service checks Ayah counts with `queue.QuranRange.Validate`.

## Worked out when reading

- **Counted turns**: `memorization_progress` rows with the same `student_id` and `circle_id`, `type = part`, and `created_at > set_at`. Q4 would leave out rows graded `repeat`.
- **Done**: the counted turns together cover the part. A done part is not returned.
- **Rest**: when they cover some of it, the shortest continuous range holding the Ayahs left. Staff only.

## Life of a part

| Event | Effect |
|---|---|
| Set or changed by staff | Row written, `set_at` now |
| Cleared by staff | Row deleted |
| Recited in full | Row stays, not returned |
| Recited in part | Unchanged; the rest is offered |
| Absent, skipped, opted out | Unchanged |
| Student leaves or is removed | Row deleted with the membership |
| Student becomes staff there; circle archived; account deactivated | Hidden, kept |
| Account erased | Row deleted by the erasure transaction |

## Erasure inventory

`next_assignments`: the person's rows are deleted, with or without a kept name. Add it to `erasureInventory` in `erasure_inventory_integration_test.go` and to the inventory in the [F-001 data model](../001-auth-roles-profile/data-model.md) when the table is built.
