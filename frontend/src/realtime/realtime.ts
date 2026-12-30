import { useEffect, useEffectEvent, useSyncExternalStore } from 'react'
import { api, apiBase, unwrap } from '@/api/client'
import { ApiError } from '@/api/errors'
import { authState, onSessionClosed } from '@/auth/store'

/** One event of docs/contracts/ws_events.md. */
export interface RealtimeEvent {
  type: string
  payload: Record<string, unknown>
  event_id?: string
  occurred_at?: string
  timestamp?: string
}

const pingEvery = 30_000
const answerWithin = 10_000
const longestWait = 15_000
/** How long the server has to confirm a topic, and how often a refused one is asked for again. */
const topicWait = 2_000
const topicAttempts = 6
/** The server checks the 60-second ticket again on every subscribe, so an older connection cannot add a topic. */
const ticketUsableFor = 45_000
/** A hidden tab gives its connection back: a person may hold only three. */
const hiddenFor = 60_000

type Listener = (event: RealtimeEvent) => void

/**
 * The one WebSocket of this tab, shared by chat, live sessions and
 * notifications. It opens with the first listener and reconnects by itself.
 * Delivery can miss or repeat events, so after `connected` turns true again
 * every screen reads its REST state once more.
 */
class Realtime {
  private socket: WebSocket | null = null
  private readonly listeners = new Set<Listener>()
  private readonly statusListeners = new Set<() => void>()
  private readonly topics = new Map<string, number>()
  private timer: ReturnType<typeof setTimeout> | undefined
  private heartbeat: ReturnType<typeof setInterval> | undefined
  private deadline: ReturnType<typeof setTimeout> | undefined
  private hiddenTimer: ReturnType<typeof setTimeout> | undefined
  private wait = 1_000
  private opening = false
  private ticketAt = 0
  /** Topics the server confirmed on the open connection. It never forgets them. */
  private readonly accepted = new Set<string>()
  private topicTimer: ReturnType<typeof setTimeout> | undefined
  private topicAttempt = 0
  private generation = 0
  connected = false
  /** How many times the connection opened. A change means events may have been missed. */
  connections = 0

  constructor() {
    onSessionClosed(() => this.close())
    document.addEventListener('visibilitychange', () => {
      clearTimeout(this.hiddenTimer)
      if (!document.hidden) this.ensureOpen()
      // A live room holds a topic, and must keep working behind another tab.
      else this.hiddenTimer = setTimeout(() => this.topics.size === 0 && this.close(), hiddenFor)
    })
    window.addEventListener('online', () => {
      this.wait = 1_000
      this.ensureOpen()
    })
  }

  listen(listener: Listener) {
    this.listeners.add(listener)
    this.ensureOpen()
    return () => {
      this.listeners.delete(listener)
      if (this.listeners.size === 0) this.close()
    }
  }

  /** Hears when the connection opens or closes, and when the server accepts a topic. */
  onStatus = (listener: () => void) => {
    this.statusListeners.add(listener)
    return () => void this.statusListeners.delete(listener)
  }

  /** Asks for the events of a topic, such as `session.<id>`, until the returned call. */
  subscribe(topic: string) {
    this.topics.set(topic, (this.topics.get(topic) ?? 0) + 1)
    this.requestTopic(topic)
    this.topicAttempt = 0
    this.awaitTopics()
    return () => {
      const left = (this.topics.get(topic) ?? 1) - 1
      if (left > 0) this.topics.set(topic, left)
      else this.topics.delete(topic)
    }
  }

  /** Whether the events of a topic arrive on the connection that is open now. */
  isAccepted = (topic: string) => this.accepted.has(topic)

  /** Asks at once for the topics the server refused. */
  askAgain() {
    this.topicAttempt = 0
    this.requestRefused()
  }

  /** A refusal does not name its topic, and can pass: a session accepts only people it counts as present. */
  private awaitTopics() {
    clearTimeout(this.topicTimer)
    if (this.topicAttempt >= topicAttempts) return
    this.topicTimer = setTimeout(() => this.requestRefused(), topicWait * 2 ** this.topicAttempt)
  }

  private requestRefused() {
    if (!this.connected) return // `onopen` asks for every topic.
    const refused = [...this.topics.keys()].filter((topic) => !this.accepted.has(topic))
    if (refused.length === 0) return
    this.topicAttempt++
    refused.forEach((topic) => this.requestTopic(topic))
    this.awaitTopics()
  }

