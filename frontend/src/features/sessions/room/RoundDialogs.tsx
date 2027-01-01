import { useQuery } from '@tanstack/react-query'
import { ArrowDown, ArrowUp } from 'lucide-react'
import { useState } from 'react'
import { firstRange, lastRoundRange, rangeAfter } from '@/features/progress/nextPlace'
import { quranDivisionsQuery, recentTurnsQuery } from '@/features/progress/queries'
import type { AyahRange } from '@/features/progress/quran'
import { RangeFields } from '@/features/progress/RangeFields'
import { unknownText, useLocale, type Text } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { Button, Checkbox, Dialog, IconButton, SelectField, TextArea, TextField } from '@/ui'
import type { QueueEntry, QueueState } from '../events'
import { roundTypes, roundTypeText } from '../labels'
import { liveSession } from '../liveSession'
import type { QueuePolicy, RoundType } from '../queueStore'
import { orderedEntries, orderedPreorder } from '../turns'
import { GradeChoices, noteLimit } from './GradeFields'

interface DialogProps { onClose: () => void }

function DialogActions({ onClose, confirm, isDisabled, onConfirm }: DialogProps & { confirm: string; isDisabled?: boolean; onConfirm: () => void }) {
  const { t } = useLocale()
  return (
    <>
      <Button variant="text" onClick={onClose}>{t('إلغاء', 'Cancel')}</Button>
      <Button disabled={isDisabled} onClick={() => { onClose(); onConfirm() }}>{confirm}</Button>
    </>
  )
}

/**
 * A round has many students who each stopped somewhere else, so its picker goes
 * on from the circle's last round of the same kind: the latest in this room,
 * otherwise the one in the latest sessions.
 */
function useRoundPlace(roundType: RoundType, queue: QueueState | null, circleId: string | null) {
  const shown = [queue?.next_prepared_round, queue].find((round) => round?.round_type === roundType)
  const turns = useQuery({ ...recentTurnsQuery(circleId ?? ''), enabled: !shown && circleId !== null }).data
  const last = shown ?? lastRoundRange(turns ?? [], roundType)
  const divisions = useQuery({ ...quranDivisionsQuery, enabled: last !== null }).data
  return (last && rangeAfter(last, divisions)) ?? firstRange
}

interface PrepareRoundProps extends DialogProps {
  /** The round shown in the room, with the one that waits behind it. */
  queue: QueueState | null
  circleId: string | null
}

export function PrepareRoundDialog({ queue, circleId, onClose }: PrepareRoundProps) {
  const { t, pick } = useLocale()
  const [roundType, setRoundType] = useState<RoundType>('revision')
  // Null until the teacher changes the range the form opened at.
  const [chosen, setChosen] = useState<AyahRange | null>(null)
  const place = useRoundPlace(roundType, queue, circleId)
  const range = chosen ?? place
  const [isGraded, setGraded] = useState(false)
  const prepare = () => void liveSession.queue?.prepareRound({ ...range, round_type: roundType, grading_required: isGraded })
  return (
    <Dialog title={t('إعداد الجولة', 'Prepare round')} onClose={onClose} actions={<DialogActions onClose={onClose} confirm={t('تأكيد', 'Confirm')} onConfirm={prepare} />}>
      <SelectField label={t('نوع الجولة', 'Round type')} value={roundType} onChange={(event) => setRoundType(event.target.value as RoundType)}>
        {roundTypes.map((type) => <option key={type} value={type}>{pick(roundTypeText[type])}</option>)}
      </SelectField>
      <RangeFields range={range} onChange={setChosen} />
      <Checkbox label={t('التقييم مطلوب', 'Grading required')} checked={isGraded} onChange={(event) => setGraded(event.target.checked)} />
    </Dialog>
  )
}

/** A prepared round whose order may change: the one shown, or the one waiting behind the running round. */
export interface ReorderTarget {
  roundId: string | null
  roundNumber: number
  version: number
  preorder: QueueState['preorder']
}

export function reorderTarget(queue: QueueState): ReorderTarget | null {
  const next = queue.next_prepared_round
  if (queue.lifecycle === 'prepared') {
    return queue.preorder.length > 1 ? { roundId: null, roundNumber: queue.round_number, version: queue.version, preorder: queue.preorder } : null
  }
  return next && next.preorder.length > 1 ? { roundId: next.round_id, roundNumber: next.round_number, version: next.version, preorder: next.preorder } : null
}

export function ReorderDialog({ target, onClose }: DialogProps & { target: ReorderTarget }) {
  const { t, pick } = useLocale()
  const [original] = useState(() => orderedPreorder(target))
  const [order, setOrder] = useState(original)
  const move = (index: number, by: 1 | -1) =>
    setOrder((current) => {
      const next = [...current]
      next.splice(index + by, 0, ...next.splice(index, 1))
      return next
    })
  const isSame = order.every((student, index) => student.student_id === original[index]?.student_id)
  const save = () => void liveSession.queue?.reorder(order.map((student) => student.student_id), target.version, target.roundId)
  return (
    <Dialog title={t('إعادة ترتيب الدور', 'Reorder queue')} onClose={onClose} actions={<DialogActions onClose={onClose} confirm={t('حفظ', 'Save')} isDisabled={isSame} onConfirm={save} />}>
      <ol>
        {order.map((student, index) => {
          const name = pick(personName(student.student_name))
          return (
            <li key={student.student_id} className="flex min-h-14 items-center gap-3 border-b border-line last:border-0">
              <span className="grid size-7 place-items-center rounded-full bg-soft text-sm font-semibold">{index + 1}</span>
              <span className="min-w-0 flex-1 break-words">{name}</span>
              <IconButton icon={ArrowUp} disabled={index === 0} onClick={() => move(index, -1)} label={t(`نقل ${name} للأعلى إلى الموضع ${index}`, `Move ${name} up to position ${index}`)} />
              <IconButton icon={ArrowDown} disabled={index === order.length - 1} onClick={() => move(index, 1)} label={t(`نقل ${name} للأسفل إلى الموضع ${index + 2}`, `Move ${name} down to position ${index + 2}`)} />
            </li>
          )
        })}
      </ol>
    </Dialog>
  )
}

