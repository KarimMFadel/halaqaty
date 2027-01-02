import { onlineManager, QueryClientProvider } from '@tanstack/react-query'
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { readFileSync } from 'node:fs'
import { MemoryRouter, useLocation } from 'react-router'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { ApiError } from '@/api/errors'
import type { Schema } from '@/api/client'
import { queryClient } from '@/app/queryClient'
import { LocaleProvider } from '@/i18n/locale'
import type { RealtimeEvent } from '@/realtime/realtime'
import { counted, type Counted } from './counts'
import { HomePage } from './HomePage'

type Home = Schema<'Home'>
type Learning = Schema<'HomeLearning'>
type Circles = Schema<'HomeCircles'>

const { get, put, account, realtime } = vi.hoisted(() => ({
  get: vi.fn(),
  put: vi.fn(),
  account: { user: { id: 'u1', display_name: 'أحمد', preferred_language: 'ar', timezone: 'Africa/Cairo' } },
  realtime: { hear: vi.fn() as (event: unknown) => void, reconnect: vi.fn() as () => void },
}))
vi.mock('@/api/client', () => ({
  api: { GET: get, PUT: put },
  unwrap: async (call: Promise<{ data: unknown }>) => (await call).data,
}))
vi.mock('@/auth/store', () => ({
  useUser: () => account.user,
  useAuth: (select: (state: typeof account) => unknown) => select(account),
  onSessionClosed: () => {},
}))
vi.mock('@/realtime/realtime', () => ({
  useRealtimeEvents: (handle: (event: unknown) => void) => { realtime.hear = handle },
  useRealtimeReconnected: (reload: () => void) => { realtime.reconnect = reload },
}))

/** An answer the server's contract test checks too. */
const example = (name: string): Home => JSON.parse(readFileSync(`../docs/contracts/examples/home/${name}.json`, 'utf8'))
const learner = (change: Partial<Learning> = {}): Home => {
  const home = example('student-normal')
  return { ...home, learning: { ...home.learning!, ...change } }
}
const staff = (change: Partial<Circles> = {}): Home => {
  const home = example('staff-normal')
  return { ...home, circles: { ...home.circles!, ...change } }
}
const withSession = (change: Partial<Schema<'HomeSession'>>) => learner({ session: { ...learner().learning!.session!, ...change } })

const answer = (home: Home) => get.mockImplementation(() => Promise.resolve({ data: structuredClone(home) }))
const loads = () => get.mock.calls.length

/** Without the marks that keep names and numbers in order. */
const plain = (text: string | null) => (text ?? '').replace(/[\u2060\u2066-\u2069]/g, '').replace(/\u00a0/g, ' ')
const page = () => plain(document.querySelector('main')!.textContent)
const named = (name: string) => (found: string) => plain(found) === name
const link = (name: string) => screen.getByRole('link', { name: named(name) })
const goldButtons = () => document.querySelectorAll('main .bg-accent:is(a, button)')

function Where() {
  const { pathname, search } = useLocation()
  return <output>{pathname + search}</output>
}
const where = () => document.querySelector('output')!.textContent
const show = () =>
  render(
    <QueryClientProvider client={queryClient}>
      <LocaleProvider><MemoryRouter initialEntries={['/home']}><main><HomePage /></main><Where /></MemoryRouter></LocaleProvider>
    </QueryClientProvider>,
  )
/** Opens Home as after a new start of the site, with nothing loaded before. */
async function showHome(home: Home) {
  queryClient.clear()
  answer(home)
  const view = show()
  await waitFor(() => expect(screen.queryByText(/^(جارٍ التحميل|Loading)$/)).toBeNull())
  return view
}

const reloadWith = (home: Home) => {
  answer(home)
  void queryClient.refetchQueries()
}

