import { queryOptions, useQueries, type QueryClient } from '@tanstack/react-query'
import { api, unwrap, type Schema } from '@/api/client'
import { addDays } from './localDates'
import { monthsUntil, nextChanged, nextOccurrence } from './schedulePlan'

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

/**
 * The next day the circle really meets, or null while it is not known. The plan gives the next
 * unchanged day; only the calendar knows where a changed occurrence went, so it is asked until that day.
 */
export function useNextMeeting({ id, plan, stopped_from_local_date: stopped, occurrence_versions: versions }: Schedule): string | null {
  const changed = new Set(Object.keys(versions ?? {}))
  const planned = nextOccurrence(plan, undefined, changed)
  const lastChanged = [...changed].sort().at(-1)
  // A plan that has ended can still have a last occurrence that was moved past its end.
  const months = stopped || !lastChanged ? [] : monthsUntil(planned ?? addDays(lastChanged, 31), plan)
  const calendars = useQueries({ queries: months.map(calendarQuery) })
  if (stopped || calendars.some(({ isPending }) => isPending)) return null
  const moved = nextChanged(calendars.flatMap(({ data }) => data?.items ?? []), id, changed, plan)
  return moved && (!planned || moved < planned) ? moved : planned
}

/** After a plan changed: the circle's schedule, its sessions and everyone's calendar. */
export const reloadPlans = (client: QueryClient, circleId: string) =>
  Promise.all([
    client.invalidateQueries({ queryKey: ['calendar'] }),
    client.invalidateQueries({ queryKey: ['circle', circleId] }),
  ])
