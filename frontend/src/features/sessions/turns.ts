import { isManager } from './participants'
import type { Participant, QueueEntry, QueueState } from './events'

const inOrder = <T extends { position: number }>(rows: readonly T[]) => [...rows].sort((a, b) => a.position - b.position)
export const orderedEntries = (queue: QueueState | null) => inOrder(queue?.entries ?? [])
export const orderedPreorder = (queue: Pick<QueueState, 'preorder'>) => inOrder(queue.preorder)

/** The turn that is reciting, or chosen and not yet started. */
export function currentTurn(queue: QueueState | null): QueueEntry | null {
  if (queue?.lifecycle !== 'active') return null
  return (
    queue.entries.find((entry) => entry.status === 'reciting') ??
    queue.entries.find((entry) => entry.id === queue.selected_entry_id && entry.status === 'waiting') ??
    null
  )
}

export type StudentTurnKind =
  | 'noRound' | 'notInRound' | 'waiting' | 'chosen' | 'reciting' | 'finished' | 'skipped' | 'finishedByTeacher' | 'optedOut' | 'unknown'

/** False for a stage of the round that only a newer server knows. */
export const isKnownStage = ({ lifecycle }: QueueState) => lifecycle === 'prepared' || lifecycle === 'active' || lifecycle === 'finalized'
/** Whether a turn has a status this version does not know, so it may still be open. */
export const hasUnknownTurn = (queue: QueueState) => queue.entries.some(({ status }) => !(status in seatLook))

export interface StudentTurn {
  kind: StudentTurnKind
  entry: QueueEntry | null
  /** Waiting turns placed before the student's own, without the chosen one. */
  before: number
  /** The first waiting student of a started round, as the server counts it. */
  isNext: boolean
  /** Only while waiting or chosen in an active round; the server checks again. */
  canAskToSkip: boolean
}

/** Where a student stands in the round shown. */
export function studentTurn(queue: QueueState | null, userId: string | null): StudentTurn {
  const entry = (userId && queue?.entries.find((candidate) => candidate.student_id === userId)) || null
  const turn = (kind: StudentTurnKind, more: Partial<StudentTurn> = {}): StudentTurn =>
    ({ kind, entry, before: 0, isNext: false, canAskToSkip: false, ...more })
  if (!queue) return turn('noRound')
  if (!entry) return turn('notInRound')
  if (!isKnownStage(queue)) return turn('unknown')
  const isUnfinished = entry.status === 'waiting' || entry.status === 'reciting'
  // The teacher ended the round, not this student's turn.
  if (queue.lifecycle === 'finalized' && (entry.skipped_by_finish || isUnfinished)) return turn('finishedByTeacher')
  const isActive = queue.lifecycle === 'active'
  switch (entry.status) {
    case 'waiting': {
      if (entry.id === queue.selected_entry_id) return turn('chosen', { canAskToSkip: isActive })
      const before = queue.entries.filter((other) =>
        other.status === 'waiting' && other.position < entry.position && other.id !== queue.selected_entry_id).length
      return turn('waiting', { before, isNext: isActive && before === 0, canAskToSkip: isActive })
    }
    case 'reciting': return turn('reciting')
    case 'completed': return turn('finished')
    case 'skipped': return turn('skipped')
    case 'opted_out': return turn('optedOut')
    default: return turn('unknown')
  }
}

export const isUpNow = ({ kind }: StudentTurn) => kind === 'chosen' || kind === 'reciting'

export type StepAction = 'prepareRound' | 'prepareNewRound' | 'next' | 'start' | 'finishRecitation' | 'saveGrade' | 'startRound'

/** The teacher's one main button for the moment, and at most one beside it. */
export interface TeacherStep {
  /** Null when the moment has no turn action, such as an empty round. */
  main: StepAction | null
  beside: 'skip' | 'back' | null
  /** False when nobody may press it, such as grading one's own recitation. */
  isEnabled: boolean
  /** The turn the buttons act on. */
  entry: QueueEntry | null
  /** The prepared round that Start round n starts. */
  roundNumber: number | null
}

