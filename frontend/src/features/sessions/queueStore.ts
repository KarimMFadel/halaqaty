import { api, unwrap, type Schema } from '@/api/client'
import { ApiError } from '@/api/errors'
import type { AyahRange } from '@/features/progress/quran'
import type { QueueChange, QueueState } from './events'
import { orderedEntries } from './turns'

export type QueuePolicy = Schema<'QueuePolicy'>
export type RoundType = QueueState['round_type']
export type Grade = Schema<'Grade'>
export type OptOutAnswer = 'pending' | 'declined' | 'approved' | 'autoApproved'

/** A turn that was just completed, for setting what the student prepares next. */
export interface CompletedTurn {
  studentId: string
  studentName: string | null
  roundType: RoundType
  grade: Grade | null
}

export interface QueueView {
  status: 'loading' | 'ready' | 'error' | 'ended'
  /** Null while `ready`: the session has no round yet. */
  queue: QueueState | null
  /** The last command failed, or its outcome is unknown. */
  hasActionError: boolean
  optOut: OptOutAnswer | null
  isSendingOptOut: boolean
  isAnsweringOptOut: boolean
  /** A manager command that is on its way. */
  isBusy: boolean
  /** The round just prepared, until the queue itself names it. */
  preparedRoundNumber: number | null
  /** The reciting turn whose grade, or recited range, is open in place. */
  gradingEntryId: string | null
  completedTurn: CompletedTurn | null
}

const emptyView: QueueView = {
  status: 'loading', queue: null, hasActionError: false, optOut: null, isSendingOptOut: false, isAnsweringOptOut: false,
  isBusy: false, preparedRoundNumber: null, gradingEntryId: null, completedTurn: null,
}

const at = (sessionId: string) => ({ params: { path: { sessionId } } })
const once = () => ({ 'Idempotency-Key': crypto.randomUUID() })
/** Several events follow one command; one read answers them all. */
const gatherFor = 150

/** The recitation queue of one live session: what is shown, and the commands of staff and students. */
export class QueueStore {
  view: QueueView = emptyView
  private isManager = false
  private readonly seen = new Set<string>()
  private generation = 0
  private gathering: ReturnType<typeof setTimeout> | undefined
  /** The entry that the opt-out answer is about. */
  private optOutEntryId: string | null = null
  /** A finish that may be sent again: the same round at the same version keeps its key, so it has one effect. */
  private finish: { roundId: string; version: number; key: string } | null = null
  /** The same for a completed recitation with the same answer. */
  private completion: { content: string; key: string } | null = null

  constructor(
    private readonly sessionId: string,
    private readonly onChange: () => void,
    /** A refused command may mean that the role changed. */
    private readonly onForbidden: () => void = () => {},
  ) {}

  setManager(isManager: boolean) {
    this.isManager = isManager
  }

  /** Stops following the session. Answers that are still on their way change nothing. */
  close(status?: 'ended') {
    this.generation++
    clearTimeout(this.gathering)
    if (status) this.set({ status })
  }

  apply(eventId: string, change: QueueChange) {
    if (this.view.status === 'ended' || this.seen.has(eventId)) return
    this.seen.add(eventId)
    const shown = this.view.queue
    if (change.type === 'reload') return this.gather()
    if (change.type === 'version') {
      const isStale = shown?.round_id === change.roundId && change.version < shown.version
      return isStale ? undefined : this.gather()
    }
    const { queue } = change
    if (shown && queue.round_id !== shown.round_id) {
      if (queue.round_number < shown.round_number) return
      // A prepared round never replaces the one that runs.
      if (queue.lifecycle === 'prepared' && shown.lifecycle === 'active') return this.gather()
    }
    if (shown?.round_id === queue.round_id) {
      if (queue.version < shown.version) return
      if (queue.version > shown.version + 1) return this.gather()
    }
    this.show(queue)
  }

  private gather() {
    clearTimeout(this.gathering)
    this.gathering = setTimeout(() => void this.refresh(), gatherFor)
  }

  async refresh() {
    clearTimeout(this.gathering)
    const generation = ++this.generation
    try {
      const queue = await this.read()
      if (generation === this.generation) this.show(queue)
    } catch (error) {
      if (generation !== this.generation) return
      const hasNoRound = !this.view.queue && error instanceof ApiError && error.status === 404
      this.set({ status: hasNoRound ? 'ready' : 'error' })
    }
  }

  /** Reads the queue again without a word: a failure changes nothing, and neither does an answer that a newer read overtook. */
  async reread() {
    if (this.view.status !== 'ready') return
    const generation = this.generation
    const queue = await this.read().catch(() => null)
    if (queue && generation === this.generation) this.show(queue)
  }

  private read = () => unwrap(api.GET('/sessions/{sessionId}/queue', at(this.sessionId)))

