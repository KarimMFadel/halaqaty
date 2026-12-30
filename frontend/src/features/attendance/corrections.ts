import type { Text } from '@/i18n/locale'

/** Staff of an active circle correct every record but their own. A deleted person has no ID, so nobody can. */
export const canCorrect = (viewer: { id: string; isStaff: boolean; isArchived: boolean }, userId: string | null) =>
  viewer.isStaff && !viewer.isArchived && userId !== null && userId !== viewer.id

/** Why a record was corrected. An excuse decision writes a code in place of a typed reason. */
export function correctionText(reason: string): Text {
  if (reason === 'excuse_approved') return ['قُبل عذر الطالب', 'Excuse accepted']
  if (reason === 'excuse_withdrawn') return ['لم يعد العذر مقبولًا', 'Excuse no longer accepted']
  return [`تم التصحيح: ${reason}`, `Corrected: ${reason}`]
}
