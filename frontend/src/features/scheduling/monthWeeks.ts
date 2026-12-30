import { addDays, daysBetween, weekdayOf } from './localDates'

/** The week starts on Saturday in both languages. */
export const weekOrder = [6, 0, 1, 2, 3, 4, 5] as const

/** `YYYY-MM` moved by some months. */
export function addMonths(month: string, count: number): string {
  const [year = 0, number = 1] = month.split('-').map(Number)
  return new Date(Date.UTC(year, number - 1 + count, 1)).toISOString().slice(0, 7)
}

/** The weeks of a month. Days of the months around it are null. */
export function monthWeeks(month: string): (string | null)[][] {
  const first = `${month}-01`
  const length = daysBetween(first, `${addMonths(month, 1)}-01`)
  const blanks = weekOrder.indexOf(weekdayOf(first) as (typeof weekOrder)[number])
  return Array.from({ length: Math.ceil((blanks + length) / 7) }, (_, week) =>
    Array.from({ length: 7 }, (_, column) => {
      const day = week * 7 + column - blanks
      return day < 0 || day >= length ? null : addDays(first, day)
    }),
  )
}