  /** Shows a round. What was said about another round or turn does not carry over. */
  private show(queue: QueueState) {
    const { view } = this
    if (view.status === 'ended') return
    // An answer can arrive after a newer event, or after a newer round. A round that runs still replaces a prepared one.
    if (view.queue?.round_id === queue.round_id && queue.version < view.queue.version) return
    const isStarted = view.queue?.lifecycle === 'prepared' && queue.lifecycle === 'active'
    if (view.queue && queue.round_number < view.queue.round_number && !isStarted) return
    const own = this.isManager ? undefined : queue.entries.find((entry) => entry.opt_out_request)
    // The answer was given under the policy of its time, which may have changed since.
    const isSameApproval = own?.opt_out_request?.status === 'approved' && own.id === this.optOutEntryId && (view.optOut === 'approved' || view.optOut === 'autoApproved')
    if (own) this.optOutEntryId = own.id
    const asked = queue.entries.find((entry) => entry.id === this.optOutEntryId)
    const isApproved = view.optOut === 'pending' && asked?.status === 'opted_out'
    this.set({
      status: 'ready',
      queue,
      gradingEntryId: queue.entries.some((entry) => entry.id === view.gradingEntryId && entry.status === 'reciting') ? view.gradingEntryId : null,
      optOut: isSameApproval ? view.optOut : own?.opt_out_request ? optOutAnswer(own.opt_out_request.status, queue.policy) : !asked ? null : isApproved ? 'approved' : view.optOut,
      preparedRoundNumber: queue.round_id === view.queue?.round_id ? view.preparedRoundNumber : null,
    })
  }

  prepareRound = (body: Schema<'StartRoundRequest'>) =>
    this.command(async () => {
      const added = await unwrap(api.POST('/sessions/{sessionId}/queue/rounds', { ...at(this.sessionId), body }))
      if (added.lifecycle !== 'prepared') return added
      // It may wait behind another round, and only the server knows which one runs.
      // The round was added whatever this read says, so its failure is no failure.
      const shown = await this.read().catch(() => this.view.queue ?? added)
      if (shown.round_id === added.round_id) return shown
      this.show(shown)
      this.set({ preparedRoundNumber: added.round_number })
      return null
    })

  advance = () =>
    this.onRound(({ version }) =>
      unwrap(api.POST('/sessions/{sessionId}/queue/advance', { ...at(this.sessionId), body: { expected_version: version } })))

  /** Orders a prepared round. `roundId` names the one waiting behind the running round. */
  reorder = (orderedIds: string[], version: number, roundId: string | null) =>
    this.command(async () => {
      const body = { ordered_ids: orderedIds, expected_version: version, ...(roundId && { round_id: roundId }) }
      const ordered = await unwrap(api.PUT('/sessions/{sessionId}/queue/order', { ...at(this.sessionId), body }))
      return roundId ? this.read() : ordered
    })

  move = (entryId: string, position: number) =>
    this.onRound(({ version }) =>
      unwrap(api.POST('/sessions/{sessionId}/queue/entries/{entryId}/move', { ...this.entryAt(entryId), body: { new_position: position, expected_version: version } })))

  setStatus = (entryId: string, status: 'reciting' | 'skipped') =>
    this.onEntry(entryId, ({ version }) =>
      unwrap(api.PUT('/sessions/{sessionId}/queue/entries/{entryId}/status', { ...this.entryAt(entryId), body: { status, expected_entry_version: version } })))

  /** Ends a recitation. `recited` is given only when it is not the round's range. */
  async complete(entryId: string, answer: { grade: Grade | null; notes: string | null; recited: AyahRange | null }) {
    const entry = this.view.queue?.entries.find((candidate) => candidate.id === entryId)
    const roundType = this.view.queue?.round_type
    const isDone = await this.onEntry(entryId, ({ version }) => {
      const content = JSON.stringify([entryId, version, answer])
      if (this.completion?.content !== content) this.completion = { content, key: crypto.randomUUID() }
      return unwrap(api.PUT('/sessions/{sessionId}/queue/entries/{entryId}/status', {
        params: { ...this.entryAt(entryId).params, header: { 'Idempotency-Key': this.completion.key } },
        body: {
          status: 'completed',
          expected_entry_version: version,
          ...(answer.grade && { grade: answer.grade }),
          ...(answer.notes && { notes: answer.notes }),
          ...(answer.recited && { recited_range: answer.recited }),
        },
      })).catch((error: unknown) => this.savedMeanwhile(error, entryId, answer))
    })
    if (!isDone || !entry?.student_id || !roundType) return
    this.set({ completedTurn: { studentId: entry.student_id, studentName: entry.student_name, roundType, grade: answer.grade } })
  }

  /** Without an answer the grade may still be saved: then the queue shows it, and nothing failed. */
  private async savedMeanwhile(error: unknown, entryId: string, answer: { grade: Grade | null; notes: string | null; recited: AyahRange | null }) {
    // The queue does not show the recited range, so a changed one cannot be confirmed.
    const queue = error instanceof ApiError && error.status === 0 && !answer.recited ? await this.read().catch(() => null) : null
    const entry = queue?.entries.find((candidate) => candidate.id === entryId)
    const isSaved = entry?.status === 'completed' && (entry.grade ?? null) === answer.grade && (entry.grade_notes || null) === (answer.notes || null)
    if (!queue || !isSaved) throw error
    return queue
  }

