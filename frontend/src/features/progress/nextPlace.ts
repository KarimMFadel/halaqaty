import type { Schema } from '@/api/client'
import { quranSurahs } from '@/lib/quranSurahs'
import type { Recitation } from './labels'
import { ayahCountOf, divisionsAt, endSurahOf, makeRange, sameRange, wholeSurah, type AyahRange, type DivisionLevel } from './quran'

/** Where a range picker opens when nothing is known. */
export const firstRange = makeRange(1, 1, 1, 7)

const levels: DivisionLevel[] = ['juz', 'hizb', 'rub']

/**
 * Where a range picker opens after `last`. It only saves scrolling: nothing is
 * chosen until the teacher confirms it.
 *
 * A whole Juz, Hizb or Rub' leads to the next one of its size once `divisions`
 * are loaded. Otherwise the rest of the Surah follows, then the next Surah.
 * Null after the end of the Quran.
 */
export function rangeAfter(last: AyahRange, divisions: Schema<'QuranDivisions'> | undefined): AyahRange | null {
  const surah = endSurahOf(last)
  const endsSurah = last.to_ayah >= ayahCountOf(surah)
  // Some Surahs are also exactly one Rub', such as Al-Qalam. Whoever recited one of them chose a Surah.
  const isOneSurah = endsSurah && last.surah_id === surah && last.from_ayah === 1
  for (const level of divisions && !isOneSurah ? levels : []) {
    const all = divisionsAt(level, divisions!)
    const number = all.find(({ range }) => sameRange(range, last))?.number
    const next = number && all.find((division) => division.number === number + 1)
    if (next) return next.range
  }
  if (!endsSurah) return makeRange(surah, last.to_ayah + 1, surah, ayahCountOf(surah))
  return surah < quranSurahs.length ? wholeSurah(surah + 1) : null
}

const rangeOf = (recitation: Recitation) =>
  makeRange(recitation.surah_id, recitation.from_ayah, endSurahOf(recitation), recitation.to_ayah)

/** The student's latest recitation in rounds of `type`, without those that start in a Surah of `outside`. */
export const lastRecitation = (sessions: { recitations: Recitation[] }[], type: string, outside?: AyahRange) =>
  sessions
    .flatMap(({ recitations }) => recitations.filter((recitation) => recitation.type === type))
    .filter(({ surah_id }) => !outside || surah_id < outside.surah_id || surah_id > endSurahOf(outside))
    .reduce<Recitation | undefined>((last, next) => (last && Date.parse(last.completed_at) >= Date.parse(next.completed_at) ? last : next), undefined)

/** Where the student goes on after `last`. "Repeat" asks for the same range again, as for an open assignment (F-021, Q4). */
export function placeAfter(last: Recitation | undefined, divisions: Schema<'QuranDivisions'> | undefined): AyahRange | null {
  if (!last) return null
  return last.grade === 'repeat' ? rangeOf(last) : rangeAfter(rangeOf(last), divisions)
}

/**
 * Where the student goes on in rounds of `type`, after their `sessions`.
 *
 * Many students memorise from An-Nas upward. Whoever finished a Surah right
 * after the one that follows it goes on to the Surah before it. Revision always
 * follows the order of the Mushaf.
 */
export function nextPlace(sessions: { recitations: Recitation[] }[], type: string, divisions: Schema<'QuranDivisions'> | undefined): AyahRange | null {
  const last = lastRecitation(sessions, type)
  if (last && type === 'new_memorization' && last.grade !== 'repeat' && last.surah_id > 1) {
    const end = endSurahOf(last)
    const endsSurah = last.to_ayah >= ayahCountOf(end)
    if (endsSurah && lastRecitation(sessions, type, rangeOf(last))?.surah_id === end + 1) return wholeSurah(last.surah_id - 1)
  }
  return placeAfter(last, divisions)
}

/**
 * The circle's latest round of `type`, from the turns of its `sessions`, newest
 * session first and oldest turn first.
 *
 * The server keeps what each student recited, not the round's own range. Most
 * students recite the round's range, so the most common one stands for it; the
 * later one when several are equally common.
 */
export function lastRoundRange(sessions: { recitation: Recitation }[][], type: string): AyahRange | null {
  for (const turns of sessions) {
    const ranges = turns.flatMap(({ recitation }) => (recitation.type === type ? [rangeOf(recitation)] : []))
    const count = (range: AyahRange) => ranges.filter((other) => sameRange(other, range)).length
    const [first, ...rest] = ranges
    if (first) return rest.reduce((common, range) => (count(range) >= count(common) ? range : common), first)
  }
  return null
}
