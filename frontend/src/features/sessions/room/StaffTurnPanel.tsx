import { Check, Pencil } from 'lucide-react'
import { useState } from 'react'
import { NextAssignmentCard } from '@/features/progress/NextAssignmentCard'
import { rangeText, type AyahRange } from '@/features/progress/quran'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { Button, ConfirmDialog, IconButton, toast } from '@/ui'
import type { QueueEntry, QueueState } from '../events'
import { gradeText, roundTypeText } from '../labels'
import { liveSession, type LiveView } from '../liveSession'
import type { CompletedTurn } from '../queueStore'
import { canCorrectGrade, currentTurn, isKnownStage, orderedEntries, orderedPreorder, teacherStep, type StepAction, type TeacherStep } from '../turns'
import type { DueAssignment } from './useDueAssignment'
import { GradingPanel } from './GradingPanel'
import { OrderRow } from './OrderRow'
import { QueueStatusLine } from './QueueStatusLine'
import { RoomDock } from './RoomDock'
import { RoomMenu, type RoomMenuItem } from './RoomMenu'
import { CorrectGradeDialog, MoveDialog, PolicyDialog, PrepareRoundDialog, ReorderDialog, reorderTarget, type ReorderTarget } from './RoundDialogs'

type Asked =
  | { kind: 'prepare' | 'move' | 'policy' | 'finish' }
  | { kind: 'reorder'; target: ReorderTarget }
  | { kind: 'skip' | 'correct'; entry: QueueEntry }

/** The teacher's view of the round: the order, one main button for the moment, and the rest under Manage round. */
export function StaffTurnPanel({ view, due }: { view: LiveView; due: DueAssignment }) {
  const { t } = useLocale()
  const [asked, setAsked] = useState<Asked | null>(null)
  const state = view.queue
  const queue = state?.queue ?? null
  const step = teacherStep(queue, view.userId, state?.gradingEntryId ?? null)
  const canAct = view.status === 'connected' && state?.status === 'ready' && !state.isBusy

  if (state?.completedTurn && view.circleId) return <CompletedTurnStep turn={state.completedTurn} circleId={view.circleId} sessionId={view.sessionId} />
  const prepared = queue?.next_prepared_round?.round_number ?? state?.preparedRoundNumber
  const preparedLine = prepared != null && (
    <p role="status" className="py-2">{t(`تم إعداد الجولة ${prepared}، وستبدأ بعد الجولة الحالية.`, `Round ${prepared} is ready. It starts after the current round.`)}</p>
  )
  if (step.main === 'saveGrade' && step.entry && queue) {
    return (
      <>
        <QueueStatusLine state={state} />
        <AssignmentNote due={due} />
        {preparedLine}
        <GradingPanel key={step.entry.id} entry={step.entry} queue={queue} due={due.range} isEnabled={canAct} />
      </>
    )
  }

  const run = (action: StepAction) => {
    switch (action) {
      case 'prepareRound':
      case 'prepareNewRound': return setAsked({ kind: 'prepare' })
      case 'next': return void liveSession.queue?.advance()
      case 'start': return step.entry && void liveSession.queue?.setStatus(step.entry.id, 'reciting')
      // Every turn has ended: nothing is lost, so nothing is asked.
      case 'startRound': return void liveSession.queue?.finishRound()
      case 'finishRecitation': {
        if (!step.entry) return
        // Without a grade, only an assignment asks what was recited, also one that may still arrive.
        if (queue?.grading_required || due.range || due.isLoading) return liveSession.queue?.openGrading(step.entry.id)
        return void liveSession.queue?.complete(step.entry.id, { grade: null, notes: null, recited: null })
      }
    }
  }
  const skip = () => {
    if (step.entry?.status === 'reciting') setAsked({ kind: 'skip', entry: step.entry })
    else if (step.entry) void liveSession.queue?.setStatus(step.entry.id, 'skipped')
  }
  const current = currentTurn(queue)
  return (
    <>
      <QueueStatusLine state={state} />
      <AssignmentNote due={due} />
      {current && due.range && <DueCard name={current.student_name} queue={queue} range={due.range} />}
      {queue && (
        <>
          <div className="flex min-h-12 flex-wrap items-center justify-between gap-2">
            <h2 className="font-semibold">{t('ترتيب التلاوة', 'Recitation order')}</h2>
            {state?.status !== 'ended' && <ManageRound queue={queue} step={step} canAct={canAct} onAsk={setAsked} />}
          </div>
          <OrderList queue={queue} view={view} canAct={canAct} onCorrect={(entry) => setAsked({ kind: 'correct', entry })} />
        </>
      )}
      {preparedLine}
      {step.main && state && state.status !== 'ended' && (
        <RoomDock>
          <Button disabled={!canAct || !step.isEnabled} busy={state.isBusy} onClick={() => step.main && run(step.main)}><StepWords step={step} /></Button>
          {step.beside === 'skip' && <Button variant="outlined" disabled={!canAct} onClick={skip}>{t('تخطي', 'Skip')}</Button>}
        </RoomDock>
      )}
      {asked && <AskedDialog asked={asked} queue={queue} circleId={view.circleId} onClose={() => setAsked(null)} />}
    </>
  )
}

