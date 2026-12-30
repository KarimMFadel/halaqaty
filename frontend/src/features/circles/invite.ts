import type { Schema } from '@/api/client'
import type { Circle } from './useCircle'

// Older codes have four symbols, newer ones twelve.
const codePattern = /^HLQ-[A-HJ-NP-Z2-9]{4}([A-HJ-NP-Z2-9]{8})?$/
const appLinkOrigin = 'https://halaqaty.app'

const asCode = (text: string) => {
  const code = text.toUpperCase()
  return codePattern.test(code) ? code : null
}

/** The invite code in what a person typed: the code itself, an app link, or a link of this site. Null when there is none. */
export function readInvite(typed: string): string | null {
  const text = typed.trim()
  const code = asCode(text)
  if (code || !URL.canParse(text)) return code
  const { origin, pathname } = new URL(text)
  const [, linkCode] = /\/join\/([^/]+)$/i.exec(pathname) ?? []
  const isOurs = origin === location.origin || (origin === appLinkOrigin && /^\/join\//i.test(pathname))
  return linkCode && isOurs ? asCode(linkCode) : null
}

/** The link that opens the join page of this site. */
export const inviteLink = (code: string) => `${location.origin}${import.meta.env.BASE_URL}join/${code}`

export type JoinAnswer = Circle | Schema<'JoinRequest'>

/** Whether the circle needs approval, so the answer is a waiting request and not a membership (ADR-039). */
export const isWaitingRequest = (answer: JoinAnswer): answer is Schema<'JoinRequest'> => 'requester_user_id' in answer
