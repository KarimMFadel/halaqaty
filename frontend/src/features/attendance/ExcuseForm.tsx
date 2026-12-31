import { Lock } from 'lucide-react'
import { useState } from 'react'
import { useLocale } from '@/i18n/locale'
import { Button, TextArea } from '@/ui'
import { hasVisibleCharacter, isValidReason, maxReasonLength, reasonLength, trimReason, type ExcuseRequest } from './excuses'
import { sendErrorText } from './excuseTexts'

export function PrivacyNote({ children }: { children: string }) {
  return <p className="flex items-start gap-2 text-sm text-muted"><Lock className="mt-1 size-4 shrink-0" aria-hidden />{children}</p>
}

export function StudentPrivacy() {
  const { t } = useLocale()
  return <PrivacyNote>{t('لا يقرأ السبب إلا أنت ومعلمو الحلقة ومشرفوها الحاليون.', 'Only you and the circle’s current teachers and supervisors can read the reason.')}</PrivacyNote>
}

interface ExcuseFormProps {
  /** The request being changed, or none for a first excuse. */
  request?: ExcuseRequest
  isSending: boolean
  error: unknown
  onSend: (reason: string) => void
  onCancel: () => void
}

/** Where the student writes the reason. A pending reason can be corrected; after a refusal a new one is written. */
export function ExcuseForm({ request, isSending, error, onSend, onCancel }: ExcuseFormProps) {
  const { t, pick } = useLocale()
  const [text, setText] = useState(request?.status === 'pending' ? (request.reason ?? '') : '')
  const isRejected = request?.status === 'rejected'
  const problem = text === '' || isValidReason(text)
    ? null
    : hasVisibleCharacter(text)
      ? t(`السبب أطول من ${maxReasonLength} حرف.`, `The reason is longer than ${maxReasonLength} characters.`)
      : t('اكتب سببًا ظاهرًا، فالمسافات وحدها لا تكفي.', 'Write a visible reason. Spaces alone are not enough.')
  return (
    <form className="flex flex-col gap-3" onSubmit={(event) => { event.preventDefault(); if (isValidReason(text)) onSend(trimReason(text)) }}>
      <StudentPrivacy />
      <TextArea
        rows={5}
        dir="auto"
        autoComplete="off"
        label={isRejected ? t('التوضيح الجديد', 'New explanation') : t('سبب العذر', 'Reason')}
        hint={`${reasonLength(text)} / ${maxReasonLength}`}
        error={problem}
        readOnly={isSending}
        value={text}
        onChange={(event) => setText(event.target.value)}
      />
      {error != null && <p role="alert" className="text-danger">{pick(sendErrorText(error))}</p>}
      <div className="flex flex-wrap justify-end gap-2">
        <Button variant="text" onClick={onCancel} disabled={isSending}>{t('إلغاء', 'Cancel')}</Button>
        <Button type="submit" busy={isSending} disabled={!isValidReason(text)}>
          {!request ? t('إرسال العذر', 'Send excuse') : isRejected ? t('إرسال التوضيح', 'Send explanation') : t('حفظ التعديل', 'Save changes')}
        </Button>
      </div>
    </form>
  )
}
