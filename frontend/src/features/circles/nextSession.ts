import type { Schema } from '@/api/client'

export type CalendarItem = Schema<'CalendarItem'>

/** The first planned session that has not started yet. */
export function nextSession(items: CalendarItem[], now: Date): CalendarItem | null {
  const upcoming = items.filter((item) => item.state === 'scheduled' && new Date(item.starts_at) > now)
  return upcoming.sort((a, b) => Date.parse(a.starts_at) - Date.parse(b.starts_at))[0] ?? null
}

/** `YYYY-MM` after the given one. */
export function monthAfter(month: string): string {
  const [year = 0, number = 0] = month.split('-').map(Number)
  return number === 12 ? `${year + 1}-01` : `${year}-${String(number + 1).padStart(2, '0')}`
}
