import { useMemo, useSyncExternalStore } from 'react'
import { queryClient } from '@/app/queryClient'
import { onSessionClosed, privateStoragePrefix } from '@/auth/store'
import { addMessage, type History } from './history'
import { conversationKey, historyKey, isAccessLost, isRetryable, newKey, postMessage, type Conversation } from './conversation'

/** The quoted message of a reply, as shown until the server sends its own quote. */
export interface Quote { id: string; senderName: string; preview: string }

/** A text the server has not accepted yet. It survives a reload of the page. */
export interface Outgoing {
  /** Also the idempotency key: every retry uses it, so the server keeps one message. */
  key: string
  conversation: Conversation
  content: string
  quote?: Quote
  createdAt: string
  phase: 'waiting' | 'sending' | 'failed'
  /** The server refused the text itself; the same text cannot succeed. */
  refused?: boolean
}

const retryDelays = [1_000, 2_000, 4_000]
const storagePrefix = `${privateStoragePrefix}chat:`

let ownerId: string | null = null
let items: readonly Outgoing[] = []
const listeners = new Set<() => void>()
/** One text after the other in each conversation, so they arrive in the order written. */
const lines = new Map<string, Promise<void>>()
const delivering = new Set<string>()

const lineOf = (conversation: Conversation) => conversationKey(conversation).join('/')
const storageKey = (key: string) => `${storagePrefix}${ownerId}:${key}`
const find = (key: string) => items.find((item) => item.key === key)

function show(next: readonly Outgoing[]) {
  items = next
  listeners.forEach((listener) => listener())
}

function save(item: Outgoing) {
  show(find(item.key) ? items.map((old) => (old.key === item.key ? item : old)) : [...items, item])
  try {
    localStorage.setItem(storageKey(item.key), JSON.stringify(item))
  } catch {
    // A full or closed storage only means the text does not survive a reload.
  }
}

function drop(key: string) {
  localStorage.removeItem(storageKey(key))
  show(items.filter((item) => item.key !== key))
}

function readStored(userId: string): Outgoing[] {
  const prefix = `${storagePrefix}${userId}:`
  return Object.keys(localStorage)
    .filter((name) => name.startsWith(prefix))
    .flatMap((name) => {
      try {
        const item = JSON.parse(localStorage.getItem(name) ?? '') as Outgoing
        return [{ ...item, phase: item.refused ? ('failed' as const) : ('waiting' as const) }]
      } catch {
        localStorage.removeItem(name)
        return []
      }
    })
    .sort((a, b) => a.createdAt.localeCompare(b.createdAt))
}

// Texts of one person are never shown to, or sent as, the next one.
onSessionClosed(() => {
  ownerId = null
  lines.clear()
  show([])
})

// Another tab sent, changed or discarded a text: this one must not send it as well.
window.addEventListener('storage', ({ key, newValue }) => {
  if (newValue === null) show(items.filter((item) => storageKey(item.key) !== key))
})

const wait = (ms: number) => new Promise<void>((done) => setTimeout(done, ms))

/** Sends one text, trying again up to three times (FR-008). It stops when the text is discarded or the session closes. */
async function deliver(key: string) {
  for (const delay of [...retryDelays, null]) {
    const item = find(key)
    if (!item) return
    save({ ...item, phase: 'sending', refused: undefined })
    try {
      const body = { message_type: 'text' as const, content: item.content, ...(item.quote && { reply_to_id: item.quote.id }) }
      const message = await postMessage(item.conversation, body, key)
      if (!find(key)) return
      queryClient.setQueryData<History>(historyKey(item.conversation), (history) => history && addMessage(history, message))
      drop(key)
      return
    } catch (error) {
      if (!find(key)) return
      if (!isRetryable(error)) {
        save({ ...item, phase: 'failed', refused: true })
        if (isAccessLost(error)) void queryClient.invalidateQueries({ queryKey: historyKey(item.conversation) })
        return
      }
      save({ ...item, phase: delay === null ? 'failed' : 'waiting' })
      if (delay !== null) await wait(delay)
    }
  }
}

function enqueue({ key, conversation }: Outgoing) {
  if (delivering.has(key)) return
  delivering.add(key)
  const line = lineOf(conversation)
  const turn = (lines.get(line) ?? Promise.resolve()).then(() => deliver(key)).finally(() => delivering.delete(key))
  lines.set(line, turn)
}

export function sendText(conversation: Conversation, content: string, quote?: Quote) {
  const item: Outgoing = { key: newKey(), conversation, content: content.trim(), quote, createdAt: new Date().toISOString(), phase: 'waiting' }
  save(item)
  enqueue(item)
}

export function retrySend(key: string) {
  const item = find(key)
  if (item) enqueue(item)
}

/**
 * A changed text is a new message with a new key (FR-007). An unchanged one may have arrived already, so it keeps its key.
 * A refusal may come from a deleted quoted message, so its quote goes.
 */
export function editAndSend(key: string, content: string) {
  const item = find(key)
  if (!item) return
  if (!item.refused && content.trim() === item.content) return retrySend(key)
  drop(key)
  sendText(item.conversation, content, item.refused ? undefined : item.quote)
}

export const discardSend = drop

/** Loads what this person left unsent and sends it again. Refused texts wait for an edit. */
export function resumeSending(userId: string, conversation: Conversation) {
  if (ownerId !== userId) {
    ownerId = userId
    show(readStored(userId))
  }
  items.filter((item) => lineOf(item.conversation) === lineOf(conversation) && !item.refused).forEach(enqueue)
}

const subscribe = (listener: () => void) => {
  listeners.add(listener)
  return () => void listeners.delete(listener)
}

/** The unsent texts of one conversation, oldest first. */
export function useOutgoing(conversation: Conversation) {
  const all = useSyncExternalStore(subscribe, () => items)
  const line = lineOf(conversation)
  return useMemo(() => all.filter((item) => lineOf(item.conversation) === line), [all, line])
}
