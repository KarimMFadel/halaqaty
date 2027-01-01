import { describe, expect, it } from 'vitest'
import { ApiError } from '@/api/errors'
import type { Schema } from '@/api/client'
import { fromNewerServer } from '@/test/show'
import { canSave, clearPart, dueRange, emptyDraft, inPartOrder, setPart, togglePart, type OpenPart } from './assignment'
import { canExcuse } from './AttendanceHistory'
import { progressLabels, type Recitation } from './labels'
import { lastWeekBefore, monthThrough } from './periods'
import { isUnavailable } from './queries'
import { divisionsAt, makeRange, rangeText, remainingRanges, wholeSurah, withEndSurah, withFromAyah } from './quran'
import { countStatuses, hasOnlyTests } from './QuranMap'
import { reportContent, reportPhrases } from './reportPicture'
import { matchesName, matchesNumber, matchesSurah } from './search'
import { summarizeSession } from './sessionSummary'
import { axisTop } from './WeeklyAyahs'

const plain = (text: string) => text.replace(/[\u2060\u2066-\u2069]/g, '')

const recitation = (change: Partial<Recitation> = {}): Recitation => ({
  id: 'r1', session_id: 's1', circle_id: 'c1', circle_name: 'النور', surah_id: 78, surah_name_arabic: 'النبأ', surah_name_transliterated: 'An-Naba',
  from_ayah: 1, to_ayah: 20, type: 'revision', grade: 'good', notes: null, completed_at: '2026-12-20T18:00:00Z', updated_after_access: false, ...change,
})

it('names values of a newer server neutrally', () => {
  const labels = progressLabels('en')
  expect([labels.recitationType(fromNewerServer), labels.grade(fromNewerServer)]).toEqual(['Unknown', 'Unknown'])
  const parts = [{ part: fromNewerServer }, { part: 'revision' }] as OpenPart[]
  expect(inPartOrder(parts).map(({ part }) => part)).toEqual(['revision', fromNewerServer])
})

describe('ranges', () => {
  it('names the end Surah only when it differs', () => {
    expect(makeRange(2, 5, 2, 9)).toEqual({ surah_id: 2, from_ayah: 5, to_ayah: 9 })
    expect(makeRange(78, 1, 114, 6)).toEqual({ surah_id: 78, from_ayah: 1, to_surah_id: 114, to_ayah: 6 })
  })
  it('never leaves the end before the start', () => {
    expect(withFromAyah(makeRange(2, 1, 2, 10), 11)).toEqual(makeRange(2, 11, 2, 286))
    expect(withFromAyah(makeRange(2, 1, 2, 10), 10)).toEqual(makeRange(2, 10, 2, 10))
    expect(withFromAyah(makeRange(2, 1, 3, 10), 200)).toEqual(makeRange(2, 200, 3, 10))
  })
  it('ends a moved range at the last Ayah of its new Surah', () => {
    expect(withEndSurah(makeRange(113, 2, 113, 5), 114)).toEqual(makeRange(113, 2, 114, 6))
    expect(withEndSurah(makeRange(113, 2, 114, 3), 113)).toEqual(makeRange(113, 2, 113, 5))
    expect(withEndSurah(makeRange(113, 2, 114, 3), 114)).toEqual(makeRange(113, 2, 114, 3))
  })
  it('takes a whole Surah', () => expect(wholeSurah(1)).toEqual(makeRange(1, 1, 1, 7)))
  it('writes one Ayah, several, and two Surahs', () => {
    expect(plain(rangeText(makeRange(2, 26, 2, 43), 'en'))).toBe('Al-Baqarah 26–43')
    expect(plain(rangeText(makeRange(2, 26, 2, 26), 'ar'))).toBe('البقرة 26')
    expect(plain(rangeText(makeRange(78, 1, 114, 6), 'en'))).toBe('An-Naba 1 – An-Nas 6')
  })
  it('finds what is left of a Surah', () => {
    expect(remainingRanges([], 7)).toEqual([{ from_ayah: 1, to_ayah: 7 }])
    expect(remainingRanges([{ from_ayah: 1, to_ayah: 7 }], 7)).toEqual([])
    expect(remainingRanges([{ from_ayah: 2, to_ayah: 3 }, { from_ayah: 5, to_ayah: 5 }], 7)).toEqual([{ from_ayah: 1, to_ayah: 1 }, { from_ayah: 4, to_ayah: 4 }, { from_ayah: 6, to_ayah: 7 }])
  })
  it('joins segments into divisions in Mushaf order', () => {
    const segment = (surah_id: number, from_ayah: number, to_ayah: number, juz: number, rub: number) =>
      ({ surah_id, from_ayah, to_ayah, juz, hizb: juz, rub, surah_name_arabic: '', surah_name_transliterated: '' })
    const divisions = { juz_names: ['آلم', 'سيقول'], segments: [segment(2, 142, 252, 2, 3), segment(2, 1, 141, 1, 2), segment(1, 1, 7, 1, 1)] }
    expect(divisionsAt('juz', divisions)).toEqual([
      { number: 1, nameArabic: 'آلم', range: makeRange(1, 1, 2, 141) },
      { number: 2, nameArabic: 'سيقول', range: makeRange(2, 142, 2, 252) },
    ])
    expect(divisionsAt('rub', divisions)[0]).toEqual({ number: 1, nameArabic: null, range: makeRange(1, 1, 1, 7) })
  })
})

