import type { Schema } from '@/api/client'
import type { RealtimeEvent } from '@/realtime/realtime'
import type { Conversation } from './conversation'

export type Message = Schema<'Message'>

/** The loaded part of a conversation, newest message first. */
export interface History {
  messages: Message[]
  hasMore: boolean
  /** The message before which the next older page starts. */
  nextBefore: string | null
}

/**
 * Orders messages as the server does: by time, then by ID. The server writes
 * UTC and drops trailing zeros of the fraction, so plain text does not sort.
 */
function orderKey({ sent_at: sentAt, id }: Message) {
  const fraction = /\.(\d+)/.exec(sentAt)?.[1] ?? ''
  return `${sentAt.slice(0, 19)}.${fraction.padEnd(9, '0')}/${id}`
}

/** Joins two lists by ID. The incoming copy of a message wins. */
export function mergeMessages(existing: Message[], incoming: Message[]): Message[] {
  const byId = new Map([...existing, ...incoming].map((message) => [message.id, message]))
  return [...byId.values()]
    .map((message) => ({ message, key: orderKey(message) }))
    .sort((a, b) => (a.key < b.key ? 1 : a.key > b.key ? -1 : 0))
    .map(({ message }) => message)
}

/**
 * Joins the newest page to the loaded history. A loaded message missing from
 * the stretch the page covers was deleted. When the page does not reach the
 * loaded history, messages between them are unknown, so only the page stays.
 * A page with nothing before it is the whole conversation.
 */
export function reconcile(loaded: History | undefined, page: History): History {
  const oldest = page.messages.at(-1)
  if (!loaded || !oldest || !page.hasMore) return page
  const isPaged = new Set(page.messages.map(({ id }) => id))
  const oldestKey = orderKey(oldest)
  const older = loaded.messages.filter((message) => orderKey(message) < oldestKey)
  if (older.length === 0 || !loaded.messages.some(({ id }) => isPaged.has(id))) return page
  return { ...loaded, messages: [...page.messages, ...older] }
}

export const appendOlder = (loaded: History, page: History): History => ({ ...page, messages: mergeMessages(loaded.messages, page.messages) })

/** Adds a message the server accepted or announced. */
export function addMessage(history: History, message: Message): History {
  const known = history.messages.find(({ id }) => id === message.id)
  // A late echo never brings deleted text back.
  if (known?.deleted_at) return history
  return { ...history, messages: mergeMessages(history.messages, [known ? keepKnown(known, message) : message]) }
}

/** A live event has no name, reply, media or receipts (SR-006), so what history gave stays. */
function keepKnown(known: Message, live: Message): Message {
  const given = Object.fromEntries(Object.entries(live).filter(([, value]) => value != null && value !== ''))
  return {
    ...known,
    ...given,
    delivery_status: known.delivery_status === 'read' ? 'read' : live.delivery_status,
    read_receipts: live.read_receipts ?? known.read_receipts,
  }
}

/** Removes the content of a message, and the quotes of it in its replies. */
export function removeContent(history: History, messageId: string, deletedAt: string): History {
  return {
    ...history,
    messages: history.messages.map((message) => {
      if (message.id === messageId) {
        const { id, sender_id, sender_name, circle_id, message_type, sent_at, delivery_status } = message
        return { id, sender_id, sender_name, circle_id, message_type, sent_at, delivery_status, deleted_at: message.deleted_at ?? deletedAt }
      }
      if (message.reply_to_id !== messageId) return message
      return { ...message, reply_preview: { ...message.reply_preview, preview: '', deleted: true } }
    }),
  }
}

/** A blocked person's messages leave every loaded page, and so do the quotes of them, as the server shows it. */
export function withoutSender(history: History, senderId: string): History {
  const removed = new Set(history.messages.filter(({ sender_id }) => sender_id === senderId).map(({ id }) => id))
  return {
    ...history,
    messages: history.messages
      .filter(({ id }) => !removed.has(id))
      .map((message) => (message.reply_to_id && removed.has(message.reply_to_id) ? { ...message, reply_preview: null } : message)),
  }
}

/** Shows as pinned exactly the messages of the pinned list. */
export function withPins(history: History, pinned: Message[]): History {
  const pinnedAt = new Map(pinned.map(({ id, pinned_at }) => [id, pinned_at]))
  if (history.messages.every(({ id, pinned_at }) => Boolean(pinned_at) === pinnedAt.has(id))) return history
  return { ...history, messages: history.messages.map((message) => ({ ...message, pinned_at: pinnedAt.get(message.id) ?? null })) }
}

export const markPinned = (history: History, messageId: string, pinnedAt: string | null): History => ({
  ...history,
  messages: history.messages.map((message) => (message.id === messageId ? { ...message, pinned_at: pinnedAt } : message)),
})

interface ReadFact { message_id: string; message_ids?: string[]; reader_id: string | null; read_at: string }

function addReceipts(history: History, { message_id, message_ids = [message_id], reader_id, read_at }: ReadFact): History {
  const ids = new Set(message_ids)
  return {
    ...history,
    messages: history.messages.map((message) => {
      if (!ids.has(message.id)) return message
      const receipts = message.read_receipts ?? []
      const isKnown = reader_id !== null && receipts.some((receipt) => receipt.reader_id === reader_id)
      return { ...message, delivery_status: 'read' as const, read_receipts: isKnown ? receipts : [...receipts, { reader_id, read_at }] }
    }),
  }
}

type LiveMessage = Message & { dm_peer_id?: string | null }

/** Whether a live message belongs to this conversation. */
export function isMessageOf(conversation: Conversation, live: LiveMessage, myId: string) {
  if (conversation.kind === 'circle') return live.circle_id === conversation.id
  if (live.circle_id) return false
  return live.sender_id === conversation.id || (live.sender_id === myId && live.dm_peer_id === conversation.id)
}

export const liveMessage = (event: RealtimeEvent) => event.payload as unknown as LiveMessage

/** The history after one live event. Events of other conversations change nothing. */
export function applyEvent(history: History, event: RealtimeEvent, conversation: Conversation, myId: string): History {
  switch (event.type) {
    case 'chat.message':
      return isMessageOf(conversation, liveMessage(event), myId) ? addMessage(history, liveMessage(event)) : history
    case 'chat.message_deleted': {
      const { message_id, deleted_at } = event.payload as { message_id: string; deleted_at: string }
      return removeContent(history, message_id, deleted_at)
    }
    case 'chat.message_read':
      return addReceipts(history, event.payload as unknown as ReadFact)
    default:
      return history
  }
}
