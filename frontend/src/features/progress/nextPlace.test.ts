import { describe, expect, it } from 'vitest'
import type { Schema } from '@/api/client'
import type { Recitation } from './labels'
import { lastRecitation, lastRoundRange, placeAfter, rangeAfter } from './nextPlace'
import { makeRange } from './quran'

const segment = (surah_id: number, from_ayah: number, to_ayah: number, rub: number) =>
  ({ surah_id, from_ayah, to_ayah, rub, hizb: Math.ceil(rub / 4), juz: Math.ceil(rub / 8), surah_name_arabic: '', surah_name_transliterated: '' })
/** The first five quarters, and some around the end of Juz 29 and the start of Juz 30. */
const divisions: Schema<'QuranDivisions'> = {
  juz_names: [],
  segments: [
    segment(1, 1, 7, 1), segment(2, 1, 25, 1), segment(2, 26, 43, 2), segment(2, 44, 59, 3), segment(2, 60, 74, 4), segment(2, 75, 91, 5),
    segment(68, 1, 52, 226), segment(69, 1, 52, 227), segment(70, 1, 18, 227),
    segment(78, 1, 40, 233), segment(79, 1, 46, 233), segment(80, 1, 42, 234), segment(81, 1, 29, 234),
  ],
}

const recitation = (change: Partial<Recitation> = {}) =>
  ({ id: 'r', surah_id: 67, from_ayah: 1, to_ayah: 10, type: 'revision', grade: 'good', completed_at: '2026-12-20T18:00:00Z', ...change }) as Recitation

describe('the place after a range', () => {
  it.each([
    ['inside a Surah: its rest', makeRange(67, 1, 67, 10), makeRange(67, 11, 67, 30)],
    ['one Ayah before the end', makeRange(67, 1, 67, 29), makeRange(67, 30, 67, 30)],
    ['the end of a Surah: the next one', makeRange(67, 20, 67, 30), makeRange(68, 1, 68, 52)],
    ['inside the second Surah', makeRange(78, 30, 79, 20), makeRange(79, 21, 79, 46)],
    ['the end of the Quran: nothing', makeRange(112, 1, 114, 6), null],
    ["a Rub' inside a Surah", makeRange(2, 26, 2, 43), makeRange(2, 44, 2, 59)],
    ["a Rub' across Surahs", makeRange(1, 1, 2, 25), makeRange(2, 26, 2, 43)],
    ['a Hizb', makeRange(1, 1, 2, 74), makeRange(2, 75, 2, 91)],
    ["a Rub' that ends with a Surah", makeRange(78, 1, 79, 46), makeRange(80, 1, 81, 29)],
    ["a whole Surah, even where it is a Rub'", makeRange(68, 1, 68, 52), makeRange(69, 1, 69, 52)],
  ])('%s', (_, last, next) => expect(rangeAfter(last, divisions)).toEqual(next))

  it("takes a Rub' like any other range without divisions", () => {
    expect(rangeAfter(makeRange(2, 26, 2, 43), undefined)).toEqual(makeRange(2, 44, 2, 286))
  })
})

describe('what the student recited last in a part', () => {
  it('is the latest of that kind only', () => {
    const sessions = [
      { recitations: [
        recitation({ id: 'near' }),
        recitation({ id: 'early', type: 'new_memorization', completed_at: '2026-12-20T18:00:00Z' }),
        recitation({ id: 'late', type: 'new_memorization', completed_at: '2026-12-20T18:30:00Z' }),
      ] },
      { recitations: [recitation({ id: 'old', type: 'new_memorization', completed_at: '2026-12-13T18:00:00Z' })] },
    ]
    expect(lastRecitation(sessions, 'new_memorization')?.id).toBe('late')
    expect(lastRecitation(sessions, 'revision')?.id).toBe('near')
    expect(lastRecitation(sessions, 'old_revision')).toBeUndefined()
  })
  it('is recited again after the grade "Repeat"', () => {
    expect(placeAfter(recitation({ grade: 'repeat' }), divisions)).toEqual(makeRange(67, 1, 67, 10))
    expect(placeAfter(recitation({ grade: null }), divisions)).toEqual(makeRange(67, 11, 67, 30))
    expect(placeAfter(undefined, divisions)).toBeNull()
  })
})

describe("the circle's last round of a kind", () => {
  const turns = (...recitations: Recitation[]) => recitations.map((entry) => ({ recitation: entry }))
  it('is the range that most students recited in the latest session', () => {
    const sessions = [
      turns(recitation({ type: 'test', to_ayah: 2 })),
      turns(recitation({ to_ayah: 15 }), recitation({ to_ayah: 15 }), recitation({ to_ayah: 4 })),
      turns(recitation({ to_ayah: 30 })),
    ]
    expect(lastRoundRange(sessions, 'revision')).toEqual(makeRange(67, 1, 67, 15))
    expect(lastRoundRange(sessions, 'test')).toEqual(makeRange(67, 1, 67, 2))
    expect(lastRoundRange(sessions, 'old_revision')).toBeNull()
  })
  it('is the later one when no range is more common', () => {
    expect(lastRoundRange([turns(recitation({ to_ayah: 15 }), recitation({ from_ayah: 16, to_ayah: 20 }))], 'revision')).toEqual(makeRange(67, 16, 67, 20))
  })
})