  private requestTopic(topic: string) {
    if (this.socket?.readyState !== WebSocket.OPEN) return // `onopen` asks for every topic.
    if (Date.now() - this.ticketAt < ticketUsableFor) {
      this.send({ action: 'subscribe', topic })
      return
    }
    // A session answers a subscribe with its snapshot, so entering again must ask again.
    if (this.accepted.has(topic) && !topic.startsWith('session.')) return
    this.release()
    this.wait = 1_000
    this.ensureOpen()
  }

  /** Sends a command. Returns false when there is no open connection. */
  send(message: object): boolean {
    if (this.socket?.readyState !== WebSocket.OPEN) return false
    this.socket.send(JSON.stringify(message))
    return true
  }

  private ensureOpen() {
    if (this.socket || this.opening || this.listeners.size === 0 || authState().status !== 'open') return
    clearTimeout(this.timer)
    void this.open()
  }

  private async open() {
    const generation = ++this.generation
    this.opening = true
    try {
      const ticketAt = Date.now()
      const { token } = await unwrap(api.POST('/realtime/tickets'))
      if (generation !== this.generation) return
      const scheme = location.protocol === 'https:' ? 'wss' : 'ws'
      const socket = new WebSocket(`${scheme}://${location.host}${apiBase}/ws?token=${encodeURIComponent(token)}`)
      this.socket = socket
      this.ticketAt = ticketAt
      socket.onopen = () => {
        this.wait = 1_000
        for (const topic of this.topics.keys()) this.send({ action: 'subscribe', topic })
        this.connections++
        this.setConnected(true)
        this.awaitTopics()
        this.heartbeat = setInterval(() => this.ping(), pingEvery)
      }
      socket.onmessage = ({ data }) => {
        clearTimeout(this.deadline)
        this.deadline = undefined
        this.deliver(data)
      }
      socket.onclose = () => this.socket === socket && this.drop()
    } catch (error) {
      // 401 already closed the session; asking again cannot help.
      if (generation === this.generation && !(error instanceof ApiError && error.status === 401)) this.retry()
    } finally {
      if (generation === this.generation) this.opening = false
    }
  }

  private ping() {
    this.send({ type: 'ping' })
    // A network that vanishes sends no close.
    this.deadline ??= setTimeout(() => this.drop(), answerWithin)
  }

  private deliver(data: unknown) {
    if (typeof data !== 'string') return
    let event: RealtimeEvent
    try {
      event = JSON.parse(data)
    } catch {
      return
    }
    if (typeof event?.type !== 'string' || event.type === 'pong') return
    if (event.type === 'subscribed') {
      this.accepted.add((event as unknown as { topic: string }).topic)
      this.statusListeners.forEach((listener) => listener())
      return
    }
    event.payload ??= {}
    this.listeners.forEach((listener) => listener(event))
  }

  private drop() {
    this.topicAttempt = 0
    this.release()
    this.retry()
  }

  private retry() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.ensureOpen(), this.wait)
    this.wait = Math.min(this.wait * 2, longestWait)
  }

  private release() {
    clearInterval(this.heartbeat)
    clearTimeout(this.deadline)
    clearTimeout(this.topicTimer)
    this.deadline = undefined
    this.accepted.clear()
    const socket = this.socket
    this.socket = null
    socket?.close()
    this.setConnected(false)
  }

  private close() {
    this.generation++
    this.opening = false
    clearTimeout(this.timer)
    this.release()
  }

  private setConnected(connected: boolean) {
    if (this.connected === connected) return
    this.connected = connected
    this.statusListeners.forEach((listener) => listener())
  }
}

export const realtime = new Realtime()

/** Calls `handle` for every event while the component is shown. */
export function useRealtimeEvents(handle: Listener) {
  const onEvent = useEffectEvent(handle)
  useEffect(() => realtime.listen((event) => onEvent(event)), [])
}

/** Whether the shared connection is open. */
export const useRealtimeConnected = () => useSyncExternalStore(realtime.onStatus, () => realtime.connected)

/** Calls `reload` each time the connection comes back, because events may have been missed meanwhile. */
export function useRealtimeReconnected(reload: () => void) {
  const onReconnect = useEffectEvent(reload)
  useEffect(() => {
    let seen = realtime.connections
    return realtime.onStatus(() => {
      if (!realtime.connected || realtime.connections === seen) return
      const isFirst = seen === 0
      seen = realtime.connections
      if (!isFirst) onReconnect()
    })
  }, [])
}