export function MoveDialog({ queue, onClose }: DialogProps & { queue: QueueState }) {
  const { t, pick } = useLocale()
  const waiting = orderedEntries(queue).filter((entry) => entry.status === 'waiting')
  const [entryId, setEntryId] = useState(waiting[0]?.id ?? '')
  const [position, setPosition] = useState(String(waiting[0]?.position ?? ''))
  const slot = Number(position)
  const isValid = entryId !== '' && Number.isInteger(slot) && slot >= 1 && slot <= queue.entries.length
  return (
    <Dialog title={t('نقل الطالب', 'Move student')} onClose={onClose} actions={<DialogActions onClose={onClose} confirm={t('تأكيد', 'Confirm')} isDisabled={!isValid} onConfirm={() => void liveSession.queue?.move(entryId, slot)} />}>
      <SelectField label={t('الطالب', 'Student')} value={entryId} disabled={waiting.length === 0} onChange={(event) => setEntryId(event.target.value)}>
        {waiting.map((entry) => <option key={entry.id} value={entry.id}>{pick(personName(entry.student_name))}</option>)}
      </SelectField>
      <TextField label={t('الموضع الجديد', 'New position')} type="number" inputMode="numeric" min={1} max={queue.entries.length} value={position} onChange={(event) => setPosition(event.target.value)} />
    </Dialog>
  )
}

type PolicyField = Exclude<keyof QueuePolicy, 'version'>

const policyFields: { field: PolicyField; label: Text; values: [value: string, label: Text][] }[] = [
  {
    field: 'population', label: ['المشاركون', 'Population'],
    values: [['present_at_activation', ['الحاضرون عند البدء', 'Present at activation']], ['all_active_students', ['كل الطلاب النشطين', 'All active students']]],
  },
  {
    field: 'unfinished_finalization', label: ['إنهاء الجولة', 'Unfinished turns'],
    values: [['mark_unfinished_skipped', ['تخطي غير المكتمل', 'Skip unfinished turns']], ['preserve_last_state', ['الإبقاء على الحالة', 'Preserve last state']]],
  },
  {
    field: 'opt_out', label: ['الاعتذار', 'Opt-out'],
    values: [['approval_required', ['موافقة مطلوبة', 'Approval required']], ['auto_approve', ['موافقة تلقائية', 'Auto approve']]],
  },
  {
    field: 'grade_visibility', label: ['ظهور التقييم والملاحظات', 'Grade and note visibility'],
    values: [['managers_and_student', ['المعلم والمشرف والطالب صاحب التقييم', 'Teachers, supervisors and the graded student']], ['all_participants', ['جميع المشاركين', 'All participants']]],
  },
  {
    field: 'grade_correction', label: ['تصحيح التقييم', 'Grade correction'],
    values: [['audited_any_time', ['في أي وقت مع تسجيل', 'Audited any time']], ['before_round_finalization', ['قبل إنهاء الجولة', 'Before round finalization']], ['immutable', ['غير قابل للتعديل', 'Immutable']]],
  },
]

export function PolicyDialog({ policy, onClose }: DialogProps & { policy: QueuePolicy }) {
  const { t, pick } = useLocale()
  const [opened] = useState(policy)
  const [draft, setDraft] = useState(policy)
  // Only what changed is sent, so saving never undoes someone else's choice.
  const changes = Object.fromEntries(policyFields.flatMap(({ field }) => (draft[field] === opened[field] ? [] : [[field, draft[field]]])))
  return (
    <Dialog
      title={t('إعدادات الدور', 'Queue settings')}
      onClose={onClose}
      actions={<DialogActions onClose={onClose} confirm={t('حفظ', 'Save')} isDisabled={Object.keys(changes).length === 0} onConfirm={() => void liveSession.queue?.updatePolicy(opened.version, changes)} />}
    >
      {policyFields.map(({ field, label, values }) => (
        <SelectField key={field} label={pick(label)} value={draft[field]} onChange={(event) => setDraft({ ...draft, [field]: event.target.value })}>
          {!values.some(([value]) => value === draft[field]) && <option value={draft[field]}>{pick(unknownText)}</option>}
          {values.map(([value, text]) => <option key={value} value={value}>{pick(text)}</option>)}
        </SelectField>
      ))}
    </Dialog>
  )
}

export function CorrectGradeDialog({ entry, onClose }: DialogProps & { entry: QueueEntry }) {
  const { t } = useLocale()
  const [grade, setGrade] = useState(entry.grade ?? null)
  const earlierNote = entry.grade_notes ?? ''
  const [note, setNote] = useState(earlierNote)
  const save = () => void liveSession.queue?.correctGrade(entry.id, entry.version, grade, note === earlierNote ? undefined : note || null)
  return (
    <Dialog title={t('تصحيح التقييم', 'Correct grade')} onClose={onClose} actions={<DialogActions onClose={onClose} confirm={t('حفظ', 'Save')} isDisabled={!grade && note === earlierNote} onConfirm={save} />}>
      <p className="font-semibold">{t('اختر التقييم', 'Select grade')}</p>
      <GradeChoices selected={grade} onSelect={setGrade} />
      <TextArea label={t('ملاحظات', 'Notes')} dir="auto" maxLength={noteLimit} value={note} onChange={(event) => setNote(event.target.value)} />
    </Dialog>
  )
}
