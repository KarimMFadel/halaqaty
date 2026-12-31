import type { Schema } from '@/api/client'
import type { Language } from '@/i18n/locale'
import { quranSurahs, surahById } from '@/lib/quranSurahs'

/** Continuous Ayahs as the contract names them: `to_surah_id` only when the range ends in another Surah. */
export type AyahRange = Schema<'AssignedRange'>
export type DivisionLevel = 'juz' | 'hizb' | 'rub'
interface QuranDivision { number: number; nameArabic: string | null; range: AyahRange }

export const endSurahOf = (range: AyahRange) => range.to_surah_id ?? range.surah_id

export const ayahCountOf = (surahId: number) => surahById(surahId)?.ayahCount ?? 0

export function makeRange(surah: number, fromAyah: number, endSurah: number, toAyah: number): AyahRange {
  return { surah_id: surah, from_ayah: fromAyah, ...(endSurah === surah ? {} : { to_surah_id: endSurah }), to_ayah: toAyah }
}

export const wholeSurah = (surah: number) => makeRange(surah, 1, surah, ayahCountOf(surah))

export const sameRange = (a: AyahRange, b: AyahRange) =>
  a.surah_id === b.surah_id && a.from_ayah === b.from_ayah && endSurahOf(a) === endSurahOf(b) && a.to_ayah === b.to_ayah

/** Moves the start. An end that would come before it moves to the last Ayah. */
export function withFromAyah(range: AyahRange, fromAyah: number): AyahRange {
  const end = endSurahOf(range)
  const isPastEnd = end === range.surah_id && fromAyah > range.to_ayah
  return makeRange(range.surah_id, fromAyah, end, isPastEnd ? ayahCountOf(end) : range.to_ayah)
}

/** Moves the end to another Surah, up to its last Ayah. */
export function withEndSurah(range: AyahRange, endSurah: number): AyahRange {
  if (endSurah === endSurahOf(range)) return range
  return makeRange(range.surah_id, range.from_ayah, endSurah, ayahCountOf(endSurah))
}

/** Keeps a name written in the other script from reordering its neighbours. */
export const isolated = (name: string) => `\u2068${name}\u2069`
/** A word joiner keeps "An-Nas" on one line. */
export const unbrokenSurah = (name: string) => isolated(name.replaceAll('-', '-\u2060'))

export function surahName(surahId: number, language: Language) {
  const surah = quranSurahs[surahId - 1]
  if (!surah) return String(surahId)
  return language === 'ar' ? surah.ar : surah.en
}

/** Numbers and the marks between them, kept in the reading order of the language. */
export const inReadingOrder = (numbers: string, language: Language) => `${language === 'ar' ? '\u2067' : '\u2066'}${numbers}\u2069`

export const ayahNumbers = (from: number, to: number, language: Language) =>
  inReadingOrder(from === to ? `${from}` : `${from}–${to}`, language)

/** "Al-Baqarah 26–43", or both ends: "An-Naba 1 – An-Nas 6". */
export function rangeText(range: AyahRange, language: Language) {
  const start = unbrokenSurah(surahName(range.surah_id, language))
  const end = endSurahOf(range)
  return end === range.surah_id
    ? `${start} ${ayahNumbers(range.from_ayah, range.to_ayah, language)}`
    : `${start} ${range.from_ayah} – ${unbrokenSurah(surahName(end, language))} ${range.to_ayah}`
}

/** Every division of one level, from its first Ayah to its last. */
export function divisionsAt(level: DivisionLevel, { juz_names, segments }: Schema<'QuranDivisions'>): QuranDivision[] {
  const inOrder = [...segments].sort((a, b) => a.surah_id - b.surah_id || a.from_ayah - b.from_ayah)
  const ends = new Map<number, { first: (typeof segments)[number]; last: (typeof segments)[number] }>()
  for (const segment of inOrder) {
    ends.set(segment[level], { first: ends.get(segment[level])?.first ?? segment, last: segment })
  }
  return [...ends].map(([number, { first, last }]) => ({
    number,
    nameArabic: level === 'juz' ? (juz_names[number - 1] ?? null) : null,
    range: makeRange(first.surah_id, first.from_ayah, last.surah_id, last.to_ayah),
  }))
}

type Covered = Schema<'SurahDetail'>['covered_ranges'][number]

/** The gaps between the covered ranges, which the server merged and sorted. */
export function remainingRanges(covered: Covered[], ayahCount: number): Covered[] {
  const gaps: Covered[] = []
  let next = 1
  for (const range of covered) {
    if (range.from_ayah > next) gaps.push({ from_ayah: next, to_ayah: range.from_ayah - 1 })
    next = range.to_ayah + 1
  }
  if (next <= ayahCount) gaps.push({ from_ayah: next, to_ayah: ayahCount })
  return gaps
}
