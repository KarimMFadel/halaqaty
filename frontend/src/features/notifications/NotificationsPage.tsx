import { useInfiniteQuery, useQuery, useQueryClient } from '@tanstack/react-query'
import { BellOff, CheckCheck, ChevronLeft, Settings } from 'lucide-react'
import { useNavigate } from 'react-router'
import { NextPage, RetryNote, RowList } from '@/features/progress/parts'
import { useLocale } from '@/i18n/locale'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, cx, EmptyState, LinkButton, Loading, LoadError, PageHeader, toast } from '@/ui'
import { destinationOf, type Notification } from './destination'
import { noticeOf } from './notices'
import { historyQuery, unreadQuery, useMarkRead } from './queries'

/** The notices of the last 30 days, newest first. */
export function NotificationsPage() {
  const { t } = useLocale()
  const query = useInfiniteQuery(historyQuery)
  const { data: unread = 0 } = useQuery(unreadQuery)
  const readAll = useMarkRead()
  const notices = query.data?.pages.flatMap((page) => page.items) ?? []
  const failed = t('حدث خطأ في الإشعارات. حدّث القائمة للتحقق من حالتها.', 'Something went wrong with notifications. Refresh the list to check its current state.')
  return (
    <div className="mx-auto max-w-3xl">
      <PageHeader
        title={t('الإشعارات', 'Notifications')}
        actions={
          <>
            <Button variant="text" icon={CheckCheck} disabled={unread === 0} busy={readAll.isPending} onClick={() => readAll.mutate(undefined, { onError: () => toast(failed) })}>{t('تحديد الكل كمقروء', 'Mark all read')}</Button>
            <LinkButton variant="text" icon={Settings} to="/notification-settings">{t('إعدادات الإشعارات', 'Notification settings')}</LinkButton>
          </>
        }
      />
      {query.isPending && <Loading label={t('جارٍ تحميل الإشعارات...', 'Loading notifications...')} />}
      {query.error && !query.data && <LoadError error={query.error} title={t('تعذّر تحميل الإشعارات', 'Could not load notifications')} onRetry={() => void query.refetch()} />}
      {query.isRefetchError && <RetryNote message={failed} onRetry={() => void query.refetch()} />}
      {query.data && notices.length === 0 && (
        <EmptyState icon={BellOff} title={t('لا توجد إشعارات بعد', 'No notifications yet')} hint={t('ستظهر الإشعارات هنا عند نشاط حلقاتك.', 'Notifications will appear here as your circles act.')} />
      )}
      {notices.length > 0 && (
        <RowList>
          {notices.map((notice) => <NoticeRow key={notice.id} notice={notice} />)}
        </RowList>
      )}
      <NextPage query={query} />
    </div>
  )
}

/** Marks the notice as read, then opens what it is about. A notice without a page is only marked. */
function NoticeRow({ notice }: { notice: Notification }) {
  const { t, pick } = useLocale()
  const { dateTime } = useDateTexts()
  const navigate = useNavigate()
  const client = useQueryClient()
  const markRead = useMarkRead()
  const { icon: Icon, title, body } = noticeOf(notice)
  const destination = destinationOf(notice)
  const open = async () => {
    if (markRead.isPending) return
    if (!notice.is_read) {
      try {
        await markRead.mutateAsync(notice.id)
      } catch {
        toast(t('تعذّر فتح الإشعار. حاول مجدداً.', 'Could not open notification. Try again.'))
        return
      }
    }
    if (!destination) return
    for (const queryKey of destination.changed) void client.invalidateQueries({ queryKey })
    void navigate(destination.path)
  }
  return (
    <li>
      <button type="button" onClick={() => void open()} aria-busy={markRead.isPending} className={cx('flex w-full items-start gap-3 px-4 py-3 text-start hover:bg-soft', !destination && notice.is_read && 'cursor-default hover:bg-transparent')}>
        <span className={cx('mt-1 grid size-10 shrink-0 place-items-center rounded-xl', notice.is_read ? 'bg-surface-variant text-muted' : 'bg-soft text-on-soft')}><Icon className="size-5" aria-hidden /></span>
        <span className="min-w-0 flex-1">
          <span className="flex items-center gap-2">
            <span className={notice.is_read ? 'text-ink' : 'font-semibold'}>{pick(title)}</span>
            {!notice.is_read && <span role="img" aria-label={t('غير مقروء', 'Unread')} className="size-2.5 shrink-0 rounded-full bg-primary" />}
          </span>
          <span className="block text-muted">{pick(body)}</span>
          <span className="block text-sm text-muted">{dateTime(notice.created_at)}</span>
        </span>
        {destination && <ChevronLeft className="flip mt-3 size-5 shrink-0 text-muted" aria-hidden />}
      </button>
    </li>
  )
}
