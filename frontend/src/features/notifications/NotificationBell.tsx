import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Bell } from 'lucide-react'
import { useEffect, useRef } from 'react'
import { NavLink } from 'react-router'
import { useLocale } from '@/i18n/locale'
import { useRealtimeEvents, useRealtimeReconnected } from '@/realtime/realtime'
import { cx } from '@/ui'
import { historyQuery, unreadQuery } from './queries'
import { badgeText, unreadText } from './unreadText'

/** Several notices often arrive together, so the history is read once for them. */
const settleMs = 200

/** Opens the notifications, with the live number of unread ones. An unknown number shows no badge. */
export function NotificationBell() {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const { data: unread = 0 } = useQuery(unreadQuery)
  const timer = useRef<number>(undefined)
  useEffect(() => () => window.clearTimeout(timer.current), [])
  useRealtimeEvents(({ type, payload }) => {
    if (type !== 'notification.updated') return
    if (typeof payload.unread_count === 'number') client.setQueryData(unreadQuery.queryKey, payload.unread_count)
    window.clearTimeout(timer.current)
    timer.current = window.setTimeout(() => void client.invalidateQueries({ queryKey: historyQuery.queryKey }), settleMs)
  })
  useRealtimeReconnected(() => {
    void client.invalidateQueries({ queryKey: unreadQuery.queryKey })
    void client.invalidateQueries({ queryKey: historyQuery.queryKey })
  })
  const name = t('الإشعارات', 'Notifications')
  const label = unread > 0 ? `${name}${t('، ', ', ')}${pick(unreadText(unread))}` : name
  return (
    <NavLink to="/notifications" aria-label={label} title={name} className={({ isActive }) => cx('relative grid size-12 place-items-center rounded-xl hover:bg-soft', isActive && 'bg-soft text-on-soft')}>
      <Bell className="size-5" aria-hidden />
      {unread > 0 && <span dir="ltr" aria-hidden className="absolute end-1 top-1 grid h-5 min-w-5 place-items-center rounded-full bg-danger px-1 text-xs font-semibold text-on-danger">{badgeText(unread)}</span>}
    </NavLink>
  )
}
