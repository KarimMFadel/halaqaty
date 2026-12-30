import {
  createUserWithEmailAndPassword,
  onAuthStateChanged,
  signInWithEmailAndPassword,
  signOut as firebaseSignOut,
} from 'firebase/auth'
import { useSyncExternalStore } from 'react'
import { api, connectSession, unwrap, type Schema } from '@/api/client'
import { ApiError, errorKey } from '@/api/errors'
import { firebaseAuth } from '@/lib/firebase'

/** The terms this site shows. It must equal the server's `CurrentTermsVersion` (OQ-078, ADR-043). */
export const currentTermsVersion = '2026-12-26'

const sessionKey = 'halaqaty_session_id'

/** What is stored under this prefix is deleted when a session closes, even if the page that stored it is not loaded. */
export const privateStoragePrefix = 'halaqaty_private:'

export type User = Schema<'UserProfile'>
type Session = Schema<'BackendSessionResponse'>

/** Why a restore, or the deletion of a closed account, did not finish. */
export type HeldProblem = 'refused' | 'offline' | 'try-again'

/** A sign-in that reached an account waiting for erasure (OQ-056). */
export interface AccountReturn {
  eraseAfter: string
  busy?: boolean
  problem?: HeldProblem
  /** The session of the restored account; it opens once the person continues. */
  restored?: Session
}

/** A sign-in that reached an account closed by app staff (F-022). */
export interface StaffClosure {
  reason?: string | null
  explanation?: string | null
  closed_at?: string | null
  preferred_language?: string | null
  erase_after?: string | null
  busy?: boolean
  problem?: HeldProblem
}

export interface AuthState {
  /**
   * `unreachable`: a session is stored but the account could not be read.
   * `held`: the sign-in worked, but the account does not open.
   */
  status: 'starting' | 'unreachable' | 'anonymous' | 'held' | 'open'
  sessionId: string | null
  user: User | null
  busy: boolean
  /** A key for `errorText`. */
  error: string | null
  accountReturn: AccountReturn | null
  staffClosure: StaffClosure | null
  /** The person chose to sign out here, rather than losing the session. */
  hasSignedOut: boolean
}

const anonymous: AuthState = {
  status: 'anonymous', sessionId: null, user: null, busy: false, error: null, accountReturn: null, staffClosure: null, hasSignedOut: false,
}

let state: AuthState = { ...anonymous, status: 'starting' }
const listeners = new Set<() => void>()
const endListeners = new Set<() => void>()

function set(change: Partial<AuthState>) {
  state = { ...state, ...change }
  listeners.forEach((listener) => listener())
}

const subscribe = (listener: () => void) => {
  listeners.add(listener)
  return () => void listeners.delete(listener)
}

export const authState = () => state

/** Reads part of the auth state. The selector must return a stored value, not a new object. */
export function useAuth<T>(select: (state: AuthState) => T): T {
  return useSyncExternalStore(subscribe, () => select(state))
}

/** The signed-in person. Only for screens behind the sign-in gate. */
export function useUser(): User & { id: string } {
  const user = useAuth((current) => current.user)
  if (!user?.id) throw new Error('useUser needs a signed-in person')
  return user as User & { id: string }
}

/** Runs when a session closes, so nothing of one person is left for the next. */
export function onSessionClosed(listener: () => void) {
  endListeners.add(listener)
  return () => void endListeners.delete(listener)
}

function open(session: Session) {
  localStorage.setItem(sessionKey, session.session_id)
  set({ ...anonymous, status: 'open', sessionId: session.session_id, user: session.user })
}

/** Forgets the session in this browser. */
export async function closeLocally(error: string | null = null, hasSignedOut = false) {
  localStorage.removeItem(sessionKey)
  for (const name of Object.keys(localStorage)) if (name.startsWith(privateStoragePrefix)) localStorage.removeItem(name)
  // Without a session there is nothing to forget, and clearing would stop what a visitor's page is loading.
  if (state.sessionId) endListeners.forEach((listener) => listener())
  set({ ...anonymous, error, hasSignedOut })
  await firebaseSignOut(firebaseAuth).catch(() => {})
}

connectSession({
  sessionId: () => state.sessionId,
  ended: () => void closeLocally('session-missing'),
})

async function loadAccount(sessionId: string) {
  set({ ...anonymous, status: 'starting', sessionId })
  try {
    const user = await unwrap(api.GET('/auth/me'))
    if (state.sessionId === sessionId) set({ status: 'open', user })
  } catch (error) {
    if (state.sessionId !== sessionId) return
    const ended = ['auth/user-disabled', 'auth/user-not-found', 'auth/user-token-expired', 'auth/invalid-user-token']
    if (ended.includes(errorKey(error))) await closeLocally('session-missing')
    else set({ status: 'unreachable' })
  }
}