function StepWords({ step }: { step: TeacherStep }) {
  const { t, pick } = useLocale()
  const name = pick(personName(step.entry?.student_name ?? null))
  switch (step.main) {
    case 'prepareRound': return t('إعداد جولة', 'Prepare a round')
    case 'prepareNewRound': return t('إعداد جولة جديدة', 'Prepare a new round')
    case 'next': return t(`التالي: ${name}`, `Next: ${name}`)
    case 'start': return t('بدء التلاوة', 'Start recitation')
    case 'finishRecitation': return t('إنهاء التلاوة', 'Finish recitation')
    case 'startRound': return t(`بدء الجولة ${step.roundNumber}`, `Start round ${step.roundNumber}`)
    default: return null
  }
}

function finishWords(queue: QueueState, t: (arabic: string, english: string) => string) {
  const number = queue.round_number
  const next = queue.next_prepared_round?.round_number
  return next
    ? t(`إنهاء الجولة ${number} وبدء الجولة ${next}`, `Finish round ${number} and start round ${next}`)
    : t(`إنهاء الجولة ${number}`, `Finish round ${number}`)
}

/** Everything that changes the round but is not the next step. Each item names the round it changes. */
function ManageRound({ queue, step, canAct, onAsk }: { queue: QueueState; step: TeacherStep; canAct: boolean; onAsk: (asked: Asked) => void }) {
  const { t, pick, language } = useLocale()
  const next = queue.next_prepared_round
  const reorder = reorderTarget(queue)
  const isActive = queue.lifecycle === 'active'
  const latest = Math.max(queue.round_number, next?.round_number ?? 0)
  const chosen = step.main === 'start' ? pick(personName(step.entry?.student_name ?? null)) : null
  const items: RoomMenuItem[] = [
    ...(chosen ? [{ label: t('اختيار الطالب التالي', 'Choose the next student'), detail: t(`يبقى دور ${chosen} محفوظًا`, `${chosen} keeps their turn`), onSelect: () => void liveSession.queue?.advance() }] : []),
    ...(isActive && queue.entries.length > 1 ? [{ label: t(`نقل طالب في الجولة ${queue.round_number}`, `Move a student in round ${queue.round_number}`), onSelect: () => onAsk({ kind: 'move' }) }] : []),
    ...(reorder ? [{ label: t(`تغيير ترتيب الجولة ${reorder.roundNumber}`, `Change the order of round ${reorder.roundNumber}`), onSelect: () => onAsk({ kind: 'reorder', target: reorder }) }] : []),
    {
      label: t(`إعداد الجولة ${latest + 1}`, `Prepare round ${latest + 1}`),
      detail: next && t(`الجولة ${next.round_number} جاهزة: ${rangeText(next, language)}`, `Round ${next.round_number} is ready: ${rangeText(next, language)}`),
      onSelect: () => onAsk({ kind: 'prepare' }),
    },
    // A finished round's policy no longer changes anything.
    ...(isKnownStage(queue) && queue.lifecycle !== 'finalized' ? [{ label: t('إعدادات الدور', 'Queue settings'), onSelect: () => onAsk({ kind: 'policy' }) }] : []),
    ...(isActive ? [{ label: finishWords(queue, t), danger: true, onSelect: () => onAsk({ kind: 'finish' }) }] : []),
  ]
  const label = t('إدارة الجولة', 'Manage round')
  return <RoomMenu label={label} items={items} disabled={!canAct} className="min-h-12 rounded-lg px-2 font-semibold text-primary hover:bg-soft disabled:opacity-40">{label}</RoomMenu>
}

