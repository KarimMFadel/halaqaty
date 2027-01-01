import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, expect, it, vi } from 'vitest'
import { PrepareRoundDialog } from '@/features/sessions/room/RoundDialogs'
import { testQueue } from '@/features/sessions/testQueue'
import { show } from '@/test/show'
import type { OpenPart } from './assignment'
import type { Recitation } from './labels'
import { NextAssignmentEditor } from './NextAssignmentEditor'
import { makeRange } from './quran'

const { get, patch, prepareRound } = vi.hoisted(() => ({ get: vi.fn(), patch: vi.fn(), prepareRound: vi.fn() }))
vi.mock('@/auth/store', () => ({ useUser: () => ({ id: 'me', timezone: 'Africa/Cairo' }), useAuth: () => undefined, connectSession: () => {}, onSessionClosed: () => {}, privateStoragePrefix: 'private:' }))
vi.mock('@/api/client', () => ({ connectSession: () => {}, api: { GET: get, PATCH: patch }, unwrap: (answer: unknown) => answer }))
vi.mock('@/features/sessions/liveSession', () => ({ liveSession: { queue: { prepareRound } } }))

const recitation = (change: Partial<Recitation>) =>
  ({ id: 'r', surah_id: 67, from_ayah: 1, to_ayah: 10, type: 'revision', grade: 'good', completed_at: '2026-12-20T18:00:00Z', ...change }) as Recitation
const turns = (...recitations: Recitation[]) => ({ data: recitations.map((entry) => ({ student_id: 's', student_name: 'Yusuf', recitation: entry })) })
const segment = (surah_id: number, from_ayah: number, to_ayah: number, rub: number) => ({ surah_id, from_ayah, to_ayah, juz: 1, hizb: 1, rub })

// jsdom has no modal dialogs.
HTMLDialogElement.prototype.showModal = function () { this.open = true }
HTMLDialogElement.prototype.close = function () { this.open = false }

/** What the server answers, by path. */
let answers: Record<string, unknown>
let parts: OpenPart[]

beforeEach(() => {
  patch.mockReset().mockResolvedValue({ student_id: 's', parts: [] })
  prepareRound.mockReset()
  parts = []
  answers = {
    '/quran/divisions': { juz_names: [], segments: [segment(1, 1, 7, 1), segment(2, 1, 25, 1), segment(2, 26, 43, 2), segment(2, 44, 59, 3)] },
    '/circles/{circleId}/progress/{userId}/sessions': { data: [{ recitations: [
      recitation({ type: 'new_memorization' }),
      recitation({ surah_id: 1, to_surah_id: 2, to_ayah: 25 }),
    ] }], next_cursor: null },
    '/circles/{circleId}/sessions': { data: [
      { id: 'older', status: 'ended', actual_start: '2026-12-13T18:00:00Z' },
      { id: 'latest', status: 'ended', actual_start: '2026-12-20T18:00:00Z' },
      { id: 'now', status: 'active', actual_start: '2026-12-27T18:00:00Z' },
    ] },
    latest: turns(recitation({ type: 'test', to_ayah: 2 })),
    older: turns(recitation({ to_ayah: 15 }), recitation({ to_ayah: 15 }), recitation({ to_ayah: 4 })),
  }
  get.mockReset().mockImplementation(async (path: string, options?: { params?: { path?: { sessionId?: string } } }) => {
    if (path === '/circles/{circleId}/assignments') return { data: [{ student_id: 's', parts }] }
    const answer = answers[options?.params?.path?.sessionId ?? path]
    if (answer === undefined) throw new Error(path)
    return answer
  })
})

/** The range that the open picker shows. */
const shownRange = () => screen.getByText(/^Range:/).textContent?.replace(/[\u2060\u2066-\u2069]/g, '')
const press = async (name: string) => userEvent.click(await screen.findByRole('button', { name }))
const hasLoaded = (path: string) => waitFor(() => expect(get).toHaveBeenCalledWith(path, ...(path === '/quran/divisions' ? [] : [expect.anything()])))

const openEditor = async () => {
  show(<NextAssignmentEditor circleId="c" studentId="s" />)
  await screen.findByRole('button', { name: /Far revision/ })
  await hasLoaded('/circles/{circleId}/progress/{userId}/sessions')
}

