import { useQuery } from '@tanstack/react-query'
import { CircleCheck } from 'lucide-react'
import { useState, type ReactNode } from 'react'
import { useParams } from 'react-router'
import { isUnavailable } from '@/features/progress/queries'
import { RetryNote, StatusChip, Unavailable } from '@/features/progress/parts'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card, ConfirmDialog, Loading, LoadError, PageHeader, toast } from '@/ui'
import { BreachDialog } from './BreachDialog'
import { PersonRecord } from './PersonRecord'
import { reportQuery } from './queries'
import { ReportedMessage } from './ReportedMessage'
import { decisionsFor, isReportOutdated, type StaffReport } from './rules'
import { StaffOnly } from './StaffOnly'
import { useDecision } from './useDecision'
import { decisionRecorded, moderationErrorText, outcomeTexts, reasonTexts, reporterRoleText, targetTexts } from './words'

/** One report with everything app staff need to decide it. */
export function ReportPage() {
  const { reportId = '' } = useParams()
  return <StaffOnly><Report key={reportId} reportId={reportId} /></StaffOnly>
}

function Report({ reportId }: { reportId: string }) {
  const { t, pick } = useLocale()
  const { data: report, error, isPending, refetch } = useQuery(reportQuery(reportId))
  /** Why the last action was refused, kept while the report shows what changed. */
  const [refusal, setRefusal] = useState<unknown>(null)
  const header = <PageHeader title={t('مراجعة البلاغ', 'Review report')} back="/staff/reports" />
  if (isPending) return <>{header}<Loading label={t('جارٍ تحميل البلاغ...', 'Loading the report...')} /></>
  if (isUnavailable(error)) return <>{header}<Unavailable title={t('هذا البلاغ غير متاح', 'This report is not available')} /></>
  if (!report) return <>{header}<LoadError error={error} onRetry={() => void refetch()} /></>
  return (
    <>
      {header}
      {error && <RetryNote message={t('تعذر تحديث البلاغ.', 'Could not refresh the report.')} onRetry={() => void refetch()} />}
      {refusal != null && <p role="alert" className="mb-4 rounded-xl border border-danger px-4 py-3 text-danger">{pick(moderationErrorText(refusal))}</p>}
      <div className="grid items-start gap-4 lg:grid-cols-2">
        <div className="flex min-w-0 flex-col gap-4">
          <Facts report={report} />
          {(report.target === 'message' || report.message) && <ReportedMessage report={report} />}
        </div>
        <div className="flex min-w-0 flex-col gap-4">
          <PersonRecord report={report} onOutdated={setRefusal} />
          <Decisions report={report} onStart={() => setRefusal(null)} onOutdated={setRefusal} />
        </div>
      </div>
    </>
  )
}

function Fact({ name, detail, children }: { name: string; detail?: string; children: ReactNode }) {
  return (
    <div>
      <dt className="text-sm text-muted">{name}</dt>
      <dd><span className="font-semibold">{children}</span>{detail && <span className="block text-sm text-muted">{detail}</span>}</dd>
    </div>
  )
}

/** Who reported whom, and why. */
function Facts({ report }: { report: StaffReport }) {
  const { t, pick } = useLocale()
  const { dateTime } = useDateTexts()
  return (
    <Card className="flex flex-col gap-3 p-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="font-semibold">{pick(targetTexts[report.target])}</h2>
        {report.outcome && <StatusChip label={{ icon: CircleCheck, text: outcomeTexts[report.outcome] }} />}
      </div>
      <dl className="grid gap-3 sm:grid-cols-2">
        <Fact name={t('المبلَّغ عنه', 'Reported person')}><bdi>{pick(personName(report.reported.display_name ?? ''))}</bdi></Fact>
        <Fact name={t('صاحب البلاغ', 'Reported by')} detail={pick(reporterRoleText(report.reporter_role))}><bdi>{pick(personName(report.reporter && (report.reporter.display_name ?? '')))}</bdi></Fact>
        <Fact name={t('السبب', 'Reason')}>{pick(reasonTexts[report.reason])}</Fact>
        <Fact name={t('تاريخ البلاغ', 'Sent')}>{dateTime(report.created_at)}</Fact>
        {report.reviewed_at && <Fact name={t('تاريخ المراجعة', 'Reviewed')}>{dateTime(report.reviewed_at)}</Fact>}
      </dl>
      {report.note && (
        <div>
          <p className="text-sm text-muted">{t('ملاحظة صاحب البلاغ', 'Reporter’s note')}</p>
          <p dir="auto" className="whitespace-pre-wrap wrap-anywhere">{report.note}</p>
        </div>
      )}
    </Card>
  )
}

function Decisions({ report, onStart, onOutdated }: { report: StaffReport; onStart: () => void; onOutdated: (error: unknown) => void }) {
  const { t, pick } = useLocale()
  const [asking, setAsking] = useState<'breach' | 'dismiss' | 'remove' | null>(null)
  const decide = useDecision(report.id)
  const offers = decisionsFor(report)
  const ask = (question: NonNullable<typeof asking>) => {
    onStart()
    decide.reset()
    setAsking(question)
  }
  const close = () => setAsking(null)
  const send = (decision: 'dismiss' | 'remove') => decide.mutate({ decision, remove_message: false }, {
    onSuccess: () => {
      toast(pick(decisionRecorded))
      close()
    },
    onError: (error) => {
      if (!isReportOutdated(error)) return
      onOutdated(error)
      close()
    },
  })
  const confirmProps = { busy: decide.isPending, error: decide.error && pick(moderationErrorText(decide.error)), onClose: close }
  const name = `\u2068${pick(personName(report.reported.display_name ?? ''))}\u2069`
  return (
    <>
      {offers.dismiss && !offers.breach && <p>{t('لا يمكن تحذير هذا الشخص أو إغلاق حسابه، لأنه من مسؤولي التطبيق أو لأن حسابه مغلق بالفعل.', 'This person cannot be warned or closed, because they are app staff or the account is already closed.')}</p>}
      <div className="flex flex-wrap gap-3 empty:hidden">
        {offers.breach && <Button onClick={() => ask('breach')}>{t('تحذير أو إغلاق الحساب', 'Warn or close account')}</Button>}
        {offers.remove && <Button variant="outlined" className="border-danger! text-danger!" onClick={() => ask('remove')}>{t('حذف الرسالة', 'Remove the message')}</Button>}
        {offers.dismiss && <Button variant="outlined" onClick={() => ask('dismiss')}>{t('لا توجد مخالفة', 'No breach')}</Button>}
      </div>
      {asking === 'breach' && <BreachDialog report={report} onOutdated={onOutdated} onClose={close} />}
      {asking === 'dismiss' && (
        <ConfirmDialog title={t('إنهاء البلاغ دون مخالفة؟', 'End the report with no breach?')} confirm={t('إنهاء البلاغ', 'End report')} onConfirm={() => send('dismiss')} {...confirmProps}>
          <p>{t(`لن يصل إلى ${name} أي إشعار. لا يمكن تغيير هذا القرار.`, `${name} is not told. This decision cannot be changed.`)}</p>
        </ConfirmDialog>
      )}
      {asking === 'remove' && (
        <ConfirmDialog danger title={t('حذف الرسالة؟', 'Remove the message?')} confirm={t('حذف الرسالة', 'Remove the message')} onConfirm={() => send('remove')} {...confirmProps}>
          <p>{t('ستُحذف الرسالة لدى الجميع، ولا يمكن استرجاعها.', 'The message is deleted for everyone and cannot be restored.')}</p>
        </ConfirmDialog>
      )}
    </>
  )
}
