import { CalendarX2, Check, CircleMinus, Hourglass, type LucideIcon } from 'lucide-react'
import { StatusChip } from '@/features/progress/parts'
import type { Text } from '@/i18n/locale'
import type { ExcuseStatus } from './excuses'

export const excuseStatuses: Record<ExcuseStatus, { icon: LucideIcon; text: Text }> = {
  pending: { icon: Hourglass, text: ['قيد المراجعة', 'Under review'] },
  approved: { icon: Check, text: ['مقبول', 'Accepted'] },
  rejected: { icon: CircleMinus, text: ['غير مقبول', 'Not accepted'] },
}

/** Where a request stands. A request about a cancelled or moved session is closed in any status. */
export function ExcuseChip({ status, isApplicable = true }: { status: ExcuseStatus; isApplicable?: boolean }) {
  if (!isApplicable) return <StatusChip label={{ icon: CalendarX2, text: ['طلب مغلق', 'Closed'] }} />
  return <StatusChip label={excuseStatuses[status]} tone={status === 'pending' ? 'gold' : 'soft'} />
}
