import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { ClosureRequest } from './closeAccount'

const firebase = vi.hoisted(() => ({
  reauthenticate: vi.fn(),
  user: { email: 'a@example.com', getIdToken: vi.fn(async () => 'fresh-token') },
}))
vi.mock('@/lib/firebase', () => ({ firebaseAuth: { currentUser: firebase.user, authStateReady: async () => {} } }))
vi.mock('firebase/auth', () => ({
  EmailAuthProvider: { credential: (email: string, password: string) => ({ email, password }) },
  reauthenticateWithCredential: firebase.reauthenticate,
  signInWithEmailAndPassword: vi.fn(),
  createUserWithEmailAndPassword: vi.fn(),
  onAuthStateChanged: vi.fn(),
  signOut: vi.fn(async () => {}),
}))
const session = { session_id: 's1', expires_at: '', user: { id: 'u1' } }
vi.mock('@/api/client', async (original) => ({
  ...(await original<typeof import('@/api/client')>()),
  api: { POST: vi.fn(async () => ({ data: session, response: new Response(null, { status: 200 }) })) },
}))

const deletion: ClosureRequest = { kind: 'deletion', password: 'secret', archiveCircleIds: ['c1'], keepName: true }
const answer = (status: number, body?: unknown) => new Response(body ? JSON.stringify(body) : null, { status })
const refusal = (status: number, code: string) => answer(status, { error: { code } })

async function signedIn() {
  vi.resetModules()
  const store = await import('@/auth/store')
  const closure = await import('./closeAccount')
  await store.signIn('a@example.com', 'secret')
  let closed: unknown = null
  const { renderHook } = await import('@testing-library/react')
  const hook = renderHook(() => (closed = closure.useClosedAccount()))
  return { close: closure.closeAccount, status: () => store.authState().status, store, closed: () => { hook.rerender(); return closed } }
}

const fetchMock = vi.fn<typeof fetch>()
beforeEach(() => {
  localStorage.clear()
  vi.stubGlobal('fetch', fetchMock.mockReset())
  firebase.reauthenticate.mockReset().mockResolvedValue({})
})

describe('closing an account', () => {
  it('sends the answers with a fresh sign-in, then ends the session and shows the date', async () => {
    const { close, status, closed } = await signedIn()
    fetchMock.mockResolvedValue(answer(202, { status: 'pending_deletion', erase_after: '2027-01-29T10:00:00Z' }))
    expect(await close(deletion)).toBeNull()
    const [url, request] = fetchMock.mock.calls[0]!
    expect(url).toBe('/api/v1/auth/me')
    expect(request).toMatchObject({ method: 'DELETE', headers: { 'X-Halaqaty-Session-ID': 's1', Authorization: 'Bearer fresh-token' } })
    expect(JSON.parse(request!.body as string)).toEqual({ confirm: true, archive_circle_ids: ['c1'], keep_name: true })
    expect(status()).toBe('anonymous')
    expect(closed()).toEqual({ kind: 'deletion', eraseAfter: '2027-01-29T10:00:00Z', isCertain: true })
  })

  it('never sends the name answer for a pause', async () => {
    const { close, closed } = await signedIn()
    fetchMock.mockResolvedValue(answer(204))
    expect(await close({ ...deletion, kind: 'deactivation' })).toBeNull()
    expect(fetchMock.mock.calls[0]![0]).toBe('/api/v1/auth/me/deactivation')
    expect(JSON.parse(fetchMock.mock.calls[0]![1]!.body as string)).not.toHaveProperty('keep_name')
    expect(closed()).toMatchObject({ kind: 'deactivation', isCertain: true })
  })

  it('sends nothing after a wrong password', async () => {
    const { close, status } = await signedIn()
    firebase.reauthenticate.mockRejectedValue({ code: 'auth/invalid-credential' })
    expect(await close(deletion)).toBe('wrong-password')
    expect(fetchMock).not.toHaveBeenCalled()
    expect(status()).toBe('open')
  })

  it.each([
    [409, 'ERR_CIRCLES_UNSETTLED', 'circles-changed'],
    [409, 'ERR_CIRCLE_SESSION_ACTIVE', 'circle-in-session'],
    [409, 'ERR_ACCOUNT_IN_SESSION', 'in-live-session'],
    [409, 'ERR_CONFLICT', 'unavailable'],
    [401, 'ERR_UNAUTHORIZED', 'sign-in-too-old'],
    [503, 'ERR_SERVICE_UNAVAILABLE', 'not-completed'],
    [504, 'none', 'unknown-outcome'],
    [503, 'ERR_REQUEST_TIMEOUT', 'unknown-outcome'],
  ])('keeps the session after %i %s', async (code, key, problem) => {
    const { close, status, closed } = await signedIn()
    fetchMock.mockResolvedValue(refusal(code, key))
    expect(await close(deletion)).toBe(problem)
    expect(status()).toBe('open')
    expect(closed()).toBeNull()
  })

  it('says the account may be closed when the answer was lost and the session is then refused', async () => {
    const { close, status, closed } = await signedIn()
    fetchMock.mockRejectedValueOnce(new TypeError('network'))
    expect(await close(deletion)).toBe('unknown-outcome')
    // A failure now cannot promise that nothing changed.
    fetchMock.mockResolvedValueOnce(refusal(503, 'ERR_SERVICE_UNAVAILABLE'))
    expect(await close(deletion)).toBe('unknown-outcome')
    fetchMock.mockResolvedValueOnce(refusal(401, 'ERR_SESSION_REVOKED'))
    expect(await close(deletion)).toBeNull()
    expect(status()).toBe('anonymous')
    expect(closed()).toEqual({ kind: 'deletion', isCertain: false })
  })

  it('keeps the certain result when the session ends before the answer arrives', async () => {
    const { close, store, closed } = await signedIn()
    fetchMock.mockImplementation(async () => {
      await store.closeLocally('session-missing')
      expect(closed()).toEqual({ kind: 'deletion', isCertain: false })
      return answer(202, { status: 'pending_deletion', erase_after: '2027-01-29T10:00:00Z' })
    })
    expect(await close(deletion)).toBeNull()
    expect(closed()).toMatchObject({ isCertain: true, eraseAfter: '2027-01-29T10:00:00Z' })
  })
})
