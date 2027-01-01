import { useMemo } from 'react'
import { progressLabels } from '@/features/progress/labels'
import { rangeText, surahName, unbrokenSurah, type AyahRange } from '@/features/progress/quran'
import { useLocale } from '@/i18n/locale'
import { clockTime, dayMonth, localDate, weekday } from '@/lib/dates'
import { useViewerTimeZone } from '@/lib/useDateTexts'
import { counted, type Counted } from './counts'

type Moment = string | number
/** How many names a sentence holds before it only counts. */
const namedAtMost = 3

/** The words that several cards of Home share. The sentences are in docs/engineering/design/HOME_COPY.md. */
export function useHomeTexts() {
  const { language, t } = useLocale()
  const zone = useViewerTimeZone()
  return useMemo(() => {
    const labels = progressLabels(language, zone)
    /** Calendar days from `now` to a moment, in the person's zone. */
    const daysTo = (moment: Moment, now: Moment) =>
      (Date.parse(localDate(new Date(moment), zone)) - Date.parse(localDate(new Date(now), zone))) / 86_400_000
    /** A weekday while it names one day, and the date further away. */
    const dayName = (moment: Moment, now: Moment) =>
      Math.abs(daysTo(moment, now)) < 7 ? weekday(new Date(moment), language, zone) : dayMonth(new Date(moment), language, zone)
    return {
      ...labels,
      zone,
      daysTo,
      dayName,
      count: (word: Counted, count: number, isObject = false) => counted(word, count, language, isObject),
      range: (range: AyahRange) => rangeText(range, language),
      surahOf: (surahId: number) => unbrokenSurah(surahName(surahId, language)),
      /** Day and time of a coming session, as they stand after the circle's name. */
      sessionTime: (startsAt: string, now: number) => {
        const days = daysTo(startsAt, now)
        const near = days === 0 ? t('اليوم', 'today') : days === 1 ? t('غدًا', 'tomorrow') : weekday(startsAt, language, zone)
        const date = days < 7 ? '' : t(` ${dayMonth(startsAt, language, zone)}`, `, ${dayMonth(startsAt, language, zone)},`)
        return `${near}${date} ${clockTime(startsAt, language, zone)}`
      },
      names: (names: (string | null)[], total = names.length) => {
        const shown = names.slice(0, namedAtMost).map(labels.person)
        const rest = total - shown.length
        if (rest > 0) return [...shown, `+${rest}`].join(t('، ', ', '))
        const last = shown.pop() ?? ''
        if (shown.length === 0) return last
        return `${shown.join(t('، و', ', '))}${t(shown.length > 1 ? '، و' : ' و', ' and ')}${last}`
      },
    }
  }, [language, zone, t])
}
export type HomeTexts = ReturnType<typeof useHomeTexts>
