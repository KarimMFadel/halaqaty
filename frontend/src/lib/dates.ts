import type { Language } from '@/i18n/locale'

// Western digits in both languages, like the app.
const tag = (language: Language) => (language === 'ar' ? 'ar-EG-u-nu-latn' : 'en-US')
const cache = new Map<string, Intl.DateTimeFormat>()

function format(value: Date | string, language: Language, options: Intl.DateTimeFormatOptions) {
  const key = language + JSON.stringify(options)
  let formatter = cache.get(key)
  if (!formatter) cache.set(key, (formatter = new Intl.DateTimeFormat(tag(language), options)))
  return formatter.format(typeof value === 'string' ? new Date(value) : value)
}

/** `17 ديسمبر 2026` or `December 17, 2026`, in the person's own time zone. */
export const fullDate = (value: Date | string, language: Language, timeZone?: string) =>
  format(value, language, { day: 'numeric', month: 'long', year: 'numeric', timeZone })

/** `17 ديسمبر` or `December 17`. */
export const dayMonth = (value: Date | string, language: Language, timeZone?: string) =>
  format(value, language, { day: 'numeric', month: 'long', timeZone })

export const weekday = (value: Date | string, language: Language, timeZone?: string) =>
  format(value, language, { weekday: 'long', timeZone })

/** 12-hour clock time that stays on one line. */
export const clockTime = (value: Date | string, language: Language, timeZone?: string) =>
  format(value, language, { hour: 'numeric', minute: '2-digit', hour12: true, timeZone }).replace(/\s/g, '\u00A0')

/** `YYYY-MM-DD` of a moment in a time zone. */
export const localDate = (value: Date | string, timeZone?: string) =>
  new Intl.DateTimeFormat('en-CA', { year: 'numeric', month: '2-digit', day: '2-digit', timeZone }).format(new Date(value))

const quarter = 900_000
/** The moment a new day starts after `from` in a time zone. Days of 23 and 25 hours count too, and every zone changes its day at a quarter of an hour. */
export function nextDayStart(from: number, timeZone: string): number {
  const today = localDate(new Date(from), timeZone)
  let last = Math.floor(from / quarter)
  let next = last + 101
  while (next - last > 1) {
    const middle = Math.floor((last + next) / 2)
    if (localDate(new Date(middle * quarter), timeZone) === today) last = middle
    else next = middle
  }
  return next * quarter
}
