import { useQueryClient } from '@tanstack/react-query'
import { Bell } from 'lucide-react'
import { Link } from 'react-router'
import type { Schema } from '@/api/client'
import { destinationOf, type Destination, type Notification } from '@/features/notifications/destination'
import { noticeOf } from '@/features/notifications/notices'
import { useMarkRead } from '@/features/notifications/queries'
import { useHomeTexts, type HomeTexts } from '../useHomeTexts'
import { HomeCard } from './HomeCard'

type News = Schema<'HomeNews'>
/** Opens a link in a new tab. */
const middleButton = 1

/** Up to three unread things. Opening one marks only its own notice as read; messages leave once the chat is read. */
export function NewsCard({ news, now }: { news: News[]; now: number }) {
  const texts = useHomeTexts()
  const { t, daysTo, dayName } = texts
  const client = useQueryClient()
  const markRead = useMarkRead()
  const open = ({ notification_id }: News, changed: Destination['changed']) => {
    if (notification_id) markRead.mutate(notification_id)
    for (const queryKey of changed) void client.invalidateQueries({ queryKey })
  }
  return (
    <HomeCard icon={Bell} title={t('الجديد', 'New')}>
      <ul className="divide-y divide-line">
        {news.map((item) => {
          const { path, changed } = placeOf(item)
          return (
            <li key={item.notification_id ?? `${item.type}:${item.source_ref.id}`}>
              <Link to={path} onClick={() => open(item, changed)} onAuxClick={({ button }) => button === middleButton && open(item, changed)} className="flex min-h-12 items-center gap-2.5 py-1 text-[0.9375rem] leading-snug hover:bg-soft">
                <span aria-hidden className="size-2 shrink-0 rounded-full bg-care" />
                <span className="flex min-w-0 flex-1 flex-wrap items-center gap-x-2.5">
                  <span className="min-w-0 flex-[1_1_7rem] break-words">{wordsOf(item, now, texts)}</span>
                  <span className="shrink-0 text-xs text-muted">{daysTo(item.created_at, now) === 0 ? t('اليوم', 'Today') : dayName(item.created_at, now)}</span>
                </span>
              </Link>
            </li>
          )
        })}
      </ul>
    </HomeCard>
  )
}

/** The page of a line. Without one of its own it opens the notification list. */
function placeOf({ type, source_ref, circle_id, circle_name, person }: News): Destination {
  // Without its name the circle no longer opens for this person.
  if (circle_id && circle_name && type === 'group_message') return { path: `/circles/${circle_id}/chat`, changed: [] }
  if (circle_id && circle_name && type === 'student_joined_circle') return { path: `/circles/${circle_id}/members`, changed: [['circle', circle_id]] }
  if (person && type === 'private_message') return { path: `/chats/${person.user_id}`, changed: [] }
  return destinationOf({ type: type as Notification['type'], source_ref }) ?? { path: '/notifications', changed: [] }
}

function wordsOf({ type, count, circle_name, person, range, excuse_status, session_starts_at }: News, now: number, texts: HomeTexts): string {
  const { t, name, dayName } = texts
  const messages = texts.count('message', count)
  if (type === 'grade_posted' && range) return t(`وصلت درجة ${texts.range(range)}`, `Grade for ${texts.range(range)}`)
  if (type === 'group_message' && circle_name) return t(`${messages} في ${name(circle_name)}`, `${messages} in ${name(circle_name)}`)
  if (type === 'private_message' && person) return t(`${messages} من ${texts.person(person.display_name)}`, `${messages} from ${texts.person(person.display_name)}`)
  if (type === 'student_joined_circle' && circle_name) return t(`عضو جديد في ${name(circle_name)}`, `New member in ${name(circle_name)}`)
  if (type === 'excuse_decided' && session_starts_at && (excuse_status === 'approved' || excuse_status === 'rejected')) {
    const day = dayName(session_starts_at, now)
    return excuse_status === 'approved'
      ? t(`قُبل عذرك عن جلسة ${day}`, `${day}'s excuse accepted`)
      : t(`لم يُقبل عذرك عن جلسة ${day}`, `${day}'s excuse not accepted`)
  }
  // A type from a newer server has no text of its own here.
  const general = t('إشعار جديد', 'New notification')
  return texts.pick(noticeOf({ type: type as Notification['type'], title: general, body: general }).title)
}
