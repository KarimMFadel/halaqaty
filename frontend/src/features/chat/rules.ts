import type { CircleRole } from '@/features/circles/useCircle'
import type { Message } from './history'

/** Contract limit of a text message, in characters. */
export const maxTextLength = 4000
const ownDeleteWindow = 10 * 60_000

interface Viewer {
  myId: string
  /** The person's role in the circle. A private chat has none. */
  role?: CircleRole
  readOnly: boolean
}

/** One's own message for ten minutes; any message of the circle for its teacher. The server has the last word. */
export function canDelete(message: Message, { myId, role, readOnly }: Viewer, now = Date.now()) {
  if (readOnly || message.deleted_at) return false
  if (role === 'teacher') return true
  return message.sender_id === myId && now <= Date.parse(message.sent_at) + ownDeleteWindow
}

/** Teachers and supervisors pin in an active circle (FR-027). */
export const canPin = (message: Message, { role, readOnly }: Viewer) =>
  !readOnly && !message.deleted_at && (role === 'teacher' || role === 'supervisor')

export const canReply = (message: Message, { readOnly }: Viewer) => !readOnly && !message.deleted_at

/** The length the server counts: characters, not UTF-16 units. */
export const textLength = (text: string) => [...text.trim()].length
export const isSendable = (text: string) => textLength(text) > 0 && textLength(text) <= maxTextLength
