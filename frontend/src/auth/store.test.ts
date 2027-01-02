import { beforeEach, describe, expect, it, vi } from 'vitest'

const signOutIdentity = vi.hoisted(() => vi.fn(() => Promise.resolve()))
const provider = vi.hoisted(() => ({ isSignedIn: false, signIn: vi.fn(async () => {}), register: vi.fn(async () => {}) }))
vi.mock('./identity', async (original) => ({
  ...(await original<object>()),
  hasIdentity: () => provider.isSignedIn,
  registerWithPassword: provider.register,
  identityReady: async () => {},
  onIdentityChange: () => {},
  signInWithPassword: provider.signIn,
  signOutIdentity,
}))

const post = vi.hoisted(() => vi.fn())
const get = vi.hoisted(() => vi.fn())
vi.mock('@/api/client', async (original) => ({ ...(await original<object>()), api: { POST: post, GET: get } }))

const answer = (status: number, body: object) =>
  post.mockResolvedValue({ [status < 400 ? 'data' : 'error']: body, response: new Response(null, { status }) })

beforeEach(() => localStorage.clear())

it('forgets loaded data only when a session really closes', async () => {
  const auth = await import('./store')
  const forget = vi.fn()
  auth.onSessionClosed(forget)

  await auth.startAuth()
  expect(auth.authState().status).toBe('anonymous')
  expect(forget).not.toHaveBeenCalled()
  // Another tab may be restoring a closed account, which has a sign-in but no session.
  expect(signOutIdentity).not.toHaveBeenCalled()

  answer(200, { session_id: 's1', expires_at: '2027-01-01T00:00:00Z', user: { id: 'u1' } })
  await auth.signIn('a@example.com', 'secret')
  expect(auth.authState()).toMatchObject({ status: 'open', sessionId: 's1' })

  localStorage.setItem(`${auth.privateStoragePrefix}chat:u1:k`, 'unsent')
  await auth.closeLocally()
  expect(Object.keys(localStorage)).toEqual([])
  expect(forget).toHaveBeenCalledOnce()
  expect(localStorage.getItem('halaqaty_session_id')).toBeNull()
})

it('keeps a sign-in to an account waiting for erasure on its own page', async () => {
  const auth = await import('./store')
  answer(403, { error: { code: 'ERR_ACCOUNT_PENDING_DELETION', message: '' }, erase_after: '2027-01-20T00:00:00Z' })
  await auth.signIn('a@example.com', 'secret')
  expect(auth.authState()).toMatchObject({ status: 'held', sessionId: null, accountReturn: { eraseAfter: '2027-01-20T00:00:00Z' } })
})

it('closes what is open, such as a live room, when another tab signs out', async () => {
  vi.resetModules()
  const auth = await import('./store')
  await auth.startAuth()
  answer(200, { session_id: 's1', expires_at: '2027-01-01T00:00:00Z', user: { id: 'u1' } })
  await auth.signIn('a@example.com', 'secret')
  const sessionsSeen: (string | null)[] = []
  auth.onSessionClosed(() => sessionsSeen.push(auth.authState().sessionId))
  window.dispatchEvent(new StorageEvent('storage', { key: 'halaqaty_session_id', newValue: null }))
  // Closed without the session: a late refusal must not sign out the next person.
  expect(sessionsSeen).toEqual([null])
})

it.each([
  ['ended', 'anonymous'],
  ['disabled', 'anonymous'],
  ['offline', 'unreachable'],
] as const)('a start whose stored sign-in is %s leaves the site %s', async (failure, status) => {
  vi.resetModules()
  const auth = await import('./store')
  const { IdentityFailure } = await import('./identity')
  provider.isSignedIn = true
  // The client cannot send the request, because there is no token for it.
  get.mockRejectedValue(new IdentityFailure(failure))
  localStorage.setItem('halaqaty_session_id', 's1')
  await auth.startAuth()
  expect(auth.authState().status).toBe(status)
  expect(localStorage.getItem('halaqaty_session_id')).toBe(status === 'anonymous' ? null : 's1')
  provider.isSignedIn = false
})

describe('registering again after a lost connection', () => {
  const form = { email: 'a@example.com', password: 'secret', displayName: 'A', language: 'ar' } as const

  async function registerTwice() {
    vi.resetModules()
    const auth = await import('./store')
    const { IdentityFailure } = await import('./identity')
    provider.register.mockRejectedValueOnce(new IdentityFailure('emailInUse'))
    return { auth, IdentityFailure }
  }

  it('finishes with the same email and password', async () => {
    const { auth } = await registerTwice()
    answer(200, { session_id: 's1', expires_at: '2027-01-01T00:00:00Z', user: { id: 'u1' } })
    await auth.register(form)
    expect(auth.authState().status).toBe('open')
  })

  it('says that the email is used when the password is another one', async () => {
    const { auth, IdentityFailure } = await registerTwice()
    provider.signIn.mockRejectedValueOnce(new IdentityFailure('wrongCredentials'))
    await auth.register(form)
    expect(auth.authState()).toMatchObject({ sessionId: null, error: 'emailInUse' })
  })
})