  closeCompletedTurn = () => this.set({ completedTurn: null })

  /**
   * Corrects a grade or its note. `notes` is null to clear the note and undefined to leave it.
   * `version` is the entry as the person saw it, so a correction by someone else meanwhile is not lost.
   */
  correctGrade = (entryId: string, version: number, grade: Grade | null, notes: string | null | undefined) =>
    this.onEntry(entryId, async () => {
      await unwrap(api.POST('/sessions/{sessionId}/queue/entries/{entryId}/grade', {
        params: { ...this.entryAt(entryId).params, header: once() },
        body: { expected_entry_version: version, ...(grade && { grade }), ...(notes !== undefined && { notes }) },
      }))
      return this.read()
    })

  /** Finishes the round shown. The server starts the next prepared one in the same step. */
  finishRound = () =>
    this.onRound(async ({ round_id: roundId, version }) => {
      const isRepeat = this.finish?.roundId === roundId && this.finish.version === version
      const finish = isRepeat && this.finish ? this.finish : { roundId, version, key: crypto.randomUUID() }
      this.finish = finish
      try {
        const queue = await unwrap(api.POST('/sessions/{sessionId}/queue/rounds/{roundId}/finish', {
          params: { path: { sessionId: this.sessionId, roundId }, header: { 'Idempotency-Key': finish.key } },
          body: { expected_version: version },
        }))
        this.finish = null
        return queue
      } catch (error) {
        // Without an answer the finish may have run, so sending it again keeps its key.
        if (error instanceof ApiError && error.status !== 0) this.finish = null
        throw error
      }
    })

  updatePolicy = (expectedVersion: number, changes: Omit<Schema<'QueuePolicyPatch'>, 'expected_version'>) =>
    this.command(async () => {
      await unwrap(api.PATCH('/sessions/{sessionId}/queue/policy', { ...at(this.sessionId), body: { ...changes, expected_version: expectedVersion } }))
      return this.read()
    })

  /** A student asks to skip their own turn. */
  async requestOptOut() {
    const { queue, isSendingOptOut } = this.view
    if (this.isManager || !queue || isSendingOptOut) return
    this.set({ isSendingOptOut: true })
    try {
      const { request, entry } = await unwrap(api.POST('/sessions/{sessionId}/queue/opt-out', { params: { path: { sessionId: this.sessionId }, header: once() } }))
      this.optOutEntryId = entry.id
      this.set({ optOut: optOutAnswer(request.status, queue.policy), hasActionError: false })
      await this.refresh()
    } catch {
      this.set({ hasActionError: true })
    } finally {
      this.set({ isSendingOptOut: false })
    }
  }

  /** Accepts a student's opt-out, or keeps the turn. */
  async answerOptOut(entryId: string, isAccepted: boolean) {
    if (this.view.isAnsweringOptOut) return
    this.set({ isAnsweringOptOut: true })
    await this.onEntry(entryId, async ({ version, opt_out_request: request }) => {
      if (!request) throw new Error('no-request')
      await unwrap(api.POST('/sessions/{sessionId}/queue/opt-out-requests/{requestId}/decision', {
        params: { path: { sessionId: this.sessionId, requestId: request.id } },
        body: { decision: isAccepted ? 'approved' : 'declined', expected_entry_version: version },
      }))
      return this.read()
    })
    this.set({ isAnsweringOptOut: false })
  }

  openGrading = (entryId: string) => this.set({ gradingEntryId: entryId })
  closeGrading = () => this.set({ gradingEntryId: null })

  private entryAt = (entryId: string) => ({ params: { path: { sessionId: this.sessionId, entryId } } })

  private async onRound(run: (queue: QueueState) => Promise<QueueState>) {
    const { queue } = this.view
    return queue ? this.command(() => run(queue)) : false
  }

  private onEntry(entryId: string, run: (entry: QueueState['entries'][number]) => Promise<QueueState>) {
    return this.onRound(async (queue) => {
      const entry = orderedEntries(queue).find((candidate) => candidate.id === entryId)
      if (!entry) throw new Error('no-entry')
      return run(entry)
    })
  }

  /** Runs a manager command and shows its answer. Returns whether it was done. */
  private async command(run: () => Promise<QueueState | null>) {
    if (!this.isManager || this.view.isBusy) return false
    this.set({ isBusy: true })
    try {
      const queue = await run()
      if (queue) this.show(queue)
      this.set({ hasActionError: false })
      return true
    } catch (error) {
      // Someone else was faster: show what is true now.
      if (error instanceof ApiError && error.status === 409) await this.refresh()
      if (error instanceof ApiError && error.status === 403) this.onForbidden()
      this.set({ hasActionError: true })
      return false
    } finally {
      this.set({ isBusy: false })
    }
  }

  private set(change: Partial<QueueView>) {
    this.view = { ...this.view, ...change }
    this.onChange()
  }
}

function optOutAnswer(status: 'pending' | 'approved' | 'declined', policy: QueuePolicy): OptOutAnswer {
  if (status === 'approved' && policy.opt_out === 'auto_approve') return 'autoApproved'
  return status
}
