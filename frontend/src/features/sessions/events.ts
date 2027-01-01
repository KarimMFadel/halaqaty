import type { Schema } from '@/api/client'
import type { RealtimeEvent } from '@/realtime/realtime'

export type Participant = Schema<'SessionParticipant'>
export type QueueState = Schema<'QueueState'>
export type QueueEntry = Schema<'QueueEntry'>

/** What a live session does with an event of docs/contracts/ws_events.md. */
export type SessionEvent =
  | { kind: 'snapshot'; isLocked: boolean; participants: Participant[] }
  | { kind: 'joined'; userId: string; name: string | null; role: Participant['role'] }
  | { kind: 'left'; userId: string }
  | { kind: 'hand'; userId: string; raisedAt: string | null }
  | { kind: 'lock'; isLocked: boolean }
  | { kind: 'speak'; id: string; role: Participant['role'] }
  | { kind: 'ended' }
  | { kind: 'queue'; id: string; change: QueueChange }

export type QueueChange =
  /** The round itself. */
  | { type: 'state'; queue: QueueState }
  /** Something about a round at this version; the round is read again. */
  | { type: 'version'; roundId: string | null; version: number }
  /** Something the shown round's version does not tell. */
  | { type: 'reload' }

type Payload = Record<string, unknown>
const text = (value: unknown) => (typeof value === 'string' && value !== '' ? value : null)

/** Reads an event of one session, or null when it is not for it or says nothing it can use. */
export function decodeSessionEvent(event: RealtimeEvent, sessionId: string): SessionEvent | null {
  const { type, payload } = event
  if (sessionOf(payload) !== sessionId) return null
  if (type.startsWith('queue.')) return decodeQueue(event)
  const userId = text(payload.user_id)
  switch (type) {
    case 'session.snapshot':
      if (!Array.isArray(payload.participants)) return null
      return {
        kind: 'snapshot',
        isLocked: (payload.session as Payload).is_locked === true,
        participants: payload.participants as Participant[],
      }
    case 'session.participant_joined':
      return userId ? { kind: 'joined', userId, name: text(payload.display_name), role: roleOf(payload.role) } : null
    case 'session.participant_left':
    case 'session.participant_removed':
      return userId ? { kind: 'left', userId } : null
    case 'session.hand_raised':
    case 'session.hand_lowered': {
      const person = text(payload.participant_id)
      const now = event.occurred_at ?? event.timestamp ?? new Date().toISOString()
      return person ? { kind: 'hand', userId: person, raisedAt: type === 'session.hand_raised' ? now : null } : null
    }
    case 'session.lock_changed':
      return { kind: 'lock', isLocked: payload.locked === true }
    case 'session.speak_requested':
      return event.event_id ? { kind: 'speak', id: event.event_id, role: roleOf(payload.requested_by_role) } : null
    case 'session.ended':
      return { kind: 'ended' }
    default:
      return null
  }
}

function sessionOf(payload: Payload) {
  return payload.session_id ?? (payload.session as Payload | undefined)?.id
}

/** A role this version does not know is kept, and shown as unknown. */
const roleOf = (value: unknown) => (text(value) ?? 'student') as Participant['role']

function decodeQueue({ type, event_id, payload }: RealtimeEvent): SessionEvent | null {
  // Without an id a repeated delivery could not be told apart.
  if (!event_id) return null
  return { kind: 'queue', id: event_id, change: queueChange(type, payload) }
}

function queueChange(type: string, payload: Payload): QueueChange {
  // A prepared round has its own version, and a policy change has none of a round.
  if (type === 'queue.round_prepared' || type === 'queue.policy_changed') return { type: 'reload' }
  if (type === 'queue.state') {
    const queue = queueOf(payload)
    return queue ? { type: 'state', queue } : { type: 'reload' }
  }
  if (typeof payload.version !== 'number') return { type: 'reload' }
  return { type: 'version', roundId: text(payload.round_id), version: payload.version }
}

/** The event names an entry `queue_entry_id`; the REST state names it `id`. */
function queueOf(payload: Payload): QueueState | null {
  const { round_id, version, policy, entries, preorder } = payload
  if (!text(round_id) || typeof version !== 'number' || !policy || !Array.isArray(entries)) return null
  return {
    ...(payload as QueueState),
    preorder: Array.isArray(preorder) ? preorder : [],
    entries: entries.map(({ queue_entry_id, ...entry }: Payload) => ({ ...entry, id: queue_entry_id ?? entry.id }) as QueueEntry),
  }
}
