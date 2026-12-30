import { useInfiniteQuery } from '@tanstack/react-query'
import { ChevronLeft, FileCheck2 } from 'lucide-react'
import { Link, useSearchParams } from 'react-router'
import { useCircle } from '@/features/circles/useCircle'
import { useReloadOnNotice } from '@/features/circles/useReloadOnNotice'
import { NextPage, RetryNote, RowList } from '@/features/progress/parts'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { EmptyState, Loading, LoadError, PersonInitial, SectionTitle, TabBar, tabClass } from '@/ui'
import { ExcuseChip, excuseStatuses } from './ExcuseChip'
import { targetInAddress, type ExcuseRequest, type ExcuseStatus } from './excuses'
import { NewExcuse } from './NewExcuse'
import { circleExcusesQuery } from './queries'

const statuses: readonly ExcuseStatus[] = ['pending', 'approved', 'rejected']

/** The excuses of a circle by status. An address that names a session opens the student's excuse for it instead. */
export function CircleExcusesPage() {
  const { t, pick } = useLocale()
  const circle = useCircle()
  const [params, setParams] = useSearchParams()
  const target = targetInAddress(params)
  if (target) return <NewExcuse circleId={circle.id} circleName={circle.name ?? ''} target={target} />
  const status = statuses.find((known) => known === params.get('status')) ?? 'pending'
  return (
    <>
      <SectionTitle>{t('أعذار الحلقة', 'Circle excuses')}</SectionTitle>
      {circle.is_archived && <p className="mb-3 text-muted">{t('الحلقة مؤرشفة، فالأعذار للقراءة فقط.', 'The circle is archived, so its excuses are read-only.')}</p>}
      <TabBar label={t('حالة العذر', 'Excuse status')}>
        {statuses.map((option) => (
          <button key={option} type="button" aria-current={option === status ? 'page' : undefined} className={tabClass(option === status)} onClick={() => setParams({ status: option }, { replace: true })}>
            {pick(excuseStatuses[option].text)}
          </button>
        ))}
      </TabBar>
      <div className="mt-4 flex flex-col gap-3"><ExcuseList key={status} circleId={circle.id} status={status} /></div>
    </>
  )
}

function ExcuseList({ circleId, status }: { circleId: string; status: ExcuseStatus }) {
  const { t } = useLocale()
  const query = useInfiniteQuery(circleExcusesQuery(circleId, status))
  useReloadOnNotice(() => void query.refetch())
  if (query.isPending) return <Loading label={t('جارٍ تحميل الأعذار...', 'Loading excuses...')} />
  if (!query.data) return <LoadError error={query.error} onRetry={() => void query.refetch()} />
  const requests = query.data.pages.flatMap((page) => page.data)
  const open = requests.filter((request) => request.is_applicable)
  // Closed requests come last, so they wait until everything is loaded.
  const closed = query.hasNextPage ? [] : requests.filter((request) => !request.is_applicable)
  return (
    <>
      {query.isRefetchError && <RetryNote message={t('تعذر تحديث الأعذار.', 'Could not refresh the excuses.')} onRetry={() => void query.refetch()} />}
      {open.length === 0 && !query.hasNextPage && (
        <EmptyState
          icon={FileCheck2}
          title={status === 'pending' ? t('لا توجد أعذار تنتظر المراجعة', 'No excuses to review') : t('لا توجد أعذار هنا', 'No excuses here')}
          hint={t('ستظهر أعذار الطلاب هنا بعد إرسالها.', 'Students’ excuses appear here once they are sent.')}
        />
      )}
      <ExcuseRows requests={open} />
      <NextPage query={query} />
      {closed.length > 0 && (
        <>
          <h3 className="mt-3 font-semibold">{t('طلبات مغلقة', 'Closed requests')}</h3>
          <ExcuseRows requests={closed} />
        </>
      )}
    </>
  )
}

/** Requests without their reasons, which only the page of one request shows. */
function ExcuseRows({ requests }: { requests: ExcuseRequest[] }) {
  const { t, pick } = useLocale()
  const { dateTime } = useDateTexts()
  if (requests.length === 0) return null
  return (
    <RowList>
      {requests.map((request) => {
          const name = pick(personName(request.student_name))
          return (
            <li key={request.id}>
              <Link to={`/excuses/${request.id}`} className="flex items-center gap-3 px-4 py-3 hover:bg-soft">
                <PersonInitial name={name} />
                <span className="grid min-w-0 flex-1 gap-1 sm:grid-cols-[1fr_1fr] sm:items-center">
                  <span className="font-semibold">{name}</span>
                  <span className="text-sm text-muted">{request.starts_at ? dateTime(request.starts_at) : t('جلسة لم تبدأ بعد', 'A session that has not started')}</span>
                </span>
                <ExcuseChip status={request.status} isApplicable={request.is_applicable} />
                <ChevronLeft className="flip size-5 shrink-0 text-muted" aria-hidden />
              </Link>
            </li>
          )
        })}
    </RowList>
  )
}
