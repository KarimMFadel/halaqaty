import type { Schema } from '@/api/client'

export type ExcuseRequest = Schema<'ExcuseRequest'>
export type ExcuseStatus = Schema<'ExcuseStatus'>
export type ExcuseTarget = Schema<'ExcuseTarget'>

/** The session an excuse is about: a recurring occurrence by its schedule and original date, otherwise the session itself. */
export function targetOf(session: { schedule_id?: string | null; original_local_date?: string | null; session_id?: string | null }): ExcuseTarget | null {
  if (session.schedule_id && session.original_local_date) return { schedule_id: session.schedule_id, original_local_date: session.original_local_date }
  return session.session_id ? { session_id: session.session_id } : null
}

/** Where a student writes an excuse for a session, or finds the one already sent. */
export const newExcusePath = (circleId: string, target: ExcuseTarget) =>
  `/circles/${circleId}/excuses?${new URLSearchParams(target)}`

/** The target in the address of `newExcusePath`. */
export const targetInAddress = (params: URLSearchParams): ExcuseTarget | null =>
  targetOf(Object.fromEntries(params))

// The rules of a reason are the server's, in backend/internal/attendance/excuse_service.go.
export const maxReasonLength = 500

/** The spaces the server removes. `trim` also removes U+FEFF, which the server counts. */
const space = '[\\t-\\r \\u0085\\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000]'
const spaceAround = new RegExp(`^${space}+|${space}+$`, 'g')
export const trimReason = (reason: string) => reason.replace(spaceAround, '')
/** Counted in code points, like the server, so an emoji made of several counts as several. */
export const reasonLength = (reason: string) => [...trimReason(reason)].length
/** Whether something shows on screen. The excluded letters and symbol are blank. */
export const hasVisibleCharacter = (reason: string) => /(?![\u115F\u1160\u3164\uFFA0\u2800])[\p{L}\p{N}\p{P}\p{S}]/u.test(reason)
export const isValidReason = (reason: string) =>
  hasVisibleCharacter(reason) && reasonLength(reason) <= maxReasonLength && !reason.includes('\0')

/** A student may change a request until it is accepted, while its session still stands. */
export const canEditExcuse = (request: ExcuseRequest) => request.is_applicable && (request.status === 'pending' || request.status === 'rejected')
