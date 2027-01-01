import { useState } from 'react'
import { useLocale, type Text } from '@/i18n/locale'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card, Dialog, TextArea, toast } from '@/ui'
import { fits, isReportOutdated, reversalNoteLength, writtenLength, type AccountAction, type StaffReport } from './rules'
import { useReversal } from './useDecision'
import { actionTexts, moderationErrorText, reasonTexts } from './words'

/** The reported person's warnings and closures, other reports, and circles. */
export function PersonRecord({ report, onOutdated }: { report: StaffReport; onOutdated: (error: unknown) => void }) {
  const { t } = useLocale()
  const [reversing, setReversing] = useState<AccountAction | null>(null)
  return (
    <Card className="flex flex-col gap-3 p-5">
      <h2 className="font-semibold">{t('سجل الشخص', 'This person’s record')}</h2>
      <div>
        <p>{t('بلاغات أخرى عن هذا الشخص', 'Other reports about this person')}: {report.other_reports}</p>
        <p>{t('الحلقات النشطة التي يملكها', 'Active circles owned')}: {report.owned_circles}</p>
      </div>
      {report.history.length === 0
        ? <p className="text-muted">{t('لا توجد تحذيرات أو إغلاقات.', 'No warnings or closures.')}</p>
        : <ul className="divide-y divide-line border-t border-line">{report.history.map((action) => <Entry key={action.id} action={action} onReverse={() => setReversing(action)} />)}</ul>}
      {reversing && <ReversalDialog action={reversing} onOutdated={onOutdated} onClose={() => setReversing(null)} />}
    </Card>
  )
}

function Entry({ action, onReverse }: { action: AccountAction; onReverse: () => void }) {
  const { t, pick } = useLocale()
  const { dateTime } = useDateTexts()
  const standing = action.reversed_at
    ? `${t('أُلغي هذا القرار', 'Reversed')}: ${dateTime(action.reversed_at)}`
    : !action.counts
      ? t('لم يعد محسوبًا', 'No longer counts')
      : action.expires_at
        ? `${t('محسوب حتى', 'Counts until')}: ${dateTime(action.expires_at)}`
        : t('سارٍ الآن', 'In force')
  return (
    <li className="flex flex-col items-start gap-1 py-3">
      <h3 className="font-semibold">{pick(actionTexts[action.kind])}: {pick(reasonTexts[action.reason])}</h3>
      <p dir="auto" className="whitespace-pre-wrap wrap-anywhere">{action.explanation}</p>
      <p className="text-sm text-muted">{dateTime(action.created_at)}</p>
      {action.from_this_report && <p className="text-sm text-muted">{t('القرار المسجل على هذا البلاغ', 'Decided on this report')}</p>}
      <p className="text-sm text-muted">{standing}</p>
      {action.counts && action.kind in wording && <Button variant="outlined" className="mt-1" onClick={onReverse}>{action.kind === 'warning' ? t('سحب التحذير', 'Withdraw warning') : t('إعادة فتح الحساب', 'Reopen account')}</Button>}
    </li>
  )
}

const wording: Record<AccountAction['kind'], { title: Text; effects: Text[]; confirm: Text }> = {
  warning: {
    title: ['سحب التحذير؟', 'Withdraw the warning?'],
    effects: [['لن يُحسب هذا التحذير بعد الآن.', 'This warning no longer counts.']],
    confirm: ['سحب', 'Withdraw'],
  },
  closure: {
    title: ['إعادة فتح الحساب؟', 'Reopen the account?'],
    effects: [
      ['يمكن للشخص الدخول مرة أخرى، وتعود البلاغات الأخرى عنه إلى المراجعة.', 'The person can sign in again, and the other reports about them are open again for review.'],
      ['تعود الحلقات التي ما زال يملكها إلى العمل فقط إذا لم يكن قد طلب حذف حسابه أو أوقفه مؤقتًا.', 'The circles they still own open again only if they had not asked for deletion or paused the account.'],
      ['إذا طلب الشخص حذف بياناته، فسيبقى موعد المحو كما هو، وعليه أن يستعيد حسابه بنفسه قبل هذا الموعد.', 'If the person asked for deletion, the erasure date stays, and they must restore the account themselves before it.'],
      ['لا يرسل التطبيق إلى الشخص إشعارًا بإعادة الفتح.', 'The app does not notify the person that the account was reopened.'],
    ],
    confirm: ['إعادة الفتح', 'Reopen'],
  },
}

function ReversalDialog({ action, onOutdated, onClose }: { action: AccountAction; onOutdated: (error: unknown) => void; onClose: () => void }) {
  const { t, pick } = useLocale()
  const [note, setNote] = useState('')
  const reverse = useReversal(action.id)
  const { title, effects, confirm } = wording[action.kind]
  const send = () => reverse.mutate(note.trim(), {
    onSuccess: () => {
      toast(t('أُلغي القرار', 'Decision reversed'))
      onClose()
    },
    // The report behind the dialog explains a refusal that cannot be retried.
    onError: (error) => {
      if (!isReportOutdated(error)) return
      onOutdated(error)
      onClose()
    },
  })
  return (
    <Dialog
      title={pick(title)}
      busy={reverse.isPending}
      onClose={onClose}
      actions={
        <>
          <Button variant="text" onClick={onClose} disabled={reverse.isPending}>{t('إلغاء', 'Cancel')}</Button>
          <Button onClick={send} busy={reverse.isPending} disabled={!fits(note, reversalNoteLength)}>{pick(confirm)}</Button>
        </>
      }
    >
      {effects.map((effect) => <p key={effect[1]}>{pick(effect)}</p>)}
      <TextArea
        dir="auto"
        label={t('سبب التراجع', 'Why it is reversed')}
        hint={`${t(`${reversalNoteLength.min} أحرف على الأقل`, `At least ${reversalNoteLength.min} characters`)} · ${writtenLength(note)} / ${reversalNoteLength.max}`}
        value={note}
        onChange={(event) => setNote(event.target.value)}
      />
      {reverse.error && <p role="alert" className="text-danger">{pick(moderationErrorText(reverse.error))}</p>}
    </Dialog>
  )
}
