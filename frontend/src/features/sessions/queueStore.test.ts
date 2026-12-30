import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { ApiError } from '@/api/errors'
import { QueueStore } from './queueStore'
import { testEntry, testQueue } from './testQueue'

const answers = vi.hoisted(() => ({ GET: vi.fn(), POST: vi.fn(), PUT: vi.fn(), PATCH: vi.fn() }))
vi.mock('@/api/client', () => ({ api: answers, unwrap: (answer: unknown) => answer }))

const failure = (status: number) => new ApiError(status, null)

describe('QueueStore', () => {
  let store: QueueStore
  beforeEach(async () => {
    vi.useFakeTimers()
    answers.GET.mockReset().mockResolvedValue(testQueue())
    answers.POST.mockReset()
    store = new QueueStore('s1', () => {})
    store.setManager(true)
    await store.refresh()
    answers.GET.mockClear()
  })
  afterEach(() => vi.useRealTimers())

  const gathered = () => vi.advanceTimersByTimeAsync(200)

  it('shows the next version once, and never an older one', () => {
    store.apply('1', { type: 'state', queue: testQueue({ version: 6, selected_entry_id: 'e1' }) })
    store.apply('1', { type: 'state', queue: testQueue({ version: 7 }) })
    store.apply('2', { type: 'state', queue: testQueue({ version: 4 }) })
    expect(store.view.queue).toMatchObject({ version: 6, selected_entry_id: 'e1' })
  })

  it('reads the queue again after a gap, and once for several events', async () => {
    store.apply('1', { type: 'state', queue: testQueue({ version: 9 }) })
    store.apply('2', { type: 'version', roundId: 'r1', version: 9 })
    expect(store.view.queue?.version).toBe(5)
    await gathered()
    expect(answers.GET).toHaveBeenCalledOnce()
  })

  it('ignores news about an older version of the round', async () => {
    store.apply('1', { type: 'version', roundId: 'r1', version: 4 })
    await gathered()
    expect(answers.GET).not.toHaveBeenCalled()
  })

  it('does not let a prepared or an earlier round replace the running one', async () => {
    store.apply('1', { type: 'state', queue: testQueue({ round_id: 'r2', round_number: 2, lifecycle: 'prepared' }) })
    store.apply('2', { type: 'state', queue: testQueue({ round_id: 'r0', round_number: 0 }) })
    expect(store.view.queue?.round_id).toBe('r1')
  })

  it('shows what is true after a conflict, and says the action failed', async () => {
    answers.POST.mockRejectedValue(failure(409))
    answers.GET.mockResolvedValue(testQueue({ version: 8 }))
    expect(await store.advance()).toBe(false)
    expect(store.view).toMatchObject({ hasActionError: true, isBusy: false, queue: { version: 8 } })
  })

  it('repeats an unanswered finish with the same key, and a refused one with another', async () => {
    const keys = () => answers.POST.mock.calls.map(([, options]) => options.params.header['Idempotency-Key'])
    answers.POST.mockRejectedValue(failure(0))
    await store.finishRound()
    answers.POST.mockRejectedValue(failure(500))
    await store.finishRound()
    await store.finishRound()
    const [first, second, third] = keys()
    expect(second).toBe(first)
    expect(third).not.toBe(first)
  })

  it('repeats an unanswered grade with the same key, and another grade with a new one', async () => {
    answers.PUT.mockReset().mockRejectedValue(failure(0))
    for (const grade of ['good', 'good', 'excellent'] as const) await store.complete('e1', { grade, notes: null, recited: null })
    const [first, second, third] = answers.PUT.mock.calls.map(([, options]) => options.params.header['Idempotency-Key'])
    expect(second).toBe(first)
    expect(third).not.toBe(first)
  })

  it('takes a grade as saved when only its answer was lost', async () => {
    answers.PUT.mockReset().mockRejectedValue(failure(0))
    answers.GET.mockResolvedValue(testQueue({ version: 6, entries: [testEntry(1, { status: 'completed', grade: 'good' })] }))
    await store.complete('e1', { grade: 'good', notes: null, recited: null })
    expect(store.view).toMatchObject({ hasActionError: false, completedTurn: { studentId: 'u1', grade: 'good' } })
  })

  it('does not take the grade of someone else for its own', async () => {
    answers.PUT.mockReset().mockRejectedValue(failure(0))
    answers.GET.mockResolvedValue(testQueue({ version: 6, entries: [testEntry(1, { status: 'completed', grade: 'excellent' })] }))
    await store.complete('e1', { grade: 'good', notes: null, recited: null })
    expect(store.view).toMatchObject({ hasActionError: true, completedTurn: null })
  })

  it('reports a forbidden command, because the role may have changed', async () => {
    const onForbidden = vi.fn()
    const mine = new QueueStore('s1', () => {}, onForbidden)
    mine.setManager(true)
    answers.POST.mockRejectedValue(failure(403))
    await mine.prepareRound({} as never)
    expect(onForbidden).toHaveBeenCalledOnce()
  })

  it('does not put an older round back', () => {
    store.apply('1', { type: 'state', queue: testQueue({ round_id: 'r2', round_number: 2, version: 1 }) })
    answers.GET.mockResolvedValue(testQueue({}))
    return store.refresh().then(() => expect(store.view.queue?.round_number).toBe(2))
  })

  it('offers the next assignment after a completed turn', async () => {
    answers.PUT.mockResolvedValue(testQueue({ version: 6, entries: [testEntry(1, { status: 'completed' })] }))
    await store.complete('e1', { grade: 'good', notes: null, recited: null })
    expect(store.view.completedTurn).toMatchObject({ studentId: 'u1', grade: 'good', roundType: 'revision' })
  })

  it('has no round yet when the server says so', async () => {
    answers.GET.mockRejectedValue(failure(404))
    const empty = new QueueStore('s1', () => {})
    await empty.refresh()
    expect(empty.view).toMatchObject({ status: 'ready', queue: null })
  })

  it('lets a student ask to skip but give no command', async () => {
    store.setManager(false)
    expect(await store.advance()).toBe(false)
    answers.POST.mockResolvedValue({ request: { id: 'o', status: 'pending' }, entry: { id: 'e1' } })
    await store.requestOptOut()
    expect(answers.POST).toHaveBeenCalledOnce()
    expect(store.view.optOut).toBe('pending')
    store.apply('9', { type: 'state', queue: testQueue({ version: 6, entries: [testEntry(1, { status: 'opted_out' })] }) })
    expect(store.view.optOut).toBe('approved')
  })

  it('keeps saying who accepted, also after the policy changed', () => {
    store.setManager(false)
    const queue = (version: number, opt_out: 'manager_approval' | 'auto_approve') => {
      const base = testQueue({ version, entries: [testEntry(1, { status: 'opted_out', opt_out_request: { id: 'o', status: 'approved' } as never })] })
      return { ...base, policy: { ...base.policy, opt_out } } as typeof base
    }
    store.apply('1', { type: 'state', queue: queue(6, 'manager_approval') })
    expect(store.view.optOut).toBe('approved')
    store.apply('2', { type: 'state', queue: queue(7, 'auto_approve') })
    expect(store.view.optOut).toBe('approved')
  })
})
