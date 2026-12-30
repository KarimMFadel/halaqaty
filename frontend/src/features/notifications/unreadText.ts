import type { Text } from '@/i18n/locale'
import { arabicCounted } from '@/lib/arabicCount'

/** The count on the bell, which has room for two digits. */
export const badgeText = (count: number) => (count > 99 ? '99+' : String(count))

export function unreadText(count: number): Text {
  const english = `${count} unread ${count === 1 ? 'notification' : 'notifications'}`
  if (count === 1) return ['إشعار واحد غير مقروء', english]
  if (count === 2) return ['إشعاران غير مقروءين', english]
  return [`${count} ${arabicCounted(count, { few: 'إشعارات غير مقروءة', many: 'إشعارًا غير مقروء', other: 'إشعار غير مقروء' })}`, english]
}
