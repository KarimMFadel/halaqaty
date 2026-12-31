import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { CalendarClock, ShieldCheck } from 'lucide-react'
import { api, unwrap, type Schema } from '@/api/client'
import { ApiError } from '@/api/errors'
import { RetryNote } from '@/features/progress/parts'
import { useLocale } from '@/i18n/locale'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card, EmptyState, Loading, LoadError, PageHeader } from '@/ui'
import { warningsQuery } from './queries'
import { moderationErrorText, reasonTexts } from './words'

type Warning = Schema<'AccountWarningList'>['data'][number]

/** The person's own warnings that still count. */
export function WarningsPage() {
  const { t } = useLocale()
  const { data: warnings, error, refetch, isPending } = useQuery({ ...warningsQuery, staleTime: 0 })
  return (
    <div className="mx-auto max-w-3xl">
      <PageHeader title={t('تحذير على حسابك', 'Warning on your account')} back="/profile" />
      {isPending && <Loading label={t('جارٍ التحميل...', 'Loading...')} />}
      {error && (warnings
        ? <RetryNote message={t('تعذر تحديث الصفحة.', 'Could not refresh the page.')} onRetry={() => void refetch()} />
        : <LoadError error={error} onRetry={() => void refetch()} />)}
      {warnings?.length === 0 && <EmptyState icon={ShieldCheck} title={t('لا توجد تحذيرات على حسابك', 'Your account has no warnings')} hint={t('لا يلزمك أي إجراء.', 'You do not need to do anything.')} />}
      {warnings && warnings.length > 0 && (
        <div className="flex flex-col gap-4">
          {warnings.map((warning) => <WarningCard key={warning.id} warning={warning} />)}
          <p>{t('إذا كان القرار غير صحيح في رأيك، فيمكنك الاعتراض عليه بمراسلة فريق حلقتي خلال 30 يومًا من تاريخه.', 'If you think this decision is wrong, you can object by writing to the Halaqaty team within 30 days of its date.')}</p>
          <p className="text-sm text-muted">{t('لا يرى هذه الصفحة إلا أنت ومسؤولو التطبيق.', 'Only you and app staff can see this.')}</p>
        </div>
      )}
    </div>
  )
}

function WarningCard({ warning }: { warning: Warning }) {
  const { t, pick } = useLocale()
  const { date, dateTime } = useDateTexts()
  const client = useQueryClient()
  const reload = () => client.invalidateQueries({ queryKey: warningsQuery.queryKey })
  const acknowledge = useMutation({
    mutationFn: () => unwrap(api.POST('/users/me/warnings/{warningId}/acknowledgement', { params: { path: { warningId: warning.id } } })),
    onSuccess: reload,
    // The warning was withdrawn or no longer counts.
    onError: (error) => { if (error instanceof ApiError && error.status === 404) void reload() },
  })
  const expiresAt = date(warning.expires_at, { withYear: true })
  const circles = warning.owned_circles
  return (
    <Card className="flex flex-col gap-3 p-5">
      <h2 className="text-lg font-semibold">{pick(reasonTexts[warning.reason])}</h2>
      <p dir="auto" className="whitespace-pre-wrap wrap-anywhere">{warning.explanation}</p>
      <p className="text-sm text-muted">{t('تاريخ التحذير', 'Warning date')}: {date(warning.created_at, { withYear: true })}</p>
      <p className="flex items-center gap-3 rounded-xl bg-gold px-4 py-3 font-semibold text-on-gold"><CalendarClock className="size-5 shrink-0" aria-hidden />{t(`يتوقف احتساب هذا التحذير في ${expiresAt}.`, `This warning stops counting on ${expiresAt}.`)}</p>
      <p>{t('إذا ارتكبت أي مخالفة أخرى قبل هذا التاريخ فقد يُغلق حسابك.', 'If you break the rules again in any way before then, your account may be closed.')}</p>
      {circles > 0 && (
        <p>{t(`إذا أُغلق حسابك فستُؤرشف الحلقات النشطة التي تملكها، وعددها الآن: ${circles}.`, `If your account is closed, the ${circles} active ${circles === 1 ? 'circle you own is' : 'circles you own are'} archived.`)}</p>
      )}
      {acknowledge.error && <p role="alert" className="text-danger">{pick(moderationErrorText(acknowledge.error))}</p>}
      {warning.acknowledged_at
        ? <p role="status" className="text-sm text-muted">{t('أكدت القراءة', 'You confirmed reading this')}: {dateTime(warning.acknowledged_at)}</p>
        : <Button className="self-start" busy={acknowledge.isPending} onClick={() => acknowledge.mutate()}>{t('قرأت التحذير', 'I have read this')}</Button>}
    </Card>
  )
}
