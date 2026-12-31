import { EmailAuthProvider, reauthenticateWithCredential } from 'firebase/auth'
import { useSyncExternalStore } from 'react'
import { apiBase, authHeaders, type Schema } from '@/api/client'
import { ApiError, errorKey } from '@/api/errors'
import { authState, closeLocally, onSessionClosed } from '@/auth/store'
import type { Text } from '@/i18n/locale'
import { firebaseAuth } from '@/lib/firebase'

export type ClosureKind = 'deactivation' | 'deletion'

/** Why a closure did not finish. Every value except `unknown-outcome` means that nothing changed. */
export type ClosureProblem =
  | 'password-missing'
  | 'wrong-password'
  | 'sign-in-too-old'
  | 'name-answer-missing'
  | 'in-live-session'
  | 'circle-in-session'
  | 'circles-changed'
  | 'unavailable'
  | 'offline'
  | 'not-completed'
  | 'unknown-outcome'

export const isAboutPassword = (problem: ClosureProblem | null) =>
  problem === 'password-missing' || problem === 'wrong-password' || problem === 'sign-in-too-old'

/**
 * The account this tab just closed. `isCertain` is false when the connection
 * was lost and the server then refused the old session.
 */
export interface ClosedAccount {
  kind: ClosureKind
  eraseAfter?: string
  isCertain: boolean
}

// Set from the moment an account closes until the person leaves the result.
// It outlives the session, so the welcome page can show it.
let closed: ClosedAccount | null = null
const listeners = new Set<() => void>()
function setClosed(next: ClosedAccount | null) {
  closed = next
  listeners.forEach((listener) => listener())
}
const subscribe = (listener: () => void) => {
  listeners.add(listener)
  return () => void listeners.delete(listener)
}
export const useClosedAccount = () => useSyncExternalStore(subscribe, () => closed)
export const leaveClosedAccount = () => setClosed(null)

/** A closure whose answer has not arrived or was lost. If its session ends, the account may be closed. */
let unanswered: { kind: ClosureKind; sessionId: string } | null = null
onSessionClosed(() => {
  if (!unanswered) return
  if (unanswered.sessionId === authState().sessionId) setClosed({ kind: unanswered.kind, isCertain: false })
  unanswered = null
})

/** The result is published before the session is cleared, so that losing the session never shows a plain welcome first. */
async function finish(account: ClosedAccount, sessionId: string) {
  unanswered = null
  if (authState().sessionId === sessionId) {
    setClosed(account)
    await closeLocally()
  } else if (closed) {
    setClosed(account)
  }
}

export interface ClosureRequest {
  kind: ClosureKind
  password: string
  archiveCircleIds: string[]
  /** The answer to the name question, or undefined when it was not asked. */
  keepName?: boolean
}

/** Closes the account and ends the session here. Returns why it did not finish, or null when it did. */
export async function closeAccount({ kind, password, archiveCircleIds, keepName }: ClosureRequest): Promise<ClosureProblem | null> {
  const { sessionId } = authState()
  const user = firebaseAuth.currentUser
  if (!sessionId || !user) return 'not-completed'
  const mayBeClosed = unanswered?.sessionId === sessionId
  // An earlier request may have closed the account, so only an answer that
  // proves the opposite may say that nothing changed.
  const careful = (problem: ClosureProblem) =>
    mayBeClosed && (problem === 'not-completed' || problem === 'offline') ? 'unknown-outcome' : problem

  try {
    await reauthenticateWithCredential(user, EmailAuthProvider.credential(user.email ?? '', password))
    await user.getIdToken(true)
  } catch (error) {
    return careful(problemFromFirebase(errorKey(error)))
  }
  if (authState().sessionId !== sessionId) return careful('not-completed')

  unanswered = { kind, sessionId }
  try {
    const eraseAfter = await requestClosure(kind, {
      confirm: true,
      archive_circle_ids: archiveCircleIds,
      ...(kind === 'deletion' && keepName !== undefined && { keep_name: keepName }),
    })
    // Without its date a deletion cannot be described, only checked by signing in.
    await finish({ kind, eraseAfter, isCertain: kind === 'deactivation' || eraseAfter !== undefined }, sessionId)
    return null
  } catch (error) {
    if (!(error instanceof ApiError)) throw error
    if (error.status === 401 && mayBeClosed) {
      await finish({ kind, isCertain: false }, sessionId)
      return null
    }
    const problem = problemFromServer(error)
    if (error.status === 400 || error.status === 409 || (!mayBeClosed && problem !== 'unknown-outcome')) unanswered = null
    // The session itself is over, which a sign-in that is too old is not.
    if (error.status === 401 && problem !== 'sign-in-too-old') await closeLocally('session-missing')
    return careful(problem)
  }
}