let isNarrow = false
beforeEach(() => {
  isNarrow = false
  // Counting down must not depend on how long a test takes.
  vi.useFakeTimers({ toFake: ['Date', 'performance'] })
  vi.stubGlobal('matchMedia', () => ({ matches: isNarrow, addEventListener: () => {}, removeEventListener: () => {} }))
  account.user = { id: 'u1', display_name: 'أحمد', preferred_language: 'ar', timezone: 'Africa/Cairo' }
  queryClient.clear()
  localStorage.clear()
  get.mockReset()
  put.mockReset().mockResolvedValue({ data: { unread_count: 0 } })
})
afterEach(() => {
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

const inEnglish = () => { account.user = { ...account.user, preferred_language: 'en' } }
const notice: RealtimeEvent = { type: 'notification.updated', payload: {} }

describe('loading Home', () => {
  /** Moves the clock and lets the answers arrive. */
  const pass = (ms: number) => act(() => vi.advanceTimersByTimeAsync(ms))
  beforeEach(() => void vi.useFakeTimers())

  it('loads at the first notice of a burst and once more after it, 10 seconds later', async () => {
    answer(learner())
    show()
    await pass(0)
    expect(loads()).toBe(1)
    for (let sent = 0; sent < 5; sent++) act(() => realtime.hear(notice))
    await pass(9_000)
    expect(loads()).toBe(2)
    await pass(1_000)
    expect(loads()).toBe(3)
    await pass(30_000)
    expect(loads()).toBe(3)
  })

  it('does not lose a notice that arrives during the first load', async () => {
    let arrive: (answer: { data: Home }) => void = vi.fn()
    get.mockImplementationOnce(() => new Promise((resolve) => { arrive = resolve }))
    show()
    await pass(0)
    act(() => realtime.hear(notice))
    answer(learner())
    arrive({ data: learner() })
    await pass(0)
    expect(loads()).toBe(2)
  })

  it('loads after the connection returns, and each time the page opens', async () => {
    answer(learner())
    const view = show()
    await pass(0)
    act(() => realtime.reconnect())
    await pass(0)
    expect(loads()).toBe(2)
    view.unmount()
    show()
    await pass(0)
    expect(loads()).toBe(3)
  })

  it('loads every minute while a session is live, because nobody tells an absent member that it ended', async () => {
    answer(example('student-live'))
    show()
    await pass(0)
    await pass(60_000)
    expect(loads()).toBe(2)
    answer(learner())
    await pass(60_010)
    expect(page()).not.toContain('الجلسة مباشرة')
    await pass(600_000)
    expect(loads()).toBe(3)
  })

  it.each([
    ['its start', { state: 'upcoming', starts_at: '2027-01-07T16:20:00Z', ends_at: '2027-01-07T17:00:00Z' }],
    ['its end', { state: 'due', starts_at: '2027-01-07T15:20:00Z', ends_at: '2027-01-07T16:20:00Z' }],
  ] as const)('loads when a planned session reaches %s', async (_, session) => {
    answer(withSession(session))
    show()
    await pass(0)
    await pass(19 * 60_000)
    expect(loads()).toBe(1)
    await pass(60_000)
    expect(loads()).toBe(2)
  })

  it('loads when a session of the circles side starts', async () => {
    answer(staff({ session: { ...staff().circles!.session!, starts_at: '2027-01-07T16:20:00Z' } }))
    show()
    await pass(0)
    await pass(19 * 60_000)
    expect(loads()).toBe(1)
    await pass(60_000)
    expect(loads()).toBe(2)
  })

  it.each([
    ['a session starts', withSession({ starts_at: '2027-01-07T16:20:00Z' }), 20],
    ['the day changes', learner(), 6 * 60],
  ])('asks again soon when the load fails as %s', async (_, home, minutes) => {
    answer(home)
    show()
    await pass(0)
    get.mockRejectedValue(new ApiError(500, null))
    await pass(minutes * 60_000)
    expect(loads()).toBe(2)
    await pass(30_000)
    expect(loads()).toBe(3)
  })

  it('loads when the day changes where the person is, because it says "today" and "tomorrow"', async () => {
    answer(learner({ session: undefined }))
    show()
    await pass(0)
    // Midnight in Cairo is 22:00 UTC, six hours after the answer.
    await pass(6 * 3_600_000 - 1_000)
    expect(loads()).toBe(1)
    answer({ ...learner({ session: undefined }), generated_at: '2027-01-07T22:00:00Z' })
    await pass(1_010)
    expect(loads()).toBe(2)
    expect(page()).toContain('الجمعة 8 يناير')
  })

  it('loads when the person returns to the window, even soon after', async () => {
    answer(learner())
    show()
    await pass(0)
    act(() => void window.dispatchEvent(new Event('visibilitychange')))
    await pass(0)
    expect(loads()).toBe(2)
  })

  it('does not load for an earlier notice after the person left', async () => {
    answer(learner())
    const view = show()
    await pass(0)
    act(() => realtime.hear(notice))
    act(() => realtime.hear(notice))
    await pass(0)
    view.unmount()
    await pass(20_000)
    expect(loads()).toBe(2)
  })

  it('says offline that the first load failed instead of waiting', async () => {
    onlineManager.setOnline(false)
    get.mockRejectedValue(new ApiError(0, null))
    show()
    await pass(10_000)
    onlineManager.setOnline(true)
    expect(page()).toContain('تعذّر تحميل الرئيسية')
  })

  it('leaves out a session in a state from a newer server and keeps the rest', async () => {
    answer(withSession({ state: 'paused' as 'live', starts_at: '2027-01-07T15:00:00Z' }))
    show()
    await pass(0)
    expect(page()).not.toContain('أقل من دقيقة')
    expect(page()).not.toContain('حلقة الفجر، ')
    expect(page()).not.toContain('لا جلسة مقررة')
    expect(link('التقويم. أيام الجلسات في 7 أيام: الجمعة، الثلاثاء')).toBeVisible()
    // The block no longer names the circle, so the assignment does.
    expect(page()).toContain('الملك 23–30 حفظ جديدوالقلم 1–33 مراجعة قريبةبها تكتمل تلاوتك لسورة الملكحلقة الفجرافتح الواجب')
    expect(page()).toContain('سورة المعارج')
    await pass(300_000)
    expect(loads()).toBe(1)
  })

  it('does not load without a pause for a session further away than a timer can wait', async () => {
    answer(withSession({ starts_at: '2027-03-07T16:00:00Z' }))
    show()
    await pass(0)
    await pass(3_600_000)
    expect(loads()).toBe(1)
  })

  it('counts from the time of the server, whatever the clock here says', async () => {
    vi.setSystemTime('2031-05-05T05:05:00Z')
    answer(withSession({ starts_at: '2027-01-07T17:01:30Z' }))
    show()
    await pass(0)
    expect(page()).toContain('بعدساعة')
    await pass(120_000)
    expect(page()).toContain('بعد59دقيقة')
    expect(document.querySelector('main [aria-live], main [role=status], main [role=timer]')).toBeNull()
  })

  it('counts on when the clock here is changed', async () => {
    answer(withSession({ starts_at: '2027-01-07T17:01:30Z' }))
    show()
    await pass(0)
    vi.setSystemTime('2031-05-05T05:05:00Z')
    await pass(120_000)
    expect(page()).toContain('بعد59دقيقة')
  })

  it('says that the time came before the next answer arrives', async () => {
    answer(withSession({ starts_at: '2027-01-07T16:05:00Z' }))
    show()
    await pass(0)
    get.mockReturnValue(new Promise(() => {}))
    await pass(299_000)
    expect(page()).toContain('أقل من دقيقة')
    await pass(1_010)
    expect(page()).toContain('حان الموعد')
  })

  it('offers staff the calendar as soon as the time comes', async () => {
    answer(staff({ session: { ...staff().circles!.session!, starts_at: '2027-01-07T16:05:00Z' } }))
    show()
    await pass(0)
    get.mockReturnValue(new Promise(() => {}))
    expect(screen.queryByRole('link', { name: 'افتح التقويم' })).toBeNull()
    await pass(300_010)
    expect(link('افتح التقويم')).toHaveAttribute('href', '/calendar')
    expect(goldButtons()).toHaveLength(1)
  })

  it('keeps what it showed after a failure and says that it may be old', async () => {
    answer(learner())
    show()
    await pass(0)
    get.mockRejectedValue(new ApiError(500, null))
    act(() => realtime.reconnect())
    await pass(0)
    expect(page()).toContain('قد لا تكون هذه البيانات محدّثة')
    expect(page()).toContain('حلقة الفجر')
    answer(learner())
    await pass(10_000)
    act(() => realtime.reconnect())
    await pass(0)
    expect(page()).not.toContain('قد لا تكون هذه البيانات محدّثة')
  })

  it('says that the first load failed and tries again', async () => {
    get.mockRejectedValue(new ApiError(500, null))
    show()
    await pass(0)
    expect(page()).toContain('تعذّر تحميل الرئيسية')
    expect(page()).toContain('تحقق من الاتصال، ثم حاول مرة أخرى.')
    let arrive: (answer: { data: Home }) => void = vi.fn()
    get.mockImplementationOnce(() => new Promise((resolve) => { arrive = resolve }))
    const again = screen.getByRole('button', { name: 'إعادة المحاولة' })
    again.focus()
    fireEvent.click(again)
    await pass(0)
    expect(page()).toContain('جارٍ التحميل')
    expect(document.querySelector('main')).toContainElement(document.activeElement as HTMLElement)
    arrive({ data: learner() })
    await pass(0)
    expect(page()).toContain('حلقة الفجر')
  })
})

describe('the session block', () => {
  it('says how long is left, where, and what to prepare', async () => {
    await showHome(learner())
    expect(page()).toContain('بعد23ساعةحلقة الفجر، غدًا 5:00 م')
    expect(page()).toContain('الملك 23–30 حفظ جديدوالقلم 1–33 مراجعة قريبةبها تكتمل تلاوتك لسورة الملك')
    expect(link('افتح الواجب')).toHaveAttribute('href', '/progress')
    const calendar = link('التقويم. أيام الجلسات في 7 أيام: الجمعة، الثلاثاء')
    expect(calendar).toHaveAttribute('href', '/calendar')
    expect([...calendar.querySelectorAll('.bg-accent')].map((day) => day.textContent)).toEqual(['جمعة8', 'ثلاثاء12'])
    expect(goldButtons()).toHaveLength(1)
  })

  it('says the same in English', async () => {
    inEnglish()
    await showHome(learner())
    expect(page()).toContain('In23hoursحلقة الفجر · tomorrow 5:00 PM')
    expect(page()).toContain('Al-Mulk 23–30, newand Al-Qalam 1–33, near revisionThis completes Surah Al-Mulk')
    expect(link('Open assignment')).toBeVisible()
    expect(link('Calendar. Days with sessions in 7 days: Friday, Tuesday')).toBeVisible()
  })

  it.each([
    ['2027-01-09T16:00:00Z', 'بعديومين'],
    ['2027-01-09T15:59:00Z', 'بعد47ساعة'],
    ['2027-01-07T16:59:00Z', 'بعد59دقيقة'],
    ['2027-01-07T16:00:30Z', 'بعدأقل من دقيقة'],
    ['2027-02-08T16:00:00Z', 'بعد32يومًاحلقة الفجر، الاثنين 8 فبراير 6:00 م'],
  ])('counts down to %s', async (starts_at, words) => {
    await showHome(withSession({ starts_at }))
    expect(page()).toContain(words)
  })

  it.each([
    ['2027-01-13T15:00:00Z', 'حلقة الفجر، الأربعاء 5:00 م', 'Wednesday 5:00 PM'],
    ['2027-01-14T15:00:00Z', 'حلقة الفجر، الخميس 14 يناير 5:00 م', 'Thursday, January 14, 5:00 PM'],
  ])('adds the date once the weekday could mean another week: %s', async (starts_at, arabic, english) => {
    const view = await showHome(withSession({ starts_at }))
    expect(screen.getByRole('heading', { name: named(arabic) })).toBeVisible()
    view.unmount()
    inEnglish()
    await showHome(withSession({ starts_at }))
    expect(screen.getByRole('heading', { name: named(`حلقة الفجر · ${english}`) })).toBeVisible()
  })

  it('shows only what is left of a part that was begun', async () => {
    const [part] = learner().learning!.assignment!.parts
    await showHome(learner({ assignment: { ...learner().learning!.assignment!, parts: [{ ...part!, rest: { surah_id: 67, from_ayah: 27, to_ayah: 30 } }] } }))
    expect(page()).toContain('بقي الملك 27–30')
    expect(page()).not.toContain('23–30')
  })

  it.each([[false], [true]])('offers only to join while the session is live (narrow: %s)', async (narrow) => {
    isNarrow = narrow
    const live = example('student-live')
    await showHome({ ...live, learning: { ...live.learning!, session: { ...live.learning!.session!, excuse_status: 'pending' } } })
    expect(page()).not.toContain('عذرك بانتظار')
    expect(page().includes('الملك 23–30')).toBe(!narrow)
    const { circle_id, session_id } = example('student-live').learning!.session!
    expect(page()).toContain('الآنالجلسة مباشرة')
    expect(link('انضمام')).toHaveAttribute('href', `/circles/${circle_id}/room/${session_id}`)
    expect(goldButtons()).toHaveLength(1)
    expect(screen.queryByRole('link', { name: 'افتح الواجب' })).toBeNull()
  })

  it.each([[false], [true]])('offers staff nothing to set while the session is live (narrow: %s)', async (narrow) => {
    isNarrow = narrow
    const live = example('staff-live')
    expect(live.circles!.readiness!.without_assignment).not.toHaveLength(0)
    await showHome(live)
    expect(link('انضمام')).toBeVisible()
    expect(screen.queryByText('حدّد الواجب')).toBeNull()
    expect(page().includes('لهم واجب')).toBe(!narrow)
  })

  it('says that the time came, with a button for staff only', async () => {
    const due = { state: 'due', starts_at: '2027-01-07T15:55:00Z', ends_at: '2027-01-07T16:55:00Z' } as const
    const view = await showHome(withSession(due))
    expect(page()).toContain('حان الموعدولم تبدأ الجلسة بعد')
    expect(screen.queryByRole('link', { name: 'افتح التقويم' })).toBeNull()
    expect(screen.queryByRole('link', { name: 'افتح الواجب' })).toBeNull()
    expect(page()).toContain('الملك 23–30 حفظ جديد')
    view.unmount()
    await showHome(staff({ session: { ...staff().circles!.session!, ...due } }))
    expect(link('افتح التقويم')).toHaveAttribute('href', '/calendar')
    expect(goldButtons()).toHaveLength(1)
    expect(page()).toContain('8 من 10 طلاب لهم واجب')
    expect(screen.queryByText('حدّد الواجب')).toBeNull()
  })

  it('says that no session is planned and still shows the assignment', async () => {
    await showHome(learner({ session: undefined, session_days: [] }))
    expect(link('التقويم. لا جلسات في 7 أيام')).toBeVisible()
    expect(page()).toContain('لا جلسة مقررة')
    expect(page()).toContain('حلقة الفجر')
    expect(page()).toContain('الملك 23–30 حفظ جديد')
  })

  it('says that no assignment is set, without a button', async () => {
    await showHome(example('student-quiet'))
    expect(page()).toContain('لم يُحدّد واجب بعديظهر هنا عندما يحدده معلمك')
    expect(goldButtons()).toHaveLength(0)
  })

  it.each([
    ['pending', 'عذرك بانتظار الرد', 1],
    ['approved', 'قُبل عذرك عن هذه الجلسة', 0],
  ] as const)('shows an excuse that is %s', async (excuse_status, words, gold) => {
    await showHome(withSession({ excuse_status }))
    expect(page()).toContain(words)
    expect(link('افتح الواجب')).toBeVisible()
    expect(goldButtons()).toHaveLength(gold)
  })
})

describe('the learning side', () => {
  const cardTitles = () => screen.getAllByRole('heading', { level: 2 }).map((heading) => plain(heading.textContent)).slice(1)

  it('shows the milestone, the grades, the revision and the journey, each opening its page', async () => {
    await showHome(learner())
    const { improvement } = learner().learning!
    expect(link('بقي 6 آيات وتكمل سورة المعارج')).toHaveAttribute('href', '/progress/surahs/70')
    expect(page()).toContain('تلوت 38 من 44 آية')
    expect(link('تحسّنت في سورة القلم 34–52')).toHaveAttribute('href', `/progress/recitations/${improvement!.recitation_id}`)
    expect(page()).toContain('إعادة22 ديسمبرمقبول29 ديسمبرجيد5 ينايرمعلمك: أحسنت، انتبه للمدود.')
    expect(link('سورتان لم تراجعهما منذ 30 يومًا')).toHaveAttribute('href', '/progress?tab=map')
    expect(screen.getByRole('img', { name: /14 حتى 7، 9 حتى 14، 7 حتى 21، 5 حتى 30، 2 بعد 30/ })).toBeVisible()
    expect(link('أتممت تلاوة جزء عمّ، وبدأت في جزأين')).toHaveAttribute('href', '/progress?tab=map')
    expect(screen.getByRole('img', { name: 'الجزء 1 بنسبة 60%، الجزء 29 بنسبة 35%، الجزء 30 مكتمل' })).toBeVisible()
    expect(page()).toContain('سمّعت في آخر 5 جلسات حضرتها')
  })

  it('colours a complete Juz\' fully and a started one in part', async () => {
    await showHome(learner())
    const [first, second, ...others] = screen.getByRole('img', { name: /الجزء 30 مكتمل/ }).children
    expect(first).not.toHaveClass('bg-primary')
    expect(first!.getAttribute('style')).toContain('60%')
    expect(second).not.toHaveAttribute('style')
    expect(others.at(-1)).toHaveClass('bg-primary')
  })

  it('gives the proof only after a weak grade', async () => {
    await showHome(learner({ proof: example('student-weak-grade').learning!.proof }))
    expect(page()).not.toContain('سورة نوح')
    expect(page()).toContain('سمّعت في آخر 5 جلسات حضرتها')
  })

  it('puts a weak grade first, with the proof of an earlier improvement', async () => {
    await showHome(example('student-weak-grade'))
    expect(cardTitles()[0]).toBe('القلم 34–52 تحتاج إلى مراجعة')
    expect(page()).toContain('راجعه قبل جلسة الغد')
    expect(page()).toContain('معلمك: راجع المدود في الآيات الأخيرة.')
    expect(link('سورة نوح بدأتها بدرجة «إعادة»، وأصبحت «ممتاز»')).toHaveAttribute('href', `/progress/recitations/${example('student-weak-grade').learning!.proof!.recitation_id}`)
    expect(page()).not.toContain('سمّعت في آخر')
  })

  it.each([
    ['today', { starts_at: '2027-01-07T19:00:00Z' }, 'راجعه قبل جلسة اليوم'],
    ['next week', { starts_at: '2027-01-14T19:00:00Z' }, 'راجعه قبل الجلسة القادمة'],
    ['in a state from a newer server', { state: 'paused' as 'live' }, 'راجعه قبل جلسة الغد'],
    ['live', { state: 'live' as const }, 'راجعهالقلم'],
    ['never', null, 'راجعهالقلم'],
  ])('asks to review before a session that is %s', async (_, session, words) => {
    const weak = example('student-weak-grade')
    await showHome({ ...weak, learning: { ...weak.learning!, session: session ? { ...weak.learning!.session!, ...session } : undefined } })
    expect(page()).toContain(words)
  })

  it('says what is left from exactly half of a Surah', async () => {
    await showHome(learner({ milestone: { surah_id: 70, ayah_count: 44, covered_ayahs: 22 } }))
    expect(link('بقي 22 آية وتكمل سورة المعارج')).toBeVisible()
  })

  it.each([[false], [true]])('shows all four cards, the weak grade first (narrow: %s)', async (narrow) => {
    isNarrow = narrow
    await showHome(learner({ weak_grade: example('student-weak-grade').learning!.weak_grade }))
    const starts = ['القلم 34–52 تحتاج', 'بقي 6', 'تحسّنت في', 'سورتان لم', 'أتممت', 'الجديد']
    const titles = cardTitles()
    expect(titles).toHaveLength(starts.length)
    starts.forEach((start, index) => expect(titles[index]).toContain(start))
  })

  it('draws even a barely started Juz\' so that it can be seen', async () => {
    await showHome(learner({ journey: { juz: [1, ...Array(29).fill(0)] } }))
    expect(screen.getByRole('img', { name: 'الجزء 1 بنسبة 1%' }).children[0]!.getAttribute('style')).toContain('12%')
  })

  it('counts the Ayahs of a short Surah', async () => {
    await showHome(learner({ milestone: { surah_id: 112, ayah_count: 4, covered_ayahs: 3 } }))
    expect([...document.querySelectorAll('i.flex-1')].map((mark) => mark.classList.contains('bg-primary'))).toEqual([true, true, true, false])
    expect(page()).toContain('تلوت 3 من 4 آيات')
  })

  it('says how much was recited of a Surah that is less than half done', async () => {
    await showHome(learner({ milestone: { surah_id: 2, ayah_count: 286, covered_ayahs: 2 } }))
    expect(page()).toContain('تلوت آيتين من سورة البقرة')
  })

  it.each([
    ['a revision that is due', { milestone: undefined }, ['سورتان لم', 'تحسّنت في', 'أتممت']],
    ['an improvement when no revision is due', { milestone: undefined, revision: { up_to_7: 3, up_to_14: 0, up_to_21: 0, under_30: 0, stale: 0 } }, ['تحسّنت في', 'راجعت كل محفوظك', 'أتممت']],
    ['the journey when there is nothing else', { milestone: undefined, revision: undefined, improvement: undefined }, ['أتممت']],
  ] as const)('starts with %s', async (_, change, starts) => {
    await showHome({ ...learner(change), news: [] })
    const titles = cardTitles()
    expect(titles).toHaveLength(starts.length)
    starts.forEach((start, index) => expect(titles[index]).toContain(start))
  })

  it('shows the empty journey of a member who never recited', async () => {
    await showHome(learner({ milestone: undefined, revision: undefined, improvement: undefined, steady_sessions: undefined, journey: { juz: Array(30).fill(0) } }))
    expect(page()).toContain('أول تلاوة تلوّن أول جزء هنا')
    expect(screen.queryByRole('link', { name: /رحلتك|أول تلاوة/ })).toBeNull()
  })

  it.each([
    [[100, 100, 0], 'أتممت تلاوة جزأين', "2 Juz' complete"],
    [[1, 0, 0], 'بدأت في جزء', "1 Juz' started"],
    [[0, 100, 40], 'أتممت تلاوة الجزء 2، وبدأت في جزء', "Juz' 2 complete, 1 more started"],
  ])('sums up a journey of %s', async (firstJuz, arabic, english) => {
    const journey = { juz: [...firstJuz, ...Array(27).fill(0)] }
    const view = await showHome(learner({ journey }))
    expect(link(arabic)).toBeVisible()
    view.unmount()
    inEnglish()
    await showHome(learner({ journey }))
    expect(link(english)).toBeVisible()
  })
})

describe('the circles side', () => {
  const circleA = '24000000-0000-4000-8000-000000000002'
  const student = (id: string) => `/circles/${circleA}/progress/students/${id}`
  const menuItems = () => screen.getAllByRole('menuitem').map((item) => plain(item.textContent))

  it('says who has no assignment yet and opens the one that is chosen', async () => {
    await showHome(staff())
    expect(page()).toContain('8 من 10 طلاب لهم واجبالباقي: ليان ويوسف')
    fireEvent.click(screen.getByRole('button', { name: 'حدّد الواجب' }))
    expect(menuItems()).toEqual(['ليان', 'يوسف'])
    fireEvent.click(screen.getAllByRole('menuitem')[1]!)
    expect(where()).toBe(student('24000000-0000-4000-8000-000000000028'))
  })

  it('says that one student has an assignment or not, in the singular', async () => {
    inEnglish()
    const readiness = staff().circles!.readiness!
    await showHome(staff({ readiness: { ...readiness, student_count: 1, without_assignment: readiness.without_assignment.slice(0, 1) } }))
    expect(page()).toContain('0 of 1 student has an assignment')
  })

  it.each([[26, 26], [27, 0]])('marks the readiness of %i students with %i marks', async (student_count, marks) => {
    await showHome(staff({ readiness: { ...staff().circles!.readiness!, student_count } }))
    expect(document.querySelectorAll('main i.rounded-full')).toHaveLength(marks)
  })

  it('says nothing of assignments in a circle without students', async () => {
    await showHome(staff({ readiness: { student_count: 0, without_assignment: [] } }))
    expect(page()).not.toContain('لهم واجب')
  })

  it('opens the only student without an assignment at once, and nobody when all are ready', async () => {
    const [layan] = staff().circles!.readiness!.without_assignment
    const view = await showHome(staff({ readiness: { student_count: 2, without_assignment: [layan!] } }))
    expect(page()).toContain('1 من طالبين لهم واجب')
    expect(link('حدّد الواجب')).toHaveAttribute('href', student(layan!.student_id))
    view.unmount()
    await showHome(example('staff-quiet'))
    expect(page()).toContain('كل الطلاب لهم واجب')
    expect(screen.queryByText('حدّد الواجب')).toBeNull()
  })

  it('keeps the keyboard in its place when a reload leaves fewer to choose from', async () => {
    await showHome(staff())
    fireEvent.click(screen.getByRole('button', { name: 'حدّد الواجب' }))
    expect(screen.getAllByRole('menuitem')[0]).toHaveFocus()
    const readiness = staff().circles!.readiness!
    answer(staff({ readiness: { ...readiness, without_assignment: readiness.without_assignment.slice(1) } }))
    act(() => realtime.hear(notice))
    await waitFor(() => expect(link('حدّد الواجب')).toHaveFocus())
    answer(staff({ readiness: { ...readiness, without_assignment: [] } }))
    void queryClient.refetchQueries()
    await waitFor(() => expect(link('التقويم. أيام الجلسات في 7 أيام: الخميس، السبت، الأحد، الثلاثاء')).toHaveFocus())
  })

  it('leaves the keyboard on a control that is still there', async () => {
    await showHome(staff())
    link('1 عذر').focus()
    reloadWith(staff({ needs_you: [] }))
    await waitFor(() => expect(page()).not.toContain('يوسف، قبل'))
    expect(link('1 عذر')).toHaveFocus()
  })

  it.each([
    [1, 'أمر واحد يحتاج إلى ردك', '1 thing needs your answer'],
    [2, 'أمران يحتاجان إلى ردك', '2 things need your answer'],
  ])('says that %i waits', async (count, arabic, english) => {
    const home = staff({ waiting: { join_requests: [{ circle_id: circleA, circle_name: 'حلقة النور', count }], excuses: [], assessments: [] } })
    const view = await showHome(home)
    expect(page()).toContain(arabic)
    view.unmount()
    inEnglish()
    await showHome(home)
    expect(page()).toContain(english)
  })

  it('counts what waits, and opens one entry at once and several through a menu', async () => {
    await showHome(staff())
    const waiting = staff().circles!.waiting
    expect(page()).toContain('5 أمور تحتاج إلى ردك')
    expect(link('2 طلبا انضمام')).toHaveAttribute('href', `/circles/${circleA}/requests`)
    expect(link('1 عذر')).toHaveAttribute('href', `/excuses/${waiting.excuses[0]!.request_id}`)
    fireEvent.click(screen.getByRole('button', { name: '2 سورتان بانتظار تقييمك' }))
    expect(menuItems()).toEqual(['أنس، الأعلى', 'هدى، العلق'])
    fireEvent.click(screen.getAllByRole('menuitem')[1]!)
    const { circle_id, student: huda, surah_id } = waiting.assessments[1]!
    expect(where()).toBe(`/circles/${circle_id}/progress/students/${huda.student_id}/surahs/${surah_id}`)
  })

  it('lists one kind by circle', async () => {
    const row = { circle_id: circleA, circle_name: 'حلقة النور', count: 2 }
    await showHome(staff({ waiting: { join_requests: [], excuses: [row, { circle_id: 'c3', circle_name: 'حلقة الهدى', count: 1, request_id: 'e1' }], assessments: [] } }))
    expect(page()).toContain('3 أمور تحتاج إلى ردك')
    fireEvent.click(screen.getByRole('button', { name: '3 أعذار' }))
    expect(menuItems()).toEqual(['حلقة النور (2)', 'حلقة الهدى (1)'])
    fireEvent.click(screen.getAllByRole('menuitem')[0]!)
    expect(where()).toBe(`/circles/${circleA}/excuses`)
  })

  it.each([
    ['a teacher', 'staff-quiet', 'رددت على كل الطلبات والأعذار، وقيّمت كل السور.'],
    ['a supervisor, who assesses nothing', 'supervisor-quiet', 'رددت على كل الطلبات والأعذار.'],
  ])('says that nothing waits for %s', async (_, name, words) => {
    await showHome(example(name))
    expect(page()).toContain(`لا شيء بانتظارك${words}`)
  })

  it('lists who has not recited for long, each opening their progress', async () => {
    const view = await showHome(staff())
    expect(page()).toContain('آخر تلاوة: يوسف، قبل 23 يومًا')
    expect(link('عمر16 يومًا')).toHaveAttribute('href', student('24000000-0000-4000-8000-00000000002a'))
    const [, , layan] = staff().circles!.needs_you
    view.unmount()
    await showHome(staff({ needs_you: [layan!] }))
    expect(page()).toContain('ليان: لا تلاوة منذ الانضمام قبل 14 يومًا')
  })

  it('shows the last sessions, the good news and the Surah to watch', async () => {
    const news = staff().circles!.good_news!
    await showHome(staff({ good_news: { ...news, students: news.students.map((completion) => ({ ...completion, circle_id: circleA })) } }))
    expect(page()).toContain('حلقة النور، آخر 6 جلسات')
    expect(link('تلا 8 من 10، أعلى عدد')).toHaveAttribute('href', `/circles/${circleA}/progress/sessions/24000000-0000-4000-8000-000000000037`)
    expect(link('3 طلاب أتموا سورة هذا الأسبوع')).toHaveAttribute('href', `/circles/${circleA}/progress`)
    expect(page()).toContain('مريم، وأنس، وهدى')
    expect(link('عبس صعبة على 4 طلاب')).toHaveAttribute('href', `/circles/${circleA}/progress`)
    expect(page()).toContain('5 درجات ضعيفة في 30 يومًا. اقترحها لجولة مراجعة.')
  })

  it('draws the attendance of a circle against its students, and names one session by its circle only', async () => {
    const last = staff().circles!.last_sessions!
    await showHome(staff({ last_sessions: { ...last, sessions: [{ ...last.sessions[0]!, students: 20, attended: 10, recited: 5 }] } }))
    const column = screen.getByRole('img', { name: /من تلا ممن حضر/ }).querySelector('i')!
    // The number above a full column takes the other quarter.
    expect(column).toHaveStyle({ height: '37.5%' })
    expect(column.querySelector('i')).toHaveStyle({ height: '50%' })
    expect(page()).toContain('حلقة النورتلا 5 من 20')
  })

  it('asks whose circle to open when the good news comes from several', async () => {
    const news = staff().circles!.good_news!
    const [first, second, third] = news.students
    await showHome(staff({ good_news: { ...news, students: [first!, { ...second!, circle_id: 'c9' }, third!] } }))
    fireEvent.click(screen.getByRole('button', { name: '3 طلاب أتموا سورة هذا الأسبوع' }))
    expect(menuItems()[0]).toBe('مريم، النبأ')
    expect(menuItems()).toHaveLength(3)
    fireEvent.click(screen.getAllByRole('menuitem')[1]!)
    expect(where()).toBe('/circles/c9/progress')
  })

  it('calls the last session a new high only when it is', async () => {
    const last = staff().circles!.last_sessions!
    await showHome(staff({ last_sessions: { ...last, sessions: last.sessions.slice(0, 2) } }))
    expect(link('تلا 6 من 10')).toBeVisible()
    expect(page()).toContain('آخر جلستين')
  })

  it('does not call it a new high when an earlier session was as high', async () => {
    const last = staff().circles!.last_sessions!
    const [first, ...others] = last.sessions
    await showHome(staff({ last_sessions: { ...last, sessions: [{ ...first!, recited: 8 }, ...others] } }))
    expect(link('تلا 8 من 10')).toBeVisible()
  })

  it('names one student with the Surah they completed, and counts those it does not name', async () => {
    const news = staff().circles!.good_news!
    const view = await showHome(staff({ good_news: { student_count: 1, students: news.students.slice(0, 1) } }))
    expect(link('إتمام سورة النبأ هذا الأسبوع: مريم')).toBeVisible()
    view.unmount()
    await showHome(staff({ good_news: { ...news, student_count: 5 } }))
    expect(page()).toContain('مريم، أنس، هدى، +2')
    reloadWith(staff({ good_news: { student_count: 2, students: news.students.slice(0, 2) } }))
    await waitFor(() => expect(link('طالبان أتمّا سورة هذا الأسبوع')).toBeVisible())
  })
})

describe('both sides and none', () => {
  const sideButton = (name: string) => screen.getByRole('button', { name })

  it('switches at once and remembers the side for this account', async () => {
    const view = await showHome(example('both-normal'))
    expect(page()).toContain('بانتظارك في كل حلقاتك')
    fireEvent.click(sideButton('حفظي'))
    expect(page()).toContain('رحلتك في القرآن')
    expect(sideButton('حفظي')).toHaveAttribute('aria-pressed', 'true')
    expect(loads()).toBe(1)
    view.unmount()

    const again = await showHome(example('both-normal'))
    expect(page()).toContain('رحلتك في القرآن')
    again.unmount()
    account.user = { ...account.user, id: 'u2' }
    await showHome(example('both-normal'))
    expect(page()).toContain('بانتظارك في كل حلقاتك')
  })

  it('says on the button of the hidden side that its session is live', async () => {
    await showHome({ ...example('both-normal'), learning: example('student-live').learning })
    fireEvent.click(sideButton('حفظي الآن'))
    expect(screen.queryByRole('button', { name: /الآن/ })).toBeNull()
  })

  it('offers a new person three ways to start', async () => {
    await showHome(example('new-account'))
    expect(screen.getAllByRole('link').map((option) => option.getAttribute('href'))).toEqual(['/circles?tab=discover', '/circles/join', '/circles/new'])
    expect(page()).toContain('أول تلاوة تلوّن أول جزء هنا')
    expect(screen.queryByRole('group')).toBeNull()
  })

  it('puts the waiting answers above them, and keeps the journey of who left', async () => {
    await showHome({ ...example('new-account'), start: { invitations: 1, join_requests: 2, journey: learner().learning!.journey } })
    expect(link('لديك دعوة')).toHaveAttribute('href', '/my-invitations')
    expect(link('طلبا انضمام بانتظار الرد')).toHaveAttribute('href', '/circles')
    expect(page()).toContain('أتممت تلاوة جزء عمّ، وبدأت في جزأين')
  })
})

describe('what is new', () => {
  const [messages, grade, excuse] = example('student-normal').news
  const row = (words: string) => screen.getByRole('link', { name: (name) => plain(name).startsWith(words) })
  const showNews = (...news: Home['news']) => showHome({ ...learner(), news })

  it('opens a grade and marks only its notice as read', async () => {
    await showNews(messages!, grade!, excuse!)
    fireEvent.click(row('وصلت درجة القلم 34–52'))
    expect(where()).toBe(`/progress/recitations/${grade!.source_ref.id}`)
    await waitFor(() => expect(put).toHaveBeenCalledTimes(1))
    expect(put).toHaveBeenCalledWith('/notifications/{notificationId}/read', { params: { path: { notificationId: grade!.notification_id } } })
  })

  it('marks a line that is opened in a new tab with the middle button, and no other button', async () => {
    await showNews(grade!)
    const line = row('وصلت درجة')
    fireEvent(line, new MouseEvent('auxclick', { bubbles: true, button: 2 }))
    expect(put).not.toHaveBeenCalled()
    fireEvent(line, new MouseEvent('auxclick', { bubbles: true, button: 1 }))
    await waitFor(() => expect(put).toHaveBeenCalledTimes(1))
    // Home is still open, so the line must leave it.
    await waitFor(() => expect(loads()).toBe(2))
  })

  it('keeps apart two new members of one circle', async () => {
    const joined = (id: string) => ({ type: 'student_joined_circle', count: 1, created_at: '2027-01-06T10:00:00Z', source_ref: { type: 'circle' as const, id: 'c9' }, notification_id: id, circle_id: 'c9', circle_name: 'حلقة النور' })
    const warnings = vi.spyOn(console, 'error').mockImplementation(() => {})
    await showNews(joined('n1'), joined('n2'))
    expect(screen.getAllByRole('link', { name: /عضو جديد/ })).toHaveLength(2)
    reloadWith({ ...learner(), news: [joined('n2')] })
    await waitFor(() => expect(screen.getAllByRole('link', { name: /عضو جديد/ })).toHaveLength(1))
    expect(warnings).not.toHaveBeenCalled()
    warnings.mockRestore()
  })

  it('opens the chat without marking a notice, and marks nothing by itself', async () => {
    await showNews(messages!)
    expect(put).not.toHaveBeenCalled()
    fireEvent.click(row('4 رسائل في حلقة الفجر'))
    expect(where()).toBe(`/circles/${messages!.circle_id}/chat`)
    expect(put).not.toHaveBeenCalled()
  })

  const base = { source_ref: { type: 'circle', id: 'c9' }, count: 1, created_at: '2027-01-06T10:00:00Z' } as const
  it.each([
    ['an accepted excuse', excuse!, 'قُبل عذرك عن جلسة السبت', `/excuses/${excuse!.source_ref.id}`],
    ['a refused excuse', { ...excuse!, excuse_status: 'rejected' as const }, 'لم يُقبل عذرك عن جلسة السبت', `/excuses/${excuse!.source_ref.id}`],
    ['an excuse for a session long ago', { ...excuse!, session_starts_at: '2026-12-19T15:00:00Z' }, 'قُبل عذرك عن جلسة 19 ديسمبر', `/excuses/${excuse!.source_ref.id}`],
    ['private messages', { ...base, type: 'private_message', count: 2, person: { user_id: 'u7', display_name: 'محمود' } }, 'رسالتان من محمود', '/chats/u7'],
    ['a new member', { ...base, type: 'student_joined_circle', circle_id: 'c9', circle_name: 'حلقة النور' }, 'عضو جديد في حلقة النور', '/circles/c9/members'],
    ['a grade without its range', { ...grade!, range: undefined }, 'نُشر تقييم تلاوتك', `/progress/recitations/${grade!.source_ref.id}`],
    ['an excuse without its decision', { ...excuse!, excuse_status: undefined }, 'هناك تحديث على طلب العذر', `/excuses/${excuse!.source_ref.id}`],
    ['messages of a circle that is closed to them', { ...messages!, circle_name: undefined }, 'رسالة جديدة في الحلقة', '/notifications'],
    ['a member of a circle that is closed to them', { ...base, type: 'student_joined_circle', circle_id: 'c9' }, 'انضم عضو جديد إلى حلقتك', '/notifications'],
    ['another type', { ...base, type: 'circle_archived' }, 'أُرشفت الحلقة', '/circles/c9'],
    ['a type from a newer server', { ...base, type: 'new_thing' }, 'إشعار جديد', '/notifications'],
  ])('says and opens %s', async (_, item, words, path) => {
    await showNews(item)
    expect(row(words)).toHaveAttribute('href', path)
  })

  it('is left out when there is nothing', async () => {
    await showNews()
    expect(page()).not.toContain('الجديد')
  })
})

describe('a narrow screen', () => {
  beforeEach(() => { isNarrow = true })

  it('keeps the order of the phone and leaves out the seven days', async () => {
    await showHome(staff())
    expect(screen.queryByRole('link', { name: /التقويم/ })).toBeNull()
    expect(screen.getAllByRole('heading', { level: 2 }).map((heading) => plain(heading.textContent))).toEqual([
      'حلقة النور، اليوم 8:00 م', '5 أمور تحتاج إلى ردك', 'تلا 8 من 10، أعلى عدد', 'آخر تلاوة: يوسف، قبل 23 يومًا', '3 طلاب أتموا سورة هذا الأسبوع', 'عبس صعبة على 4 طلاب', 'الجديد',
    ])
    expect(page()).toContain('أيضًا: عمر وليان')
    fireEvent.click(screen.getByRole('button', { name: named('آخر تلاوة: يوسف، قبل 23 يومًا') }))
    expect(screen.getAllByRole('menuitem').map((item) => plain(item.textContent))).toEqual(staff().circles!.needs_you.map(({ student, circle_name }) => `${student.display_name}، ${circle_name}`))
    const { circle_id, student } = staff().circles!.needs_you[1]!
    fireEvent.click(screen.getAllByRole('menuitem')[1]!)
    expect(where()).toBe(`/circles/${circle_id}/progress/students/${student.student_id}`)
  })

  it('opens the only student who needs staff at once', async () => {
    const [only] = staff().circles!.needs_you
    await showHome(staff({ needs_you: [only!] }))
    expect(link('آخر تلاوة: يوسف، قبل 23 يومًا')).toHaveAttribute('href', `/circles/${only!.circle_id}/progress/students/${only!.student.student_id}`)
  })

  it('gives a card that stands alone its full form', async () => {
    const view = await showHome(learner({ revision: undefined }))
    expect(page()).toContain('أداؤك في الموضع نفسه')
    expect(page()).toContain('معلمك: أحسنت')
    view.unmount()
    await showHome(staff({ needs_you: [], good_news: undefined }))
    expect(page()).toContain('حلقة النور، آخر 6 جلسات')
    cleanup()
    await showHome(staff({ last_sessions: undefined }))
    expect(page()).toContain('آخر تلاوة: يوسف، قبل 23 يومًا')
    expect(page()).not.toContain('أيضًا')
  })

  it('shows a climb between the two grades it has room for', async () => {
    const improvement = learner().learning!.improvement!
    const [repeat, , good] = improvement.steps
    await showHome(learner({ improvement: { ...improvement, steps: [{ ...good!, grade: 'excellent', completed_at: '2026-12-01T10:00:00Z' }, repeat!, good!] } }))
    const steps = within(link('تحسّنت في سورة القلم').closest('section')!).getAllByRole('listitem')
    expect(steps.map((step) => step.textContent)).toEqual(['إعادة', 'جيد'])
  })
})

it('uses the right Arabic form for every count', () => {
  const forms = (word: Counted) => [1, 2, 3, 11, 100].map((count) => counted(word, count, 'ar'))
  expect(forms('day')).toEqual(['يوم', 'يومين', '3 أيام', '11 يومًا', '100 يوم'])
  expect(forms('student')).toEqual(['طالب واحد', 'طالبان', '3 طلاب', '11 طالبًا', '100 طالب'])
  expect(counted('student', 2, 'ar', true)).toBe('طالبين')
  expect([1, 2].map((count) => counted('ayah', count, 'en'))).toEqual(['1 Ayah', '2 Ayahs'])
})
