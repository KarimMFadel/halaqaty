import { act, renderHook } from '@testing-library/react'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { ApiError } from '@/api/errors'

const post = vi.hoisted(() => vi.fn())
const closers = vi.hoisted(() => [] as (() => void)[])
vi.mock('./conversation', async (original) => ({ ...(await original<object>()), postMessage: post }))
vi.mock('@/auth/store', () => ({ privateStoragePrefix: 'private:', onSessionClosed: (listener: () => void) => closers.push(listener), useUser: () => ({ id: 'me' }) }))

const { discardSend, editAndSend, resumeSending, retrySend, sendText, useOutgoing } = await import('./outbox')
const chat = { kind: 'circle', id: 'c1' } as const
// The auth store deletes the private storage before it tells the listeners.
const closeSession = () => act(() => {
  localStorage.clear()
  closers.forEach((close) => close())
})
const outgoing = () => renderHook(() => useOutgoing(chat)).result.current
const later = (ms: number) => act(() => vi.advanceTimersByTimeAsync(ms))
const sentKeys = () => post.mock.calls.map((call) => call[2] as string)

beforeEach(() => {
  vi.useFakeTimers()
  post.mockReset()
  resumeSending('me', chat)
})
afterEach(() => {
  closeSession()
  vi.useRealTimers()
})

it('sends again after a lost connection with the same key', async () => {
  post.mockRejectedValueOnce(new ApiError(0, null)).mockResolvedValueOnce({ id: 'm' })
  sendText(chat, 'salam')
  await later(1_100)
  expect(new Set(sentKeys()).size).toBe(1)
  expect(post).toHaveBeenCalledTimes(2)
  expect(outgoing()).toEqual([])
})

it('gives up after three retries and keeps the text for the person', async () => {
  post.mockRejectedValue(new ApiError(503, null))
  sendText(chat, 'salam')
  await later(20_000)
  expect(post).toHaveBeenCalledTimes(4)
  expect(outgoing()).toMatchObject([{ content: 'salam', phase: 'failed' }])
})

it('does not repeat a refused text by itself, and gives a changed text a new key', async () => {
  post.mockRejectedValueOnce(new ApiError(422, null)).mockResolvedValue({ id: 'm' })
  sendText(chat, 'bad')
  await later(20_000)
  expect(post).toHaveBeenCalledTimes(1)
  resumeSending('me', chat)
  await later(0)
  expect(post).toHaveBeenCalledTimes(1)
  editAndSend(outgoing()[0]!.key, 'good')
  await later(0)
  expect(post.mock.calls[1]?.[1]).toMatchObject({ content: 'good' })
  expect(sentKeys()[1]).not.toBe(sentKeys()[0])
})

it('keeps the key of a failed text that is saved unchanged', async () => {
  post.mockRejectedValue(new ApiError(503, null))
  sendText(chat, 'salam')
  await later(20_000)
  editAndSend(outgoing()[0]!.key, 'salam ')
  await later(0)
  expect(post).toHaveBeenCalledTimes(5)
  expect(new Set(sentKeys()).size).toBe(1)
})

it('keeps the order of texts', async () => {
  post.mockRejectedValueOnce(new ApiError(0, null)).mockResolvedValue({ id: 'm' })
  sendText(chat, 'first')
  sendText(chat, 'second')
  await later(2_000)
  expect(post.mock.calls.map((call) => (call[1] as { content: string }).content)).toEqual(['first', 'first', 'second'])
})

it('keeps the quoted message on a retry', async () => {
  post.mockRejectedValue(new ApiError(503, null))
  sendText(chat, 'reply', { id: 'q', senderName: 'Bilal', preview: 'x' })
  await later(20_000)
  retrySend(outgoing()[0]!.key)
  await later(0)
  expect(post.mock.lastCall?.[1]).toMatchObject({ reply_to_id: 'q' })
})

it('stops sending a discarded text', async () => {
  post.mockRejectedValue(new ApiError(0, null))
  sendText(chat, 'salam')
  await later(0)
  discardSend(outgoing()[0]!.key)
  await later(20_000)
  expect(post).toHaveBeenCalledTimes(1)
})

it('stops sending a text that another tab discarded', async () => {
  post.mockRejectedValue(new ApiError(0, null))
  sendText(chat, 'salam')
  await later(0)
  const key = Object.keys(localStorage)[0]!
  localStorage.removeItem(key)
  act(() => void window.dispatchEvent(new StorageEvent('storage', { key, newValue: null })))
  expect(outgoing()).toEqual([])
  await later(20_000)
  expect(post).toHaveBeenCalledTimes(1)
})

it('forgets every text when the session closes', async () => {
  post.mockRejectedValue(new ApiError(0, null))
  sendText(chat, 'private')
  await later(0)
  closeSession()
  expect(outgoing()).toEqual([])
  resumeSending('someone else', chat)
  await later(20_000)
  expect(post).toHaveBeenCalledTimes(1)
})
