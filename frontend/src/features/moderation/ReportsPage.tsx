import { useInfiniteQuery } from '@tanstack/react-query'
import { ChevronLeft, CircleCheck, Flag, GraduationCap } from 'lucide-react'
import { Link, useSearchParams } from 'react-router'
import type { Schema } from '@/api/client'
import { isUnavailable } from '@/features/progress/queries'
import { NextPage, RetryNote, RowList, StatusChip, Unavailable } from '@/features/progress/parts'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { EmptyState, Loading, LoadError, PageHeader, PersonInitial, TabBar, tabClass } from '@/ui'
import { reportsQuery } from './queries'
import type { ReportTab } from './rules'
import { StaffOnly } from './StaffOnly'
import { outcomeTexts, reasonTexts, sentByTexts, targetTexts } from './words'

/** The reports waiting for app staff, and the ones already reviewed. */
export function ReportsPage() {
  const { t } = useLocale()
  const [params, setParams] = useSearchParams()
  const tab: ReportTab = params.get('status') === 'reviewed' ? 'reviewed' : 'open'
  const option = (value: ReportTab, label: string) => (
    <button type="button" aria-current={tab === value ? 'page' : undefined} className={tabClass(tab === value)} onClick={() => setParams({ status: value }, { replace: true })}>{label}</button>
  )
  return (
    <StaffOnly>
      <PageHeader title={t('البلاغات', 'Reports')} back="/profile" />
      <TabBar label={t('حالة البلاغ', 'Report status')}>
        {option('open', t('للمراجعة', 'Open'))}
        {option('reviewed', t('تمت مراجعتها', 'Reviewed'))}
      </TabBar>
      <div className="mt-4"><ReportList key={tab} tab={tab} /></div>
    </StaffOnly>
  )
}

function ReportList({ tab }: { tab: ReportTab }) {
  const { t } = useLocale()
  const query = useInfiniteQuery(reportsQuery(tab))
  if (query.isPending) return <Loading label={t('جارٍ تحميل البلاغات...', 'Loading the reports...')} />
  if (isUnavailable(query.error)) return <Unavailable />
  if (!query.data) return <LoadError error={query.error} onRetry={() => void query.refetch()} />
  const reports = query.data.pages.flatMap((page) => page.data)
  return (
    <>
      {query.isRefetchError && <RetryNote message={t('تعذر تحديث البلاغات.', 'Could not refresh the reports.')} onRetry={() => void query.refetch()} />}
      {reports.length === 0 && !query.hasNextPage && (tab === 'open'
        ? <EmptyState icon={Flag} title={t('لا توجد بلاغات تنتظر المراجعة', 'No reports to review')} hint={t('يصلك إشعار عند وصول بلاغ جديد.', 'You get a notification when a report arrives.')} />
        : <EmptyState icon={Flag} title={t('لا توجد بلاغات مُراجَعة بعد', 'No reviewed reports yet')} hint={t('تظهر البلاغات هنا بعد تسجيل القرار.', 'Reports appear here once a decision is recorded.')} />)}
      {reports.length > 0 && <RowList>{reports.map((report) => <ReportRow key={report.id} report={report} />)}</RowList>}
      <NextPage query={query} />
    </>
  )
}

function ReportRow({ report }: { report: Schema<'StaffReportSummary'> }) {
  const { pick } = useLocale()
  const { dateTime } = useDateTexts()
  const name = pick(personName(report.reported.display_name ?? ''))
  const role = report.reporter_role
  return (
    <li>
      <Link to={`/staff/reports/${report.id}`} className="flex items-center gap-3 px-4 py-3 hover:bg-soft">
        <PersonInitial name={name} />
        <span className="grid min-w-0 flex-1 gap-x-4 gap-y-1 md:grid-cols-[1.2fr_1fr_1fr] md:items-center">
          <span><span className="block font-semibold"><bdi>{name}</bdi></span><span className="block">{pick(reasonTexts[report.reason])}</span></span>
          <span className="text-sm text-muted"><span className="block">{pick(targetTexts[report.target])}</span><span className="block">{dateTime(report.created_at)}</span></span>
          <span className="flex flex-wrap gap-2 md:justify-end">
            {(role === 'teacher' || role === 'supervisor') && <StatusChip label={{ icon: GraduationCap, text: sentByTexts[role] }} tone={report.outcome ? 'soft' : 'gold'} />}
            {report.outcome && <StatusChip label={{ icon: CircleCheck, text: outcomeTexts[report.outcome] }} />}
          </span>
        </span>
        <ChevronLeft className="flip size-5 shrink-0 text-muted" aria-hidden />
      </Link>
    </li>
  )
}
