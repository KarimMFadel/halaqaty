import { useId, useState } from 'react'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { Button, Checkbox, ConfirmDialog, Dialog, TextArea, toast } from '@/ui'
import { canCloseFor, explanationLength, fits, hasRemovableMessage, isReportOutdated, isSerious, writtenLength, type Reason, type StaffReport } from './rules'
import { useDecision } from './useDecision'
import { decisionRecorded, moderationErrorText, reasonTexts } from './words'

/** The reason and explanation of a breach, then a warning or a closure. */
export function BreachDialog({ report, onOutdated, onClose }: { report: StaffReport; onOutdated: (error: unknown) => void; onClose: () => void }) {
  const { t, pick } = useLocale()
  const reasonGroup = useId()
  const [reason, setReason] = useState<Reason | null>(null)
  const [explanation, setExplanation] = useState('')
  const [removesMessage, setRemovesMessage] = useState(false)
  const [wasTried, setWasTried] = useState(false)
  const [isClosing, setClosing] = useState(false)
  const decide = useDecision(report.id)
  const name = pick(personName(report.reported.display_name ?? ''))
  const canRemove = hasRemovableMessage(report)
  const canClose = canCloseFor(report, reason)

  const isComplete = reason !== null && fits(explanation, explanationLength)
  const continueWith = (step: () => void) => {
    setWasTried(true)
    if (isComplete) step()
  }
  const send = (decision: 'warn' | 'close') => {
    if (reason === null) return
    decide.mutate({ decision, reason, explanation: explanation.trim(), remove_message: canRemove && removesMessage }, {
      onSuccess: () => {
        toast(pick(decisionRecorded))
        onClose()
      },
      onError: (error) => {
        setClosing(false)
        if (!isReportOutdated(error)) return
        // The report itself shows what changed, and why this was refused.
        onOutdated(error)
        onClose()
      },
    })
  }

  if (isClosing) {
    const circles = report.owned_circles
    return (
      <ConfirmDialog danger title={t(`إغلاق حساب \u2068${name}\u2069؟`, `Close the account of \u2068${name}\u2069?`)} confirm={t('إغلاق الحساب', 'Close account')} busy={decide.isPending} onConfirm={() => send('close')} onClose={() => setClosing(false)}>
        <p>{t('سيُسجَّل خروج هذا الشخص من كل أجهزته، ولن يمكنه الدخول مرة أخرى.', 'They are signed out on every device and cannot sign in again.')}</p>
        {circles > 0 && <p>{t(`الحلقات النشطة التي يملكها هذا الشخص وستُؤرشف: ${circles}.`, `The ${circles} active ${circles === 1 ? 'circle they own is' : 'circles they own are'} archived.`)}</p>}
        {canRemove && removesMessage && <p>{t('تُحذف لدى الجميع الرسائل المبلَّغ عنها في كل البلاغات المفتوحة عن هذا الشخص، ولا تعيدها إعادة فتح الحساب.', 'The reported messages in all open reports about this person are deleted for everyone, and reopening the account does not bring them back.')}</p>}
        <p>{t('يمكن إعادة فتح الحساب ما لم تُمحَ بياناته.', 'The account can be reopened until its data is erased.')}</p>
      </ConfirmDialog>
    )
  }
  return (
    <Dialog
      title={t('تأكيد مخالفة', 'Confirm a breach')}
      busy={decide.isPending}
      onClose={onClose}
      actions={
        <>
          <Button variant="outlined" className="border-danger! text-danger!" disabled={decide.isPending || !canClose} onClick={() => continueWith(() => setClosing(true))}>{t('إغلاق الحساب', 'Close account')}</Button>
          <Button busy={decide.isPending} onClick={() => continueWith(() => send('warn'))}>{t('إرسال تحذير', 'Send a warning')}</Button>
        </>
      }
    >
      <p className="font-semibold"><bdi>{name}</bdi></p>
      <fieldset disabled={decide.isPending}>
        <legend className="mb-1 text-sm font-semibold">{t('سبب المخالفة', 'Reason')}</legend>
        <div className="grid sm:grid-cols-2">
          {(Object.keys(reasonTexts) as Reason[]).map((option) => (
            <label key={option} className="flex min-h-12 cursor-pointer items-center gap-3">
              <input type="radio" name={reasonGroup} checked={reason === option} onChange={() => setReason(option)} className="size-5 shrink-0 accent-primary" />
              <span>{pick(reasonTexts[option])}{isSerious(option) && <span className="block text-sm text-muted">{t('سبب خطير', 'Serious')}</span>}</span>
            </label>
          ))}
        </div>
      </fieldset>
      <TextArea
        rows={4}
        dir="auto"
        disabled={decide.isPending}
        label={t('الشرح', 'Explanation')}
        hint={<>{t('يقرأ الشخص هذا النص كما هو. لا تذكر فيه من أرسل البلاغ.', 'The person reads this as you write it. Do not say who reported them.')} <span dir="ltr">{writtenLength(explanation)} / {explanationLength.max}</span></>}
        value={explanation}
        onChange={(event) => setExplanation(event.target.value)}
      />
      {canRemove && (
        <div>
          <Checkbox label={t('حذف الرسالة من المحادثة أيضًا', 'Also remove the message from the chat')} checked={removesMessage} disabled={decide.isPending} onChange={(event) => setRemovesMessage(event.target.checked)} />
          <p className="text-sm text-muted">{t('عند إغلاق الحساب تُحذف الرسائل في كل البلاغات المفتوحة عن هذا الشخص.', 'Closing the account removes the messages in all open reports about this person.')}</p>
        </div>
      )}
      {!canClose && <p className="text-sm text-muted">{t('يُتاح إغلاق الحساب عند التكرار بعد تحذير سارٍ يسبق ما حدث، أو لسبب خطير.', 'Closing is available for a repeat after a warning in force from before this happened, or for a serious reason.')}</p>}
      {wasTried && !isComplete && (
        <p role="alert" className="text-danger">
          {writtenLength(explanation) > explanationLength.max
            ? t(`الشرح أطول من ${explanationLength.max} حرف.`, `The explanation is longer than ${explanationLength.max} characters.`)
            : t(`اختر السبب واكتب شرحًا من ${explanationLength.min} أحرف على الأقل.`, `Choose a reason and write at least ${explanationLength.min} characters.`)}
        </p>
      )}
      {decide.error && <p role="alert" className="text-danger">{pick(moderationErrorText(decide.error))}</p>}
    </Dialog>
  )
}
