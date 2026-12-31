import { queryOptions } from '@tanstack/react-query'
import { api, unwrap, type Schema } from '@/api/client'
import { ApiError } from '@/api/errors'
import { realtime, type RealtimeEvent } from '@/realtime/realtime'
import { addMessage, applyEvent, reconcile, withPins, type History, type Message } from './history'

/** The group chat of a circle, or the private chat with one person. */
export type Conversation = { kind: 'circle' | 'direct'; id: string }

export const conversationKey = ({ kind, id }: Conversation) => ['chat', kind, id] as const
export const historyKey = (conversation: Conversation) => [...conversationKey(conversation), 'history'] as const
export const pinnedKey = (circleId: string) => ['chat', 'circle', circleId, 'pinned'] as const

export const newKey = (): string => crypto.randomUUID()
const idempotent = (key = newKey()) => ({ 'Idempotency-Key': key })

export async function listMessages({ kind, id }: Conversation, before?: string): Promise<History> {
  const query = { before }
  const page = await unwrap(
    kind === 'circle'
      ? api.GET('/circles/{circleId}/messages', { params: { path: { circleId: id }, query } })
      : api.GET('/dm/{userId}', { params: { path: { userId: id }, query } }),
  )
  return { messages: page.data, hasMore: page.has_more, nextBefore: page.next_before ?? null }
}

/**
 * The history on screen. Every load reads the newest page and joins it to what
 * is shown. The page can be older than what arrives while it is on the way, so
 * messages and events of that moment are applied to it again.
 */
export const historyQuery = (conversation: Conversation, myId: string) =>
  queryOptions({
    queryKey: historyKey(conversation),
    // A closed chat hears nothing, and other reads write here too, so its age says nothing about what it missed.
    refetchOnMount: 'always',
    queryFn: async ({ client }) => {
      const shown = () => client.getQueryData<History>(historyKey(conversation))
      const before = shown()
      const events: RealtimeEvent[] = []
      const stop = realtime.listen((event) => events.push(event))
      try {
        const page = await listMessages(conversation)
        const isOld = new Set(before?.messages.map(({ id }) => id))
        const added = before ? (shown()?.messages.filter(({ id }) => !isOld.has(id)) ?? []) : []
        const joined = added.reduce(addMessage, reconcile(before, page))
        return events.reduce((history, event) => applyEvent(history, event, conversation, myId), joined)
      } finally {
        stop()
      }
    },
  })

/** Sends one message. The same `key` never makes a second message. */
export async function postMessage({ kind, id }: Conversation, body: Schema<'SendMessageRequest'>, key: string): Promise<Message> {
  const header = idempotent(key)
  return unwrap(
    kind === 'circle'
      ? api.POST('/circles/{circleId}/messages', { params: { path: { circleId: id }, header }, body })
      : api.POST('/dm/{userId}', { params: { path: { userId: id }, header }, body }),
  )
}

export async function deleteMessage({ kind, id }: Conversation, messageId: string) {
  const header = idempotent()
  await unwrap(
    kind === 'circle'
      ? api.DELETE('/circles/{circleId}/messages/{messageId}', { params: { path: { circleId: id, messageId }, header } })
      : api.DELETE('/dm/{userId}/messages/{messageId}', { params: { path: { userId: id, messageId }, header } }),
  )
}

export async function markRead({ kind, id }: Conversation, messageIds: string[]) {
  const header = idempotent()
  const body = { message_ids: messageIds }
  await unwrap(
    kind === 'circle'
      ? api.POST('/circles/{circleId}/messages/read', { params: { path: { circleId: id }, header }, body })
      : api.POST('/dm/{userId}/messages/read', { params: { path: { userId: id }, header }, body }),
  )
}

export async function setPinned(circleId: string, messageId: string, pinned: boolean) {
  const options = { params: { path: { circleId, messageId }, header: idempotent() } }
  if (pinned) await unwrap(api.POST('/circles/{circleId}/messages/{messageId}/pin', options))
  else await unwrap(api.DELETE('/circles/{circleId}/messages/{messageId}/pin', options))
}

export const pinnedQuery = (circleId: string) =>
  queryOptions({
    queryKey: pinnedKey(circleId),
    queryFn: async ({ client }) => {
      const { data } = await unwrap(api.GET('/circles/{circleId}/messages/pinned', { params: { path: { circleId } } }))
      // The marks on the messages follow the same list.
      client.setQueryData<History>(historyKey({ kind: 'circle', id: circleId }), (history) => history && withPins(history, data))
      return data
    },
  })

/** Tells the others that this person writes. Best effort: nothing waits for it. */
export const sendTyping = ({ kind, id }: Conversation, isTyping: boolean) =>
  realtime.send({
    type: 'cmd.chat.typing',
    request_id: newKey(),
    payload: { circle_id: kind === 'circle' ? id : null, dm_peer_id: kind === 'direct' ? id : null, is_typing: isTyping },
  })

/** The person may no longer read this conversation. Trying again cannot help. */
export const isAccessLost = (error: unknown) => error instanceof ApiError && [401, 403, 404].includes(error.status)
export const isConflict = (error: unknown) => error instanceof ApiError && error.status === 409
/** The connection or the server failed, or there were too many requests: the same request may work later. */
export const isRetryable = (error: unknown) =>
  !(error instanceof ApiError) || error.status === 0 || error.status === 429 || error.status >= 500
