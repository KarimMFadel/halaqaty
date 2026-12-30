import { queryOptions, useQueries, type QueryClient } from '@tanstack/react-query'
import { api, unwrap, type Schema } from '@/api/client'
import { wallClock } from '@/lib/timeZones'
import { addDays } from './localDates'
import { todayIn } from './schedulePlan'

export type Schedule = Schema<'Schedule'>

/** The person's sessions of one `YYYY-MM` across their circles, with the overlaps between them. */
export const calendarQuery = (month: string) =>
  queryOptions({
    queryKey: ['calendar', month],
    queryFn: async () => {
      const { items, warnings } = await unwrap(api.GET('/calendar/me', { params: { query: { month } } }))
      return { items, warnings: warnings.warnings }
    },
  })

export const schedulesQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['circle', circleId, 'schedules'],
    queryFn: async () => (await unwrap(api.GET('/circles/{circleId}/schedules', { params: { path: { circleId } } }))).data,
  })

/** The occurrences of a schedule that were cancelled (null) or moved (their new day), by their original day. Undefined while loading. */
export function useChangedOccurrences({ id, plan, occurrence_versions: versions }: Schedule) {
  const today = todayIn(plan.timezone)
  const days = Object.keys(versions ?? {}).filter((day) => day >= today.slice(0, 8))
  // A moved occurrence is listed in the month it moved to.
  const months = [...new Set(days.flatMap((day) => [day.slice(0, 7), addDays(`${day.slice(0, 7)}-28`, 7).slice(0, 7)]))]
  return useQueries({
    queries: months.map(calendarQuery),
    combine: (answers) => {
      if (answers.some((answer) => answer.isPending)) return undefined
      const items = answers.flatMap(({ data }) => data?.items ?? []).filter((item) => item.schedule_id === id)
      return new Map(items.flatMap((item): [string, string | null][] => {
        const original = item.original_local_date
        if (!original || !days.includes(original)) return []
        const day = wallClock(item.starts_at, plan.timezone).date
        if (item.state === 'cancelled') return [[original, null]]
        return day === original ? [] : [[original, day]]
      }))
    },
  })
}

/** After a plan changed: the circle's schedule, its sessions and everyone's calendar. */
export const reloadPlans = (client: QueryClient, circleId: string) =>
  Promise.all([
    client.invalidateQueries({ queryKey: ['calendar'] }),
    client.invalidateQueries({ queryKey: ['circle', circleId] }),
  ])
