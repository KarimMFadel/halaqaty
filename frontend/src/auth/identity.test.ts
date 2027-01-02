import { beforeEach, expect, it, vi } from 'vitest'

const provider = vi.hoisted(() => ({
  auth: { currentUser: null as null | { email: string; getIdToken: (isForced?: boolean) => Promise<string> }, languageCode: '' },
  signIn: vi.fn(),
  register: vi.fn(),
  reset: vi.fn(),
  reauthenticate: vi.fn(),
}))
vi.mock('firebase/app', () => ({ initializeApp: vi.fn() }))
vi.mock('firebase/auth', () => ({
  initializeAuth: () => provider.auth,
  indexedDBLocalPersistence: {},
  browserLocalPersistence: {},
  connectAuthEmulator: vi.fn(),
  EmailAuthProvider: { credential: (email: string, password: string) => ({ email, password }) },
  signInWithEmailAndPassword: provider.signIn,
  createUserWithEmailAndPassword: provider.register,
  sendPasswordResetEmail: provider.reset,
  reauthenticateWithCredential: provider.reauthenticate,
}))

const identity = await import('./identity')
const getIdToken = vi.fn()
const refusal = (code: string) => Object.assign(new Error(code), { code })

beforeEach(() => {
  vi.resetAllMocks()
  provider.auth.currentUser = { email: 'a@example.com', getIdToken }
})

it.each([
  ['auth/network-request-failed', 'offline'],
  ['auth/invalid-credential', 'wrongCredentials'],
  ['auth/invalid-login-credentials', 'wrongCredentials'],
  ['auth/wrong-password', 'wrongCredentials'],
  ['auth/user-not-found', 'wrongCredentials'],
  ['auth/invalid-email', 'invalidEmail'],
  ['auth/too-many-requests', 'tooManyRequests'],
  ['auth/user-disabled', 'disabled'],
  ['auth/internal-error', 'unknown'],
])('names %s at sign-in %s', async (code, kind) => {
  provider.signIn.mockRejectedValue(refusal(code))
  await expect(identity.signInWithPassword('a@example.com', 'secret')).rejects.toMatchObject({ name: 'IdentityFailure', code: kind })
})

it.each([
  ['auth/weak-password', 'weakPassword'],
  ['auth/email-already-in-use', 'emailInUse'],
])('names %s at registration %s', async (code, kind) => {
  provider.register.mockRejectedValue(refusal(code))
  await expect(identity.registerWithPassword('a@example.com', 'secret')).rejects.toMatchObject({ code: kind })
})

it.each([
  ['auth/user-not-found', 'ended'],
  ['auth/user-token-expired', 'ended'],
  ['auth/invalid-user-token', 'ended'],
  ['auth/user-disabled', 'disabled'],
  ['auth/network-request-failed', 'offline'],
])('names %s of a stored sign-in %s', async (code, kind) => {
  getIdToken.mockRejectedValue(refusal(code))
  await expect(identity.identityToken()).rejects.toMatchObject({ code: kind })
})

// The reset page shows both as sent. Any other name would tell whether the email has an account.
it.each([
  ['auth/user-not-found', 'ended'],
  ['auth/user-disabled', 'disabled'],
])('names %s at a password reset %s', async (code, kind) => {
  provider.reset.mockRejectedValue(refusal(code))
  await expect(identity.sendPasswordReset('a@example.com', 'ar')).rejects.toMatchObject({ code: kind })
})

it('passes on what is not an answer of the provider', async () => {
  const storage = new DOMException('closed', 'InvalidStateError')
  getIdToken.mockRejectedValue(storage)
  await expect(identity.identityToken()).rejects.toBe(storage)
})

it('has no token when nobody is signed in', async () => {
  provider.auth.currentUser = null
  expect(identity.hasIdentity()).toBe(false)
  await expect(identity.identityToken()).resolves.toBeUndefined()
  await expect(identity.confirmWithPassword('secret')).rejects.toMatchObject({ code: 'ended' })
})

it('confirms the person with their own email and then renews the token', async () => {
  await identity.confirmWithPassword('secret')
  expect(provider.reauthenticate).toHaveBeenCalledWith(provider.auth.currentUser, { email: 'a@example.com', password: 'secret' })
  expect(getIdToken).toHaveBeenCalledWith(true)
  provider.reauthenticate.mockRejectedValue(refusal('auth/user-mismatch'))
  await expect(identity.confirmWithPassword('secret')).rejects.toMatchObject({ code: 'otherAccount' })
})

it('asks for the reset message in the language of the page', async () => {
  provider.reset.mockImplementation(async () => expect(provider.auth.languageCode).toBe('ar'))
  await identity.sendPasswordReset('a@example.com', 'ar')
  expect(provider.reset).toHaveBeenCalledWith(provider.auth, 'a@example.com')
})