function OrderList({ queue, view, canAct, onCorrect }: { queue: QueueState; view: LiveView; canAct: boolean; onCorrect: (entry: QueueEntry) => void }) {
  const { t, pick } = useLocale()
  const current = currentTurn(queue)
  if (queue.lifecycle === 'prepared') {
    if (queue.preorder.length === 0) return <p className="text-muted">{t('لا يوجد طلاب في الجولة المحضّرة', 'No students in the prepared round')}</p>
    return <ol>{orderedPreorder(queue).map((student) => <OrderRow key={student.student_id} position={student.position} name={student.student_name} />)}</ol>
  }
  return (
    <ol className="pb-3">
      {orderedEntries(queue).map((entry) => (
        <OrderRow
          key={entry.id}
          position={entry.position}
          name={entry.student_name}
          isCurrent={entry.id === current?.id}
          status={entry.id === current?.id && entry.status === 'waiting' ? 'selected' : entry.status}
          under={entry.grade && <><span className="sr-only">{t('التقييم', 'Grade')} </span>{pick(gradeText[entry.grade])}</>}
          action={canCorrectGrade(queue, entry, view.userId) && <IconButton icon={Pencil} label={`${t('تصحيح التقييم', 'Correct grade')}: ${pick(personName(entry.student_name))}`} disabled={!canAct} onClick={() => onCorrect(entry)} />}
          below={entry.opt_out_request?.status === 'pending' && <OptOutQuestion entry={entry} isEnabled={canAct && !view.queue?.isAnsweringOptOut} />}
        />
      ))}
    </ol>
  )
}

/** A student's request to skip the turn, with the two answers. */
function OptOutQuestion({ entry, isEnabled }: { entry: QueueEntry; isEnabled: boolean }) {
  const { t, pick } = useLocale()
  const name = pick(personName(entry.student_name))
  const answer = (isAccepted: boolean) => void liveSession.queue?.answerOptOut(entry.id, isAccepted)
  return (
    <div className="ps-10 pb-2">
      <p role="status" className="mb-1 text-sm font-semibold text-muted"><span className="sr-only">{name}: </span>{t('يعتذر عن هذا الدور', 'Wants to skip this turn')}</p>
      <div className="flex flex-wrap gap-2">
        <Button disabled={!isEnabled} aria-label={t(`قبول اعتذار ${name}`, `Accept ${name}'s request`)} onClick={() => answer(true)}>{t('قبول الاعتذار', 'Accept')}</Button>
        <Button variant="outlined" disabled={!isEnabled} aria-label={t(`إبقاء دور ${name}`, `Keep ${name}'s turn`)} onClick={() => answer(false)}>{t('إبقاء الدور', 'Keep the turn')}</Button>
      </div>
    </div>
  )
}

function AskedDialog({ asked, queue, circleId, onClose }: { asked: Asked; queue: QueueState | null; circleId: string | null; onClose: () => void }) {
  if (asked.kind === 'prepare') return <PrepareRoundDialog queue={queue} circleId={circleId} onClose={onClose} />
  if (asked.kind === 'reorder') return <ReorderDialog target={asked.target} onClose={onClose} />
  if (asked.kind === 'correct') return <CorrectGradeDialog entry={asked.entry} onClose={onClose} />
  if (asked.kind === 'skip') return <SkipDialog entry={asked.entry} onClose={onClose} />
  if (!queue) return null
  if (asked.kind === 'move') return <MoveDialog queue={queue} onClose={onClose} />
  if (asked.kind === 'policy') return <PolicyDialog policy={queue.policy} onClose={onClose} />
  return <FinishDialog queue={queue} onClose={onClose} />
}

function SkipDialog({ entry, onClose }: { entry: QueueEntry; onClose: () => void }) {
  const { t, pick } = useLocale()
  const name = pick(personName(entry.student_name))
  return (
    <ConfirmDialog title={t(`تخطي دور ${name}؟`, `Skip ${name}'s turn?`)} confirm={t('تخطي', 'Skip')} danger onClose={onClose} onConfirm={() => { onClose(); void liveSession.queue?.setStatus(entry.id, 'skipped') }}>
      <p>{t(`بدأ ${name} التلاوة. لن يُسجَّل تقييم ولا تلاوة.`, `${name} has started reciting. No grade or recitation will be recorded.`)}</p>
    </ConfirmDialog>
  )
}

