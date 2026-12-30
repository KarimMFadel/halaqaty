import { afterEach, beforeEach, expect, it, vi } from 'vitest'

vi.mock('@/api/client', () => ({
  apiBase: '/api/v1',
  api: { POST: () => Promise.resolve() },
  unwrap: () => Promise.resolve({ token: 'ticket' }),
}))
vi.mock('@/auth/store', () => ({ authState: () => ({ status: 'open' }), onSessionClosed: () => () => {} }))

class FakeSocket {
  static readonly OPEN = 1
  static all: FakeSocket[] = []
  static isRefusing = false
  readyState = 1
  sent: { type?: string; action?: string; topic?: string }[] = []
  onopen = () => {}
  onmessage: (event: { data: string }) => void = () => {}
  onclose = () => {}
  constructor() {
    FakeSocket.all.push(this)
    queueMicrotask(() => this.onopen())
  }
  send(text: string) {
    const message = JSON.parse(text)
    this.sent.push(message)
    if (message.type === 'ping') queueMicrotask(() => this.onmessage({ data: JSON.stringify({ type: 'pong' }) }))
    if (message.action === 'subscribe' && FakeSocket.isRefusing) this.onmessage({ data: JSON.stringify({ type: 'error', payload: { message: 'topic unauthorized' } }) })
    else if (message.action === 'subscribe') this.onmessage({ data: JSON.stringify({ type: 'subscribed', topic: message.topic }) })
  }
  close() { this.readyState = 3 }
  get topics() { return this.sent.filter((message) => message.action === 'subscribe').map((message) => message.topic) }
}

let realtime: typeof import('./realtime').realtime
const flush = () => vi.advanceTimersByTimeAsync(0)

beforeEach(async () => {
  vi.useFakeTimers()
  vi.stubGlobal('WebSocket', FakeSocket)
  vi.resetModules()
  FakeSocket.all = []
  FakeSocket.isRefusing = false
  realtime = (await import('./realtime')).realtime
  realtime.listen(() => {})
  await flush()
})
afterEach(() => {
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

it('subscribes on the open connection while its ticket is fresh', async () => {
  realtime.subscribe('circle.a')
  await flush()
  expect(FakeSocket.all).toHaveLength(1)
  expect(FakeSocket.all[0]!.topics).toEqual(['circle.a'])
})

it('opens a new connection for a new topic once the ticket is old, and keeps the other topics', async () => {
  realtime.subscribe('circle.a')
  vi.setSystemTime(Date.now() + 50_000)
  realtime.subscribe('session.b')
  await flush()
  expect(FakeSocket.all).toHaveLength(2)
  expect(FakeSocket.all[1]!.topics).toEqual(['circle.a', 'session.b'])
})

it('does not reconnect for a circle the old connection already follows', async () => {
  realtime.subscribe('circle.a')()
  vi.setSystemTime(Date.now() + 50_000)
  realtime.subscribe('circle.a')
  await flush()
  expect(FakeSocket.all).toHaveLength(1)
})

it('asks again for a refused topic, but not for ever', async () => {
  FakeSocket.isRefusing = true
  const heard = vi.fn()
  realtime.onStatus(heard)
  realtime.subscribe('session.a')
  await vi.advanceTimersByTimeAsync(2_100)
  expect(realtime.isAccepted('session.a')).toBe(false)
  FakeSocket.isRefusing = false
  await vi.advanceTimersByTimeAsync(4_100)
  expect(realtime.isAccepted('session.a')).toBe(true)
  expect(heard).toHaveBeenCalled()

  FakeSocket.isRefusing = true
  realtime.subscribe('session.b')
  await vi.advanceTimersByTimeAsync(600_000)
  expect(FakeSocket.all.flatMap((socket) => socket.topics).filter((topic) => topic === 'session.b').length).toBeLessThan(12)
})
