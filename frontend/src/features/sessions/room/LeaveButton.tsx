import { useId, useState, type ReactNode } from 'react'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { Button, ConfirmDialog, Dialog } from '@/ui'
import { studentsPresentText } from '../labels'
import { asksBeforeLeaving, liveSession, useLiveSession } from '../liveSession'
import { otherManager, presentPeople } from '../participants'
import { Floating, MenuLine } from './RoomMenu'

interface LeaveButtonProps {
  className: string
  isAbove?: boolean
  children: ReactNode
  /** After the person left. Ending the session keeps them on the room, which then shows that it ended. */
  onLeft?: () => void
}

/**
 * Asks once before leaving, choosing the question by who would stay: the
 * rules of mobile/lib/features/sessions/presentation/room/leave_questions.dart.
 */
export function LeaveButton({ className, isAbove, children, onLeft }: LeaveButtonProps) {
  const { t, pick } = useLocale()
  const titleId = useId()
  const view = useLiveSession()
  const [question, setQuestion] = useState<'leave' | 'end' | { othersLeft: number } | null>(null)
  const close = () => setQuestion(null)
  // The session can end while a question is open, which makes it pointless.
  const asked = asksBeforeLeaving(view) ? question : null
  const staying = view.isModerator ? otherManager(view.participants, view.userId) : null

  const start = async () => {
    if (question) return close()
    const others = await liveSession.othersIfLastManager()
    if (asksBeforeLeaving(liveSession.view)) setQuestion(others === null ? 'leave' : { othersLeft: others })
  }
  const leaveNow = () => {
    close()
    void liveSession.leave()
    onLeft?.()
  }
  const leave = async () => {
    if (!view.isModerator) return leaveNow()
    const others = await liveSession.othersLeftWithoutManager()
    if (others === null) leaveNow()
    else setQuestion({ othersLeft: others })
  }
  const end = () => {
    close()
    void liveSession.endSession()
  }
  const endForEveryone = t('إنهاء الجلسة للجميع', 'End for everyone')
  const leaveOnly = t('مغادرتي فقط', 'Leave only')

  return (
    <div className="relative shrink-0">
      <button type="button" className={className} disabled={view.isDeparting} aria-haspopup="dialog" aria-expanded={asked === 'leave'} onClick={() => void start()}>{children}</button>
      <Floating isOpen={asked === 'leave'} onClose={close} isAbove={isAbove}>
        <div role="alertdialog" aria-labelledby={titleId}>
          <p id={titleId} className="p-3 font-semibold">{t('هل تريد مغادرة الجلسة؟', 'Leave the session?')}</p>
          <MenuLine label={t('البقاء في الحلقة', 'Stay in the circle')} onSelect={close} />
          <MenuLine
            label={view.isModerator ? leaveOnly : t('مغادرة الجلسة', 'Leave the session')}
            detail={staying ? t(`تستمر الحلقة مع ${pick(personName(staying.display_name))}`, `The circle continues with ${pick(personName(staying.display_name))}`) : undefined}
            danger={!view.isModerator}
            disabled={view.isDeparting}
            onSelect={() => void leave()}
          />
          {view.isModerator && <MenuLine label={endForEveryone} danger onSelect={() => setQuestion('end')} />}
        </div>
      </Floating>
      {asked === 'end' && (
        <ConfirmDialog title={t('إنهاء الجلسة للجميع؟', 'End the session for everyone?')} confirm={endForEveryone} danger onClose={close} onConfirm={end}>
          <p>{pick(studentsPresentText(presentPeople(view.participants).filter((person) => person.role === 'student').length))} {t('لن يستطيع أحد الرجوع إليها.', 'Nobody can come back to it.')}</p>
        </ConfirmDialog>
      )}
      {asked !== null && typeof asked === 'object' && (
        <Dialog
          title={t('أنت آخر مسؤول في الجلسة', 'You are the last one in charge')}
          onClose={close}
          actions={
            <>
              <Button variant="text" onClick={close}>{t('إلغاء', 'Cancel')}</Button>
              <Button variant="outlined" onClick={leaveNow}>{leaveOnly}</Button>
              <Button variant="danger" onClick={end}>{endForEveryone}</Button>
            </>
          }
        >
          <p>
            {pick(studentsPresentText(asked.othersLeft))}{' '}
            {asked.othersLeft === 0
              ? t('إذا غادرت دون إنهاء الجلسة فستنتهي تلقائيًا بعد قليل.', 'If you leave without ending the session, it will end by itself shortly.')
              : t('إذا أنهيت الجلسة فلن يستطيع أحد الرجوع إليها. وإذا غادرت وحدك فستستمر بدون معلم أو مشرف.', 'If you end the session, nobody can come back to it. If you only leave, it continues without a teacher or supervisor.')}
          </p>
        </Dialog>
      )}
    </div>
  )
}