describe('next assignment', () => {
  const stored: OpenPart = { part: 'revision', range: makeRange(2, 1, 2, 20), rest: makeRange(2, 11, 2, 20), set_at: '2026-12-20T10:00:00Z' }
  it('is due only in a session that began after it was set', () => {
    expect(dueRange([stored], 'revision', '2026-12-20T11:00:00Z')).toEqual(stored.rest)
    expect(dueRange([{ ...stored, rest: undefined }], 'revision', '2026-12-20T11:00:00Z')).toEqual(stored.range)
    expect(dueRange([stored], 'revision', stored.set_at)).toBeNull()
    expect(dueRange([stored], 'revision', null)).toBeNull()
    expect(dueRange([stored], 'test', '2026-12-20T11:00:00Z')).toBeNull()
  })
  it('sends only what was changed, and not while a range is open', () => {
    const opened = togglePart(emptyDraft, 'revision', stored.range)
    expect(canSave(emptyDraft)).toBe(false)
    expect(togglePart(opened, 'new_memorization', null)).toBe(opened)
    const changed = setPart(opened, 'revision', makeRange(3, 1, 3, 5))
    expect(changed).toEqual({ changes: { revision: makeRange(3, 1, 3, 5) }, opened: null })
    expect(canSave(changed)).toBe(true)
    expect(canSave(togglePart(changed, 'old_revision', null))).toBe(false)
  })
  it('clears a stored part, and forgets one that was never stored', () => {
    const changed = setPart(emptyDraft, 'revision', stored.range)
    expect(clearPart(changed, 'revision', true).changes).toEqual({ revision: null })
    expect(clearPart(changed, 'revision', false).changes).toEqual({})
  })
})

describe('search', () => {
  const baqarah = { surah_id: 2, name_arabic: 'البقرة', name_transliterated: 'Al-Baqarah' }
  it.each(['', '2', '٢', 'بقره', 'سورة البقرة', 'albaq', 'Al-Baqarah'])('finds a Surah by %j', (query) => expect(matchesSurah(query, baqarah)).toBe(true))
  it.each(['3', '!', 'آل عمران'])('does not find it by %j', (query) => expect(matchesSurah(query, baqarah)).toBe(false))
  it('matches digits and names in any spelling', () => {
    expect(matchesNumber('٣', 13)).toBe(true)
    expect(matchesNumber('x', 13)).toBe(false)
    expect(matchesName('احمد', 'أَحمد علي')).toBe(true)
    expect(matchesName('...', 'أحمد')).toBe(false)
  })
})

describe('Quran map', () => {
  const surah = (status: Schema<'SurahStatus'>, covered_ayahs = 0) => ({ status, covered_ayahs }) as Schema<'SurahProgress'>
  it('counts every status, also those without a Surah', () => {
    expect(countStatuses([surah('memorized'), surah('not_started'), surah('not_started')]).map(({ count }) => count)).toEqual([1, 0, 0, 0, 2])
  })
  it('tells a Surah that was only tested', () => {
    expect(hasOnlyTests(surah('not_started', 4))).toBe(true)
    expect(hasOnlyTests(surah('not_started'))).toBe(false)
    expect(hasOnlyTests(surah('in_progress', 4))).toBe(false)
  })
})

