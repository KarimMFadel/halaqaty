import { useEffect, useRef, useState } from 'react'
import { rangeText, sameRange, type AyahRange } from '@/features/progress/quran'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { Button, TextArea } from '@/ui'
import type { QueueEntry, QueueState } from '../events'
import { liveSession } from '../liveSession'
import type { Grade } from '../queueStore'
import { GradeChoices, noteLimit, RecitedRange } from './GradeFields'
import { RoomDock } from './RoomDock'

/** Long enough to have read a range that just appeared under a second press. */
const newRangeFor = 500

interface GradingPanelProps {
  entry: QueueEntry
  queue: QueueState
  /** What is left of the student's own assignment, which the recited range starts from. */
  due: AyahRange | null
  isEnabled: boolean
}

/** Ends a recitation: its grade when the round asks for one, and what was recited. */
export function GradingPanel({ entry, queue, due, isEnabled }: GradingPanelProps) {
  const { t, pick, language } = useLocale()
  const [grade, setGrade] = useState<Grade | null>(null)
  const [note, setNote] = useState('')
  /** Undefined until the teacher changes it, so an assignment that arrives late never replaces a choice. */
  const [choice, setChoice] = useState<AyahRange | null | undefined>(undefined)
  const expected = due ?? queue
  const recited = choice === undefined ? expected : choice
  const asksGrade = queue.grading_required
  const name = pick(personName(entry.student_name))
  const heading = useRef<HTMLHeadingElement>(null)
  useEffect(() => heading.current?.focus(), [])

  const shownAt = useRef(0)
  const expectedKey = rangeText(expected, 'en')
  useEffect(() => { shownAt.current = performance.now() }, [expectedKey])

  const save = () => {
    // The press on Finish recitation can be a double one, and lands here.
    if (!asksGrade && performance.now() - shownAt.current < newRangeFor) return
    if (!recited) return
    void liveSession.queue?.complete(entry.id, { grade, notes: note.trim() || null, recited: sameRange(recited, queue) ? null : recited })
  }
  return (
    <>
      <h2 ref={heading} tabIndex={-1} className="font-semibold focus-visible:outline-none">{asksGrade ? t(`تقييم التلاوة: ${name}`, `Grade: ${name}`) : t(`تأكيد المقروء: ${name}`, `Confirm the range: ${name}`)}</h2>
      <div className="flex flex-col gap-4 pt-1 pb-4">
        <RecitedRange expected={expected} recited={recited} onChange={setChoice} />
        {asksGrade && (
          <>
            <GradeChoices selected={grade} onSelect={setGrade} />
            <TextArea label={t('ملاحظة للطالب (اختياري)', 'Note for the student (optional)')} dir="auto" rows={2} maxLength={noteLimit} value={note} onChange={(event) => setNote(event.target.value)} />
          </>
        )}
      </div>
      <RoomDock>
        <Button disabled={!isEnabled || !recited || (asksGrade && !grade)} onClick={save}>
          {asksGrade ? t('حفظ التقييم', 'Save grade') : recited ? t(`تأكيد: ${rangeText(recited, language)}`, `Confirm: ${rangeText(recited, language)}`) : t('تأكيد المقروء', 'Confirm range')}
        </Button>
        <Button variant="outlined" onClick={() => liveSession.queue?.closeGrading()}>{t('رجوع', 'Back')}</Button>
      </RoomDock>
    </>
  )
}