function FinishDialog({ queue, onClose }: { queue: QueueState; onClose: () => void }) {
  const { t, pick } = useLocale()
  const reciting = queue.entries.find((entry) => entry.status === 'reciting')
  const waiting = queue.entries.filter((entry) => entry.status === 'waiting').length
  const name = pick(personName(reciting?.student_name ?? null))
  return (
    <ConfirmDialog title={t(`إنهاء الجولة ${queue.round_number}؟`, `Finish round ${queue.round_number}?`)} confirm={finishWords(queue, t)} danger onClose={onClose} onConfirm={() => { onClose(); void liveSession.queue?.finishRound() }}>
      {reciting && <p>{t(`${name} يتلو الآن.`, `${name} is reciting now.`)}</p>}
      {waiting > 0 && <p>{t(`عدد من ينتظرون دورهم: ${waiting}`, `Still waiting: ${waiting}`)}</p>}
      {(reciting || waiting > 0) && (
        <p>
          {queue.policy.unfinished_finalization === 'preserve_last_state'
            ? t('الأدوار التي لم تكتمل تبقى كما هي.', 'Unfinished turns stay as they are.')
            : queue.policy.unfinished_finalization === 'mark_unfinished_skipped' && t('الأدوار التي لم تكتمل ستُسجَّل كمتخطاة.', 'Unfinished turns will be marked as skipped.')}
        </p>
      )}
      <p>{t('التقييمات محفوظة، ولا يمكن التراجع عن هذا.', 'Grades are kept, and this cannot be undone.')}</p>
    </ConfirmDialog>
  )
}

/** What the current student prepared for this round. */
function DueCard({ name, queue, range }: { name: string | null; queue: QueueState | null; range: AyahRange }) {
  const { t, pick, language } = useLocale()
  const student = pick(personName(name))
  const part = queue ? pick(roundTypeText[queue.round_type]) : ''
  return (
    <div className="mb-3 rounded-2xl bg-gold px-4 py-3 text-on-gold">
      <p className="font-semibold">{t(`واجب ${student}: ${part}`, `${student}'s assignment: ${part}`)}</p>
      <p>{rangeText(range, language)}</p>
    </div>
  )
}

/** The turn goes on without the student's assignment. */
function AssignmentNote({ due }: { due: DueAssignment }) {
  const { t } = useLocale()
  if (!due.retry) return null
  return (
    <div role="status" className="flex flex-wrap items-center justify-between gap-2 pb-2">
      <p>{t('تعذر تحميل واجب الطالب، لذلك يظهر نطاق الجولة.', "Could not load the student's assignment, so the round's range is used.")}</p>
      <Button variant="text" onClick={due.retry}>{t('إعادة المحاولة', 'Retry')}</Button>
    </div>
  )
}

/** Offers to set what the student prepares for next time. The turn is already saved, whatever happens here. */
function CompletedTurnStep({ turn, circleId, sessionId }: { turn: CompletedTurn; circleId: string; sessionId: string | null }) {
  const { t, pick } = useLocale()
  const name = pick(personName(turn.studentName))
  const close = () => liveSession.queue?.closeCompletedTurn()
  return (
    <div className="flex flex-col gap-4">
      <p role="status" className="flex items-center gap-2 font-semibold text-primary">
        <Check className="size-5 shrink-0" aria-hidden />
        {turn.grade
          ? t(`حُفظ تقييم ${name}: ${gradeText[turn.grade][0]}`, `${name}'s grade is saved: ${gradeText[turn.grade][1]}`)
          : t(`سُجلت تلاوة ${name}`, `${name}'s recitation is saved`)}
      </p>
      <NextAssignmentCard
        circleId={circleId}
        studentId={turn.studentId}
        sessionId={sessionId ?? undefined}
        completedRoundType={turn.roundType}
        onSaved={() => { toast(t('حُفظ الواجب', 'Assignment saved')); close() }}
      />
      <Button variant="outlined" onClick={close}>{t('ليس الآن', 'Not now')}</Button>
    </div>
  )
}
