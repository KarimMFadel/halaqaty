import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { AudioLines, ChevronLeft, CircleCheck, CircleQuestionMark, Clock, Lock, Plus, Radio } from 'lucide-react'
import { Link, useNavigate } from 'react-router'
import { api, unwrap, type Schema } from '@/api/client'
import { ApiError } from '@/api/errors'
import { useCircle, useCircleRole } from '@/features/circles/useCircle'
import { useLocale, type Text } from '@/i18n/locale'
import { useDateTexts } from '@/lib/useDateTexts'
import { useRetryKey } from '@/lib/useRetryKey'
import { Button, cx, EmptyState, LoadError, Loading, SectionTitle, toast } from '@/ui'
import { participantsText } from './labels'
import { roomPath, summaryPath } from './paths'
import { sessionsQuery, useFollowSessions } from './sessionsQuery'

type Session = Schema<'Session'>

const statusTexts: Record<Session['status'], Text> = {
  scheduled: ['جلسة مجدولة', 'Scheduled session'],
  active: ['جلسة نشطة', 'Active session'],
  ended: ['مكتملة', 'Completed'],
}
const statusIcons = { scheduled: Clock, active: Radio, ended: CircleCheck }

/** The sessions of a circle, where staff create one and everyone enters it. */
export function SessionsPage() {
  const { t } = useLocale()
  const circle = useCircle()
  const { isStaff } = useCircleRole()
  const { data, error, refetch } = useQuery(sessionsQuery(circle.id))
  useFollowSessions(circle.id)
  // An old list still shows, but nothing in it may be started.
  const isStale = error !== null && data !== undefined

  if (error instanceof ApiError && error.status === 403) {
    return <EmptyState icon={Lock} title={t('لا تملك صلاحية عرض جلسات هذه الحلقة', 'You do not have permission to view this circle’s sessions')} />
  }
  return (
    <section>
      <SectionTitle action={isStaff && !circle.is_archived && !isStale && data && <CreateSession circleId={circle.id} />}>{t('الجلسات', 'Sessions')}</SectionTitle>
      {circle.is_archived && <p className="mb-3 text-muted">{t('الحلقة مؤرشفة؛ الجلسات متاحة للعرض فقط', 'This circle is archived; sessions are read-only')}</p>}
      {isStale && (
        <div role="alert" className="mb-4 flex flex-wrap items-center justify-between gap-3 text-danger">
          <p>
            {error instanceof ApiError && error.status === 0
              ? t('لا يوجد اتصال حاليًا. تُعرض آخر قائمة جلسات تم تحميلها والإجراءات متوقفة مؤقتًا', 'You are offline. Showing the last loaded sessions; actions are paused')
              : t('تعذر تحميل الجلسات', 'Could not load sessions')}
          </p>
          <Button variant="outlined" onClick={() => void refetch()}>{t('إعادة المحاولة', 'Retry')}</Button>
        </div>
      )}
      {!data && error && <LoadError error={error} title={t('تعذر تحميل الجلسات', 'Could not load sessions')} onRetry={() => void refetch()} />}
      {!data && !error && <Loading label={t('جارٍ تحميل الجلسات...', 'Loading sessions...')} />}
      {data?.length === 0 && (
        <EmptyState
          icon={AudioLines}
          title={t('لا توجد جلسات حاليًا', 'No active sessions right now')}
          hint={isStaff
            ? t('أنشئ جلسة لينضم إليها الطلاب', 'Create a session so students can join')
            : t('سيُنشئ المعلم أو المشرف الجلسة عند الحاجة', 'Your teacher or supervisor will create a session when needed')}
        />
      )}
      {data && data.length > 0 && (
        <ul className="grid gap-3 md:grid-cols-2">
          {data.map((session) => (
            <li key={session.id}>
              <SessionRow session={session} isStaff={isStaff} isEnabled={!isStale && (session.status === 'ended' || (session.status in statusTexts && !circle.is_archived))} />
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}

function CreateSession({ circleId }: { circleId: string }) {
  const { t } = useLocale()
  const navigate = useNavigate()
  const client = useQueryClient()
  const keyFor = useRetryKey()
  const create = useMutation({
    mutationFn: () => unwrap(api.POST('/circles/{circleId}/sessions', { params: { path: { circleId }, header: { 'Idempotency-Key': keyFor(circleId) } }, body: {} })),
    onSuccess: async (session) => {
      await client.invalidateQueries({ queryKey: ['circle', circleId, 'sessions'] })
      void navigate(roomPath(circleId, session.id))
    },
    onError: (error) => {
      keyFor.failed(error)
      toast(t('تعذر إنشاء الجلسة. حاول مرة أخرى', 'Could not create the session. Try again'))
    },
  })
  return <Button icon={Plus} busy={create.isPending} onClick={() => create.mutate()}>{t('إنشاء جلسة', 'Create session')}</Button>
}

function SessionRow({ session, isStaff, isEnabled }: { session: Session; isStaff: boolean; isEnabled: boolean }) {
  const { pick } = useLocale()
  const { dateTime } = useDateTexts()
  const Icon = statusIcons[session.status] ?? CircleQuestionMark
  const isActive = session.status === 'active'
  const content = (
    <>
      <span className={cx('grid size-12 shrink-0 place-items-center rounded-2xl', isActive ? 'bg-primary text-on-primary' : 'bg-soft text-on-soft')}><Icon className="size-6" aria-hidden /></span>
      <span className="min-w-0 flex-1">
        <span className="block font-semibold">{pick(statusTexts[session.status])}</span>
        {session.actual_start && <span className="block text-sm text-muted">{dateTime(session.actual_start)}</span>}
        <span className="block text-sm text-muted">{pick(participantsText(session.participant_count))}</span>
      </span>
      {isEnabled && <ChevronLeft className="flip size-5 shrink-0 text-muted" aria-hidden />}
    </>
  )
  const style = cx('flex h-full min-h-20 items-center gap-4 rounded-xl border bg-surface p-4', isActive ? 'border-primary' : 'border-line')
  if (!isEnabled) return <div className={cx(style, 'opacity-60')}>{content}</div>
  return <Link to={session.status === 'ended' ? summaryPath(session.circle_id, session.id, isStaff) : roomPath(session.circle_id, session.id)} className={cx(style, 'hover:border-primary hover:bg-soft')}>{content}</Link>
}