describe('labels', () => {
  const ar = progressLabels('ar', 'Africa/Cairo')
  const en = progressLabels('en', 'Africa/Cairo')
  it('rounds without claiming nothing or everything', () => {
    expect([0, 0.2, 49.5, 99.9, 100].map(en.percent)).toEqual(['0%', '1%', '50%', '99%', '100%'])
  })
  it('calls a rate without sessions missing, not zero', () => {
    expect(en.rate({ numerator: 0, denominator: 0, percent: null })).toBe('Not available')
    expect(en.rate({ numerator: 0, denominator: 3, percent: 0 })).toBe('0%')
  })
  it('counts sessions in Arabic', () => expect([1, 2, 3, 11, 100].map(ar.sessions)).toEqual(['جلسة واحدة', 'جلستين', '3 جلسات', '11 جلسة', '100 جلسة']))
  it('names deleted and unnamed people', () => {
    expect(ar.person(null)).toBe('مستخدم محذوف')
    expect(plain(ar.person('Member'))).toBe('عضو')
  })
  it('gives a status it does not know words', () => expect(en.outcome('later' as Schema<'AssessmentOutcome'>)).toBe('Unknown decision'))
})

describe('periods', () => {
  it('ends last week on the Friday before', () => {
    expect(lastWeekBefore('2026-12-19')).toEqual({ from_date: '2026-12-12', to_date: '2026-12-18' }) // a Saturday
    expect(lastWeekBefore('2026-12-18')).toEqual({ from_date: '2026-12-05', to_date: '2026-12-11' }) // a Friday
    expect(lastWeekBefore('2027-01-01')).toEqual({ from_date: '2026-12-19', to_date: '2026-12-25' })
  })
  it('starts the month on its first day', () => expect(monthThrough('2026-12-19')).toEqual({ from_date: '2026-12-01', to_date: '2026-12-19' }))
  it('gives the chart an even top that holds the largest week', () => {
    for (const largest of [1, 2, 3, 7, 10, 35, 99, 101, 640]) {
      expect(axisTop(largest)).toBeGreaterThanOrEqual(largest)
      expect(axisTop(largest) % 2).toBe(0)
    }
  })
})

describe('who may see and do what', () => {
  it('treats a refusal as lost access, and anything else as worth a retry', () => {
    expect([401, 403, 404].map((status) => isUnavailable(new ApiError(status, null)))).toEqual([true, true, true])
    expect([0, 409, 429, 500].some((status) => isUnavailable(new ApiError(status, null)))).toBe(false)
  })
  it('offers an excuse only for a missed session of a circle the student is still in', () => {
    const circles = [{ circle_id: 'c1', is_active_member: true }, { circle_id: 'left', is_active_member: false }]
    expect(canExcuse({ attendance_status: 'absent', circle_id: 'c1' }, circles)).toBe(true)
    expect(canExcuse({ attendance_status: 'excused', circle_id: 'c1' }, circles)).toBe(true)
    expect(canExcuse({ attendance_status: 'late', circle_id: 'c1' }, circles)).toBe(false)
    expect(canExcuse({ attendance_status: null, circle_id: 'c1' }, circles)).toBe(false)
    expect(canExcuse({ attendance_status: 'absent', circle_id: 'left' }, circles)).toBe(false)
  })
})

describe('session report', () => {
  const attendance = (user_id: string | null, display_name: string | null, status: Schema<'AttendanceStatus'> = 'present') =>
    ({ session_id: 's1', user_id, display_name, status, source: 'automatic' as const })
  it('groups who recited, who did not, and deleted people', () => {
    const summary = summarizeSession(
      [attendance('b', 'Badr'), attendance('a', 'Adam', 'absent'), attendance('n', ''), attendance(null, null)],
      [{ student_id: 'b', student_name: 'Badr', recitation: recitation() }, { student_id: 'z', student_name: 'Zayd', recitation: recitation({ id: 'r2' }) }],
    )
    expect(summary.recited.map(({ name }) => name)).toEqual(['Badr', 'Zayd'])
    expect(summary.notRecited.map(({ name }) => name)).toEqual(['Adam', 'Member'])
    expect(summary.deleted).toHaveLength(1)
  })
  const report = { language: 'en' as const, assignment: [], phrases: [], ownWords: '' }
  it('leaves out empty parts', () => {
    expect(reportContent({ ...report, student: { id: 'a', name: 'Adam', turns: [] } }).sections).toEqual([])
  })
  it('softens a repeat, and keeps the words in their order', () => {
    const { sections } = reportContent({
      ...report, student: { id: 'a', name: 'Adam', turns: [recitation({ grade: 'repeat' })] },
      phrases: [reportPhrases[1]!, reportPhrases[0]!], ownWords: ' Well done \n\n',
    })
    expect(sections[0]?.rows[0]?.beside).toBeUndefined()
    expect(sections[0]?.rows[0]?.under?.text).toBe('To be recited again after more practice')
    expect(sections[1]?.lines).toEqual(['May Allah bless this effort.', 'Attention and focus were good.', 'Well done'])
  })
})