/** Opens the stored session, once, when the site starts. */
export async function startAuth() {
  await firebaseAuth.authStateReady()
  const sessionId = localStorage.getItem(sessionKey)
  if (sessionId && firebaseAuth.currentUser) await loadAccount(sessionId)
  else if (sessionId) await closeLocally()
  // Not a Firebase sign-out: another tab may be restoring a closed account, which has no session.
  else set({ status: 'anonymous' })

  // Signing out, or in as someone else, in another tab applies here too.
  window.addEventListener('storage', (event) => {
    if (event.key !== sessionKey || event.newValue === state.sessionId) return
    if (!state.sessionId) return window.location.reload()
    // A live room must close now: its question before leaving a page would keep the microphone open behind it.
    // Without the session first, so that a late refusal cannot close the one of the next person.
    set({ ...anonymous, status: 'starting' })
    endListeners.forEach((listener) => listener())
    window.location.replace(import.meta.env.BASE_URL)
  })
  onAuthStateChanged(firebaseAuth, (user) => {
    if (!user && state.status === 'open') void closeLocally('session-missing')
  })
}

export const retryAccount = () => (state.sessionId ? loadAccount(state.sessionId) : closeLocally())

/** Keeps a sign-in that reached a closed account on its own screen. Returns false for any other failure. */
function hold(error: unknown): boolean {
  if (!(error instanceof ApiError) || error.status !== 403) return false
  const body = error.body as StaffClosure & { erase_after?: string }
  if (error.code === 'ERR_ACCOUNT_PENDING_DELETION' && body.erase_after) {
    set({ ...anonymous, status: 'held', accountReturn: { eraseAfter: body.erase_after } })
    return true
  }
  if (error.code === 'ERR_ACCOUNT_CLOSED_BY_STAFF') {
    const { reason, explanation, closed_at, preferred_language, erase_after } = body
    set({ ...anonymous, status: 'held', staffClosure: { reason, explanation, closed_at, preferred_language, erase_after } })
    return true
  }
  return false
}

async function enter(request: () => Promise<Session>) {
  if (state.busy || state.status === 'open') return
  set({ busy: true, error: null })
  try {
    open(await request())
  } catch (error) {
    if (hold(error)) return
    // The server does not know this sign-in: the form must not say which part was wrong.
    if (error instanceof ApiError && error.status === 401) await closeLocally('auth/invalid-credential')
    else set({ busy: false, error: errorKey(error) })
  }
}

export const signIn = (email: string, password: string) =>
  enter(async () => {
    await signInWithEmailAndPassword(firebaseAuth, email, password)
    return unwrap(api.POST('/auth/sessions', { body: { device_name: 'Web' } }))
  })

export const register = (form: { email: string; password: string; displayName: string; language: 'ar' | 'en' }) =>
  enter(async () => {
    try {
      await createUserWithEmailAndPassword(firebaseAuth, form.email, form.password)
    } catch (error) {
      // An earlier attempt may have made the Firebase account and then lost
      // the connection. The same email and password finish it.
      if (errorKey(error) !== 'auth/email-already-in-use') throw error
      await signInWithEmailAndPassword(firebaseAuth, form.email, form.password).catch(() => {
        throw error
      })
    }
    try {
      return await unwrap(
        api.POST('/auth/register', { body: { display_name: form.displayName, preferred_language: form.language } }),
      )
    } catch (error) {
      // A repeated registration answers 409 with the session itself.
      if (error instanceof ApiError && error.status === 409 && (error.body as Partial<Session>).session_id) {
        return error.body as Session
      }
      throw error
    }
  })

const problemOf = (error: unknown): HeldProblem => {
  if (!(error instanceof ApiError)) return 'try-again'
  if (error.status === 0) return 'offline'
  return error.status === 401 || error.status === 409 ? 'refused' : 'try-again'
}

/** Cancels the pending deletion of the account just signed in to. */
export async function restoreAccount() {
  const waiting = state.accountReturn
  if (!waiting || waiting.busy || waiting.restored) return
  set({ accountReturn: { eraseAfter: waiting.eraseAfter, busy: true } })
  try {
    const restored = await unwrap(api.POST('/auth/reactivation', { body: { confirm: true } }))
    localStorage.setItem(sessionKey, restored.session_id)
    set({ accountReturn: { eraseAfter: waiting.eraseAfter, restored } })
  } catch (error) {
    if (!hold(error)) set({ accountReturn: { eraseAfter: waiting.eraseAfter, problem: problemOf(error) } })
  }
}

/** Opens the site after the person read that the account is back. */
export function finishAccountReturn() {
  if (state.accountReturn?.restored) open(state.accountReturn.restored)
}

/** Asks for the data of an account closed by app staff to be deleted. The account stays closed. */
export async function deleteClosedAccount() {
  const closure = state.staffClosure
  if (!closure || closure.busy || closure.erase_after) return
  set({ staffClosure: { ...closure, busy: true, problem: undefined } })
  try {
    const { erase_after } = await unwrap(api.POST('/auth/closed-account/deletion', { body: { confirm: true } }))
    set({ staffClosure: { ...closure, busy: false, erase_after } })
  } catch (error) {
    set({ staffClosure: { ...closure, busy: false, problem: problemOf(error) } })
  }
}

/** Ends the session on the server, then here. An unreachable server does not keep the person signed in. */
export async function signOut() {
  if (state.busy) return
  const { sessionId } = state
  set({ busy: true })
  if (sessionId) await unwrap(api.POST('/auth/logout')).catch(() => {})
  await closeLocally(null, true)
}

/** Updates the signed-in person after a saved profile or accepted terms. A late answer about someone else is ignored. */
export function updateUser(change: Partial<User>) {
  if (state.user && (change.id ?? state.user.id) === state.user.id) set({ user: { ...state.user, ...change } })
}