const step = (main: StepAction | null, more: Partial<TeacherStep> = {}): TeacherStep =>
  ({ main, beside: null, isEnabled: true, entry: null, roundNumber: null, ...more })

export function teacherStep(queue: QueueState | null, userId: string | null, gradingEntryId: string | null): TeacherStep {
  if (!queue) return step('prepareRound')
  if (queue.lifecycle === 'finalized') return step('prepareNewRound')
  if (queue.lifecycle !== 'active') return step(null)
  const entry = currentTurn(queue)
  if (entry?.status === 'waiting') return step('start', { beside: 'skip', entry })
  if (entry) {
    // Nobody grades their own recitation or an erased student's.
    const cannotGrade = entry.student_id === null || entry.student_id === userId
    const isEnabled = !(queue.grading_required && cannotGrade)
    if (gradingEntryId === entry.id && isEnabled) return step('saveGrade', { beside: 'back', entry })
    return step('finishRecitation', { beside: 'skip', isEnabled, entry })
  }
  const waiting = orderedEntries(queue).find((candidate) => candidate.status === 'waiting')
  if (waiting) return step('next', { entry: waiting })
  if (queue.entries.length === 0) return step(null)
  // Starting the next round ends this one without a question.
  if (hasUnknownTurn(queue)) return step(null)
  if (queue.next_prepared_round) return step('startRound', { roundNumber: queue.next_prepared_round.round_number })
  return step('prepareNewRound')
}

/** An erased student's turn, one's own, and a finished round keep their grade. */
export const canCorrectGrade = (queue: QueueState, entry: QueueEntry, userId: string | null) =>
  queue.lifecycle === 'active' && entry.status === 'completed' && entry.student_id !== null && entry.student_id !== userId

export interface Seat {
  /** Null is an erased student. */
  name: string | null
  look: 'plain' | 'done' | 'now' | 'left'
}

const mostSeats = 12

/**
 * The people drawn around the circle: teachers present, then the round's
 * students in order, or everyone present without a round. When there are too
 * many, those nearest the current turn.
 */
export function roomSeats(queue: QueueState | null, participants: readonly Participant[]): { shown: Seat[]; hidden: number } {
  const entries = orderedEntries(queue)
  const preorder = queue?.lifecycle === 'prepared' ? orderedPreorder(queue) : []
  const inRound = new Set([...entries, ...preorder].map((person) => person.student_id))
  const present = participants.filter((person) => person.is_currently_present && person.display_name !== null && !inRound.has(person.user_id))
  const seatsOf = (isShown: (person: Participant) => boolean): Seat[] =>
    present.filter(isShown).map((person) => ({ name: person.display_name, look: 'plain' }))

  const seats = [...seatsOf(({ role }) => role === 'teacher'), ...seatsOf(({ role }) => role === 'supervisor')]
  let focus = 0
  if (!queue) seats.push(...seatsOf((person) => !isManager(person)))
  else if (preorder.length > 0) seats.push(...preorder.map((student): Seat => ({ name: student.student_name, look: 'plain' })))
  else {
    const current = currentTurn(queue)
    const about = current ?? entries.find((entry) => entry.status === 'waiting')
    for (const entry of entries) {
      if (entry.id === about?.id) focus = seats.length
      seats.push({ name: entry.student_name, look: entry.id === current?.id ? 'now' : (seatLook[entry.status] ?? 'plain') })
    }
  }
  if (seats.length <= mostSeats) return { shown: seats, hidden: 0 }
  const start = Math.min(Math.max(focus - mostSeats / 2, 0), seats.length - mostSeats)
  return { shown: seats.slice(start, start + mostSeats), hidden: seats.length - mostSeats }
}

const seatLook: Record<QueueEntry['status'], Seat['look']> = {
  waiting: 'plain', reciting: 'plain', completed: 'done', skipped: 'left', opted_out: 'left',
}
