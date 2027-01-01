import { describe, expect, it } from 'vitest'
import { decodeSessionEvent } from './events'
import { isManager, withEvent } from './participants'

const event = (type: string, payload: Record<string, unknown>, event_id?: string) =>
  ({ type, event_id, occurred_at: '2026-12-30T10:00:00Z', payload: { session_id: 's1', ...payload } }) as never

describe('decodeSessionEvent', () => {
  it('ignores another session and unknown types', () => {
    expect(decodeSessionEvent(event('session.ended', {}), 'other')).toBeNull()
    expect(decodeSessionEvent(event('session.anything', {}), 's1')).toBeNull()
  })

  it('reads a snapshot by the id of its session', () => {
    const snapshot = { type: 'session.snapshot', payload: { session: { id: 's1', is_locked: true }, participants: [] } } as never
    expect(decodeSessionEvent(snapshot, 's1')).toEqual({ kind: 'snapshot', isLocked: true, participants: [] })
  })

  it('names the entries of a queue state as the REST contract does', () => {
    const state = event('queue.state', { round_id: 'r', version: 2, policy: {}, entries: [{ queue_entry_id: 'e', position: 1 }] }, 'q1')
    expect(decodeSessionEvent(state, 's1')).toMatchObject({ kind: 'queue', id: 'q1', change: { type: 'state', queue: { entries: [{ id: 'e' }], preorder: [] } } })
  })

  it('reads the queue again for a prepared round, whose version is its own', () => {
    expect(decodeSessionEvent(event('queue.round_prepared', { round_id: 'r2', version: 1 }, 'q2'), 's1')).toMatchObject({ change: { type: 'reload' } })
  })

  it('drops a queue event without an id, which could not be told from a repeat', () => {
    expect(decodeSessionEvent(event('queue.advanced', { round_id: 'r', version: 3 }), 's1')).toBeNull()
  })
})

describe('withEvent', () => {
  const person = { user_id: 'a', display_name: 'A', role: 'student' as const, is_currently_present: true, hand_raised_at: null }
  const apply = (type: string, payload: Record<string, unknown>) => withEvent([person], decodeSessionEvent(event(type, payload), 's1')!)

  it('raises and lowers a hand', () => {
    expect(apply('session.hand_raised', { participant_id: 'a' })[0]?.hand_raised_at).toBe('2026-12-30T10:00:00Z')
    expect(apply('session.hand_lowered', { participant_id: 'a' })[0]?.hand_raised_at).toBeNull()
  })

  it('keeps someone who left, no longer present, and adds someone new', () => {
    expect(apply('session.participant_removed', { user_id: 'a' })).toEqual([{ ...person, is_currently_present: false }])
    expect(apply('session.participant_joined', { user_id: 'b', display_name: 'B', role: 'teacher' })).toHaveLength(2)
  })

  it('adds someone of an unknown role under that role, who manages nothing', () => {
    const joined = apply('session.participant_joined', { user_id: 'b', display_name: 'B', role: 'from_newer_server' })[1]!
    expect(joined.role).toBe('from_newer_server')
    expect(isManager(joined)).toBe(false)
  })
})