it('opens each part where the student stopped in it', async () => {
  await openEditor()
  await press('Choose New memorization')
  await waitFor(() => expect(shownRange()).toBe('Range: Al-Mulk 11–30'))
  await press('Use this range')
  await press('Choose Near revision')
  await waitFor(() => expect(shownRange()).toBe('Range: Al-Baqarah 26–43'))
  await press('Close Near revision')
  await press('Choose Far revision')
  expect(shownRange()).toBe('Range: Al-Fatihah 1–7')
  await press('Close Far revision')
  await press('Save assignment')
  await waitFor(() => expect(patch).toHaveBeenCalled())
  expect(patch.mock.calls[0]?.[1]).toMatchObject({ body: { new_memorization: makeRange(67, 11, 67, 30) } })
  expect(Object.keys(patch.mock.calls[0]?.[1].body)).toEqual(['new_memorization'])
})

it('opens at an open assignment, and at its rest when there is one', async () => {
  parts = [
    { part: 'new_memorization', range: makeRange(71, 1, 71, 28), set_at: '2026-12-20T10:00:00Z' },
    { part: 'revision', range: makeRange(71, 1, 71, 28), rest: makeRange(71, 20, 71, 28), set_at: '2026-12-20T10:00:00Z' },
  ]
  await openEditor()
  await press('Change New memorization')
  expect(shownRange()).toBe('Range: Nuh 1–28')
  await press('Close New memorization')
  await press('Change Near revision')
  expect(shownRange()).toBe('Range: Nuh 20–28')
  await press('Close Near revision')
  await press('Clear New memorization')
  await press('Choose New memorization')
  await waitFor(() => expect(shownRange()).toBe('Range: Al-Mulk 11–30'))
})

it('follows a late answer only until the teacher changes the range', async () => {
  let answer: (value: unknown) => void = () => {}
  const late = new Promise((resolve) => { answer = resolve })
  const divisions = answers['/quran/divisions']
  answers['/quran/divisions'] = late
  answers['/circles/{circleId}/progress/{userId}/sessions'] = { data: [{ recitations: [
    recitation({ surah_id: 2, from_ayah: 26, to_ayah: 43 }),
  ] }], next_cursor: null }
  await openEditor()
  await press('Choose Near revision')
  await waitFor(() => expect(shownRange()).toBe('Range: Al-Baqarah 44–286'))
  await userEvent.selectOptions(screen.getByLabelText('To Ayah'), '50')
  answer(divisions)
  await new Promise((resolve) => setTimeout(resolve, 20))
  expect(shownRange()).toBe('Range: Al-Baqarah 44–50')
})

it("starts a round after the circle's last round of the chosen kind", async () => {
  show(<PrepareRoundDialog queue={testQueue({ round_type: 'new_memorization', surah_id: 2, from_ayah: 1, to_ayah: 5 })} circleId="c" onClose={() => {}} />)
  await waitFor(() => expect(shownRange()).toBe('Range: Al-Mulk 16–30'))
  const type = screen.getByLabelText('Round type')
  await userEvent.selectOptions(type, 'test')
  expect(shownRange()).toBe('Range: Al-Mulk 3–30')
  await userEvent.selectOptions(type, 'old_revision')
  expect(shownRange()).toBe('Range: Al-Fatihah 1–7')
  await userEvent.selectOptions(type, 'new_memorization')
  expect(shownRange()).toBe('Range: Al-Baqarah 6–286')
  await userEvent.selectOptions(screen.getByLabelText('To Ayah'), '20')
  await userEvent.selectOptions(type, 'revision')
  expect(shownRange()).toBe('Range: Al-Baqarah 6–20')
  expect(prepareRound).not.toHaveBeenCalled()
  await press('Confirm')
  expect(prepareRound).toHaveBeenCalledWith({ ...makeRange(2, 6, 2, 20), round_type: 'revision', grading_required: false })
})

it('starts a round after the one that waits in the room', async () => {
  const waiting = { round_type: 'revision', surah_id: 71, from_ayah: 1, to_ayah: 28 } as never
  show(<PrepareRoundDialog queue={testQueue({ next_prepared_round: waiting })} circleId="c" onClose={() => {}} />)
  await waitFor(() => expect(shownRange()).toBe('Range: Al-Jinn 1–28'))
  expect(get).not.toHaveBeenCalledWith('/circles/{circleId}/sessions', expect.anything())
})

it('starts at the beginning when nothing could be read', async () => {
  answers = {}
  show(<PrepareRoundDialog queue={null} circleId="c" onClose={() => {}} />)
  await hasLoaded('/circles/{circleId}/sessions')
  expect(shownRange()).toBe('Range: Al-Fatihah 1–7')
})
