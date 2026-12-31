import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react'
import { onSessionClosed, useUser } from '@/auth/store'
import { realtime, useRealtimeEvents, type RealtimeEvent } from '@/realtime/realtime'
import { conversationKey, historyKey, historyQuery, isAccessLost, listMessages, markRead, type Conversation } from './conversation'
import { appendOlder, applyEvent, isMessageOf, liveMessage, removeContent, type History, type Message } from './history'
import { resumeSending } from './outbox'

/** Live messages carry no quote, file name or media link, so the newest page is read shortly after them. */
const reloadAfter = 1_500

const subscribeVisibility = (listener: () => void) => {
  document.addEventListener('visibilitychange', listener)
  return () => document.removeEventListener('visibilitychange', listener)
}
/** Whether the person can see this browser tab. */
export const usePageVisible = () => useSyncExternalStore(subscribeVisibility, () => !document.hidden)

/** The history of one conversation, kept current by live events while it is open. */
export function useHistory(conversation: Conversation) {
  const { id: myId } = useUser()
  const { kind, id } = conversation
  const client = useQueryClient()
  const isVisible = usePageVisible()
  const history = useQuery(historyQuery(conversation, myId))
  const reloadTimer = useRef<ReturnType<typeof setTimeout>>(undefined)

  // A hidden tab lets go of the topic, so the shared connection may close.
  useEffect(() => (kind === 'circle' && isVisible ? realtime.subscribe(`circle.${id}`) : undefined), [kind, id, isVisible])

  // Each new connection may have missed events, the first one included: the
  // page may have been read before it opened.
  useEffect(() => {
    let seen = realtime.connections
    const stop = realtime.onStatus(() => {
      if (!realtime.connected || realtime.connections === seen) return
      seen = realtime.connections
      void client.invalidateQueries({ queryKey: conversationKey({ kind, id }) })
      resumeSending(myId, { kind, id })
    })
    return stop
  }, [client, kind, id, myId])

  useEffect(() => resumeSending(myId, { kind, id }), [kind, id, myId])
  useEffect(() => () => clearTimeout(reloadTimer.current), [kind, id])

  useRealtimeEvents((event) => {
    if (!event.type.startsWith('chat.') || event.type === 'chat.typing') return
    client.setQueryData<History>(historyKey(conversation), (shown) => shown && applyEvent(shown, event, conversation, myId))
    if (event.type === 'chat.message_deleted') void client.invalidateQueries({ queryKey: [...conversationKey(conversation), 'pinned'] })
    if (!needsReload(event, conversation, myId, client.getQueryData(historyKey(conversation)))) return
    clearTimeout(reloadTimer.current)
    reloadTimer.current = setTimeout(() => void client.invalidateQueries({ queryKey: historyKey(conversation) }), reloadAfter)
  })

  const older = useMutation({
    mutationFn: (before: string) => listMessages(conversation, before),
    onSuccess: (page) => client.setQueryData<History>(historyKey(conversation), (shown) => shown && appendOlder(shown, page)),
    onError: (error) => isAccessLost(error) && client.invalidateQueries({ queryKey: historyKey(conversation) }),
  })
  const cursor = history.data?.hasMore ? history.data.nextBefore : null

  return {
    ...history,
    hasOlder: cursor !== null,
    loadOlder: () => cursor !== null && !older.isPending && older.mutate(cursor),
    isLoadingOlder: older.isPending,
    olderFailed: older.isError,
    /** Shows a deletion this person just made, without waiting for its event. */
    showDeleted: (messageId: string) =>
      client.setQueryData<History>(historyKey(conversation), (shown) => shown && removeContent(shown, messageId, new Date().toISOString())),
  }
}

/** Whether history knows more about this event than the event itself says. */
function needsReload(event: RealtimeEvent, conversation: Conversation, myId: string, shown: History | undefined) {
  if (event.type === 'chat.message') return isMessageOf(conversation, liveMessage(event), myId)
  if (event.type === 'chat.message_deleted') return false
  // A read mark can overtake the answer to the send it belongs to.
  if (event.type === 'chat.message_read') return !shown?.messages.some(({ id }) => id === event.payload.message_id)
  return true
}

const readBatch = 100
/** What this person marked since the page opened, so no mark is sent twice. */
const marked = new Set<string>()
onSessionClosed(() => marked.clear())

/** Marks the loaded messages of others as read while the person can see them. An archived circle takes no marks. */
export function useReadMarks(conversation: Conversation, messages: Message[] | undefined, isShown: boolean) {
  const { id: myId } = useUser()
  const { kind, id } = conversation
  useEffect(() => {
    if (!isShown || !messages) return
    const fresh = messages.filter((message) => message.sender_id !== myId && !message.deleted_at && !marked.has(message.id)).map((message) => message.id)
    fresh.forEach((messageId) => marked.add(messageId))
    for (let start = 0; start < fresh.length; start += readBatch) {
      const batch = fresh.slice(start, start + readBatch)
      // A failed mark must not disturb the chat. It is sent again when the history next changes.
      markRead({ kind, id }, batch).catch(() => batch.forEach((messageId) => marked.delete(messageId)))
    }
  }, [kind, id, messages, isShown, myId])
}

/** How many others are writing now. A signal ends by itself, because its stop event can be lost. */
export function useTypingCount(conversation: Conversation) {
  const { id: myId } = useUser()
  const [writers, setWriters] = useState<ReadonlyMap<string, number>>(new Map())

  useRealtimeEvents(({ type, payload }) => {
    const isStop = type === 'chat.message' ? payload.sender_id : null
    if (type !== 'chat.typing' && !isStop) return
    const userId = String(isStop ?? payload.user_id)
    const isHere = conversation.kind === 'circle' ? payload.circle_id === conversation.id : !payload.circle_id && userId === conversation.id
    if (!isHere || userId === myId) return
    setWriters((shown) => {
      const next = new Map(shown)
      if (!isStop && payload.is_typing) next.set(userId, Date.now() + typingShownFor)
      else next.delete(userId)
      return next
    })
  })

  useEffect(() => {
    if (writers.size === 0) return
    const next = Math.min(...writers.values())
    const timer = setTimeout(() => setWriters((shown) => new Map([...shown].filter(([, until]) => until > Date.now()))), Math.max(next - Date.now(), 0) + 20)
    return () => clearTimeout(timer)
  }, [writers])
  return writers.size
}
/** The contract's five seconds, counted here because this device's clock can be wrong. */
const typingShownFor = 5_000

/** Texts being written, by conversation, kept while the person looks at other pages. */
const drafts = new Map<string, string>()
onSessionClosed(() => drafts.clear())

export function useDraft(conversation: Conversation) {
  const key = useMemo(() => conversationKey(conversation).join('/'), [conversation])
  const [text, setText] = useState(() => drafts.get(key) ?? '')
  return [text, (next: string) => {
    if (next) drafts.set(key, next)
    else drafts.delete(key)
    setText(next)
  }] as const
}