/**
 * Not through `api`, which ends the session at any 401: here a 401 may only
 * mean that the password was entered too long ago, or that the account closed.
 */
async function requestClosure(kind: ClosureKind, body: Schema<'DeleteAccountRequest'>): Promise<string | undefined> {
  const isDeletion = kind === 'deletion'
  const headers = { ...(await authHeaders()), 'Content-Type': 'application/json' }
  let response: Response
  try {
    response = await fetch(`${apiBase}/auth/me${isDeletion ? '' : '/deactivation'}`, { method: isDeletion ? 'DELETE' : 'POST', headers, body: JSON.stringify(body) })
  } catch {
    throw new ApiError(0, null)
  }
  // A lost or unreadable body does not change what the status said.
  const answer: unknown = await response.json().catch(() => null)
  if (!response.ok) throw new ApiError(response.status, answer)
  return isDeletion ? (answer as Schema<'DeleteAccountPendingResponse'> | null)?.erase_after : undefined
}

function problemFromFirebase(code: string): ClosureProblem {
  switch (code) {
    case 'auth/wrong-password':
    case 'auth/invalid-credential':
    case 'auth/invalid-login-credentials':
      return 'wrong-password'
    case 'auth/network-request-failed':
      return 'offline'
    default:
      return 'not-completed'
  }
}

// No answer, or a gateway's answer: the server may have finished the request.
const lostAnswers = new Set([0, 502, 504])

function problemFromServer(error: ApiError): ClosureProblem {
  if (lostAnswers.has(error.status)) return 'unknown-outcome'
  if (error.status === 400 && 'keep_name' in error.fields) return 'name-answer-missing'
  switch (error.code) {
    case 'ERR_UNAUTHORIZED':
      return 'sign-in-too-old'
    case 'ERR_ACCOUNT_IN_SESSION':
      return 'in-live-session'
    case 'ERR_CIRCLE_SESSION_ACTIVE':
      return 'circle-in-session'
    case 'ERR_CIRCLES_UNSETTLED':
      return 'circles-changed'
    case 'ERR_CONFLICT':
      return 'unavailable'
    default:
      return 'not-completed'
  }
}

export const closureProblemTexts: Record<ClosureProblem, Text> = {
  'password-missing': ['كلمة المرور مطلوبة', 'Password is required'],
  'wrong-password': ['كلمة المرور غير صحيحة.', 'The password is not correct.'],
  'sign-in-too-old': ['انتهت مهلة التأكيد. أدخل كلمة المرور مرة أخرى.', 'The confirmation timed out. Enter your password again.'],
  'name-answer-missing': ['اختر إجابة للمتابعة.', 'Choose an answer to continue.'],
  'in-live-session': ['أنت الآن في جلسة مباشرة. غادرها ثم حاول مرة أخرى. لم يتغير شيء.', 'You are in a live session. Leave it, then try again. Nothing changed.'],
  'circles-changed': ['تغيّرت حلقاتك. راجع القائمة ثم أكد مرة أخرى. لم يتغير شيء.', 'Your circles changed. Check the list, then confirm again. Nothing changed.'],
  'circle-in-session': ['توجد جلسة نشطة في إحدى حلقاتك. لم يتغير شيء.', 'One of your circles has a live session. Nothing changed.'],
  unavailable: ['إغلاق الحساب غير متاح حاليًا للمعلمين والمشرفين.', 'Closing an account is not available to teachers and supervisors yet.'],
  offline: ['لا يوجد اتصال بالإنترنت.', 'There is no internet connection.'],
  'not-completed': ['تعذر إكمال الطلب. لم يتغير شيء. حاول مرة أخرى.', 'We could not complete this. Nothing changed. Try again.'],
  'unknown-outcome': ['انقطع الاتصال ولا نعرف هل اكتمل الطلب. حاول مرة أخرى.', 'The connection was lost, and we do not know if this finished. Try again.'],
}
