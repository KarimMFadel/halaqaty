import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { ApiError } from '@/api/errors'
import { mediaProblem, upload } from './attachments'

vi.mock('@/api/client', () => ({ apiBase: '/api/v1', authHeaders: async () => ({}) }))

class FakeRequest {
  static last: FakeRequest
  upload: { onprogress?: (event: { loaded: number; total: number }) => void } = {}
  onload?: () => void
  onabort?: () => void
  status = 0
  responseText = ''
  open = vi.fn()
  setRequestHeader = vi.fn()
  send = vi.fn()
  abort = vi.fn(() => this.onabort?.())
  constructor() { FakeRequest.last = this }
}

beforeEach(() => {
  vi.useFakeTimers()
  vi.stubGlobal('XMLHttpRequest', FakeRequest)
})
afterEach(() => {
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

async function start() {
  const failure = upload({ conversation: { kind: 'circle', id: 'c' }, kind: 'file', file: new File(['x'], 'a.pdf') }).catch((error: unknown) => error)
  await vi.advanceTimersByTimeAsync(0)
  return { failure, request: FakeRequest.last }
}

it('lets a slow upload go on while it moves, and ends it as a lost connection when it stops', async () => {
  const { failure, request } = await start()
  for (let loaded = 1; loaded <= 6; loaded++) {
    await vi.advanceTimersByTimeAsync(50_000)
    request.upload.onprogress?.({ loaded, total: 6 })
  }
  await vi.advanceTimersByTimeAsync(65_000)
  expect(request.abort).not.toHaveBeenCalled()
  await vi.advanceTimersByTimeAsync(10_000)
  expect(request.abort).toHaveBeenCalledOnce()
  expect(await failure).toMatchObject({ status: 0 })
})

it('offers to try again after the timeout error of the server', async () => {
  const { failure, request } = await start()
  request.status = 503
  request.responseText = JSON.stringify({ error: { code: 'ERR_REQUEST_TIMEOUT', message: 'request timeout' } })
  request.onload?.()
  const error = await failure
  expect(error).toBeInstanceOf(ApiError)
  expect(mediaProblem(error, 'file')).toEqual({ text: ['تعذر الاتصال؛ حاول مجددًا', 'Connection failed; try again'], canRetry: true })
  expect(vi.getTimerCount()).toBe(0)
})
