import { signOut as firebaseSignOut } from 'firebase/auth'
import { expect, it, vi } from 'vitest'

vi.mock('@/lib/firebase', () => ({ firebaseAuth: { currentUser: null, authStateReady: () => Promise.resolve() } }))
vi.mock('firebase/auth', () => ({
  createUserWithEmailAndPassword: vi.fn(),
  onAuthStateChanged: vi.fn(),
  signInWithEmailAndPassword: vi.fn(() => Promise.resolve()),
  signOut: vi.fn(() => Promise.resolve()),
}))

const post = vi.hoisted(() => vi.fn())
vi.mock('@/api/client', async (original) => ({ ...(await original<object>()), api: { POST: post } }))

const answer = (status: number, body: object) =>
  post.mockResolvedValue({ [status < 400 ? 'data' : 'error']: body, response: new Response(null, { status }) })

it('forgets loaded data only when a session really closes', async () => {
  const auth = await import('./store')
  const forget = vi.fn()
  auth.onSessionClosed(forget)

  await auth.startAuth()
  expect(auth.authState().status).toBe('anonymous')
  expect(forget).not.toHaveBeenCalled()
  // Another tab may be restoring a closed account, which has a Firebase sign-in but no session.
  expect(firebaseSignOut).not.toHaveBeenCalled()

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
