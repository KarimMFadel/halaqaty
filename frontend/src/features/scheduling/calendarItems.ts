import type { Schema } from '@/api/client'
import { localDate } from '@/lib/dates'

export type CalendarItem = Schema<'CalendarItem'>

export const isManager = (item: CalendarItem) => item.viewer_role === 'teacher' || item.viewer_role === 'supervisor'

/** A planned session that staff start from the calendar once its time comes. */
const mayStart = (item: CalendarItem) =>
  item.state === 'scheduled' && isManager(item) && Boolean(item.schedule_id ? item.original_local_date : item.session_id)

/** Whether staff may start the session now: its start has come and its end has not. */
export const canStart = (item: CalendarItem, now: number) =>
  mayStart(item) && now >= Date.parse(item.starts_at) && now < Date.parse(item.ends_at)

/** When the answer of `canStart` changes next for any of the items, or null. */
export function nextStartChange(items: CalendarItem[], now: number): number | null {
  const edges = items.filter(mayStart).flatMap((item) => [Date.parse(item.starts_at), Date.parse(item.ends_at)])
  const later = edges.filter((edge) => edge > now)
  return later.length ? Math.min(...later) : null
}

/** A one-off session that staff may still edit or cancel. */
export type OpenOneOff = CalendarItem & { session_id: string; version: number }
export const isOpenOneOff = (item: CalendarItem): item is OpenOneOff =>
  !item.schedule_id && Boolean(item.session_id) && item.version != null && item.state === 'scheduled' && isManager(item)

/**
 * Whether the card offers the student an excuse. A completed session does not
 * say here whether the student attended, so only an earlier request is shown.
 */
export const hasExcuseEntry = (item: CalendarItem) =>
  item.viewer_role === 'student' && (item.excuse_request != null || item.state === 'scheduled' || item.state === 'active')

/** Items by the local day they start on. Days outside the month are left out. */
export function itemsByDay(items: CalendarItem[], month: string, timeZone: string): Map<string, CalendarItem[]> {
  const days = new Map<string, CalendarItem[]>()
  for (const item of items) {
    const day = localDate(item.starts_at, timeZone)
    if (day.startsWith(month)) days.set(day, [...(days.get(day) ?? []), item])
  }
  return days
}
