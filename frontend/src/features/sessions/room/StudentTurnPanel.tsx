import { useEffect, useState } from 'react'
import { rangeText, type AyahRange } from '@/features/progress/quran'
import { useLocale, type Text } from '@/i18n/locale'
import { Button, cx } from '@/ui'
import type { QueueEntry } from '../events'
import { gradeText, studentTurnWords } from '../labels'
import { liveSession, type LiveView } from '../liveSession'
import type { OptOutAnswer } from '../queueStore'
import { currentTurn, isUpNow, orderedEntries, studentTurn, type StudentTurn } from '../turns'
import { OrderRow } from './OrderRow'
import { QueueStatusLine } from './QueueStatusLine'

const optOutNotes: Partial<Record<OptOutAnswer, Text>> = {
  pending: ['اعتذارك بانتظار موافقة المعلم', 'Waiting for the teacher to answer your request'],
  declined: ['يبقى دورك محفوظًا لك', 'Your turn stays saved for you'],
  autoApproved: ['تم اعتماد الاعتذار تلقائيًا', 'Accepted automatically'],
}

/** Whether an answer still says something about the turn: a finished one keeps nothing. */
function showsOptOut(turn: StudentTurn, answer: OptOutAnswer | null) {
  switch (turn.entry?.status) {
    case 'completed':
    case 'skipped': return false
    case 'opted_out': return answer === 'approved' || answer === 'autoApproved'
    case 'reciting': return answer === 'declined'
    default: return turn.canAskToSkip || answer !== null
  }
}

/** The student's view of the round: their own turn, and the order. */
export function StudentTurnPanel({ view, due }: { view: LiveView; due: AyahRange | null }) {
  const { t, pick, language } = useLocale()
  const state = view.queue
  const queue = state?.queue ?? null
  const isReady = view.status === 'connected' && state?.status === 'ready'
  const isEmpty = state?.status === 'ready' && !queue?.entries.length
  const turn = studentTurn(isEmpty ? null : queue, view.userId)
  const { title, detail } = studentTurnWords(turn, isReady ? view.isMicrophoneOn : null)
  const isNow = isUpNow(turn)
  const hasOptOut = !isEmpty && showsOptOut(turn, state?.optOut ?? null)
  const note = hasOptOut && state?.optOut ? optOutNotes[state.optOut] : undefined
  const current = currentTurn(queue)

  const gradeLine = ({ grade, grade_notes: notes }: QueueEntry) =>
    [grade && pick(gradeText[grade]), notes && t(`ملاحظة: ${notes}`, `Note: ${notes}`)].filter(Boolean).join(' · ')
  return (
    <>
      <QueueStatusLine state={state} />
      {(isEmpty || (queue && state?.status !== 'ended')) && (
        <div className={cx('mb-4 rounded-2xl px-4 py-3', isNow ? 'bg-gold text-on-gold' : 'border border-line bg-surface')}>
          <p role="status" className="text-lg font-semibold">{pick(title)}</p>
          {detail && <p>{pick(detail)}</p>}
          {due && isNow && <p>{t('واجبك', 'Your assignment')}: {rangeText(due, language)}</p>}
          {note && <p role="status">{pick(note)}</p>}
        </div>
      )}
      {queue && queue.entries.length > 0 && (
        <>
          <h2 className="font-semibold">{t('ترتيب التلاوة', 'Recitation order')}</h2>
          <ol>
            {orderedEntries(queue).map((entry) => {
              const isMine = entry.id === turn.entry?.id
              const canAsk = isMine && hasOptOut && turn.canAskToSkip && (state?.optOut === null || state?.optOut === 'declined')
              return (
                <OrderRow
                  key={entry.id}
                  position={entry.position}
                  name={entry.student_name}
                  isMine={isMine}
                  isCurrent={entry.id === current?.id}
                  status={entry.id === current?.id && entry.status === 'waiting' ? 'selected' : entry.status}
                  under={gradeLine(entry)}
                  action={canAsk && (
                    <Button variant="text" className="shrink-0 text-sm" disabled={!isReady || state?.isSendingOptOut} onClick={() => void liveSession.queue?.requestOptOut()}>
                      {state?.isSendingOptOut ? t('جارٍ إرسال الاعتذار...', 'Sending your request...') : t('الاعتذار عن الدور', 'Skip my turn')}
                    </Button>
                  )}
                />
              )
            })}
          </ol>
        </>
      )}
    </>
  )
}

/** Says once, for screen readers, that the turn has come. A live region speaks only what changes in it. */
export function TurnAnnouncement({ view }: { view: LiveView }) {
  const turn = view.isModerator ? null : studentTurn(view.queue?.queue ?? null, view.userId)
  return turn?.kind === 'chosen' && <TurnWords key={turn.entry?.id} />
}

function TurnWords() {
  const { t } = useLocale()
  const [isSaid, setSaid] = useState(false)
  useEffect(() => {
    const timer = setTimeout(() => setSaid(true), 100)
    return () => clearTimeout(timer)
  }, [])
  return <p role="alert" className="sr-only">{isSaid && t('جاء دورك. افتح الميكروفون عندما تكون جاهزًا.', "It's your turn. Open your microphone when you are ready.")}</p>
}
