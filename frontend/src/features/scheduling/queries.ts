import { queryOptions, type QueryClient } from '@tanstack/react-query'
import { api, unwrap, type Schema } from '@/api/client'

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

/** After a plan changed: the circle's schedule, its sessions and everyone's calendar. */
export const reloadPlans = (client: QueryClient, circleId: string) =>
  Promise.all([
    client.invalidateQueries({ queryKey: ['calendar'] }),
    client.invalidateQueries({ queryKey: ['circle', circleId] }),
  ])
