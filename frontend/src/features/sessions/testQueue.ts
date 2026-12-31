import type { QueueEntry, QueueState } from './events'

export const testEntry = (position: number, change: Partial<QueueEntry> = {}) =>
  ({ id: `e${position}`, student_id: `u${position}`, student_name: `Student ${position}`, position, status: 'waiting', grade: null, version: 1, ...change }) as QueueEntry

export const testQueue = (change: Partial<QueueState> = {}) =>
  ({
    session_id: 's1', round_id: 'r1', round_number: 1, round_type: 'revision', lifecycle: 'active', version: 5, grading_required: false,
    surah_id: 1, from_ayah: 1, to_ayah: 7, selected_entry_id: null, preorder: [], next_prepared_round: null,
    policy: { opt_out: 'approval_required', version: 1 }, entries: [testEntry(1), testEntry(2), testEntry(3)], ...change,
  }) as QueueState
