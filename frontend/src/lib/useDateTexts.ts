import { useMemo } from 'react'
import { useUser } from '@/auth/store'
import { useLocale } from '@/i18n/locale'
import { clockTime, dayMonth, fullDate, localDate, weekday } from './dates'
import { viewerTimeZone } from './viewerTimeZone'

/** The IANA zone that shows times to the signed-in person. */
export const useViewerTimeZone = () => viewerTimeZone(useUser().timezone)

/** Dates in words, in the person's own language and time zone. */
export function useDateTexts() {
  const { language, isRtl } = useLocale()
  const zone = useViewerTimeZone()
  return useMemo(() => {
    const yearOf = (value: Date | string) => localDate(value, zone).slice(0, 4)
    /** Day and month, with the year unless it is the current one. */
    const date = (value: Date | string, options?: { withYear?: boolean }) =>
      options?.withYear || yearOf(value) !== yearOf(new Date()) ? fullDate(value, language, zone) : dayMonth(value, language, zone)
    const time = (value: Date | string) => clockTime(value, language, zone)
    /** Weekday, day and time of a session or a decision. */
    const dateTime = (value: Date | string) =>
      `${weekday(value, language, zone)}${isRtl ? '' : ','} ${date(value)}${isRtl ? '،' : ','} ${time(value)}`
    return { zone, date, time, dateTime }
  }, [zone, language, isRtl])
}
