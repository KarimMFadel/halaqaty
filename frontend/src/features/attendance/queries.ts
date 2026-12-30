import { infiniteQueryOptions, queryOptions } from '@tanstack/react-query'
import { api, unwrap } from '@/api/client'
import type { ExcuseStatus, ExcuseTarget } from './excuses'

export const excuseQuery = (requestId: string) =>
  queryOptions({
    queryKey: ['excuses', 'request', requestId],
    staleTime: 0,
    queryFn: () => unwrap(api.GET('/excuse-requests/{requestId}', { params: { path: { requestId } } })),
  })

/** The requests of a circle by status. Staff get everyone's; a student gets their own. */
export const circleExcusesQuery = (circleId: string, status: ExcuseStatus) =>
  infiniteQueryOptions({
    queryKey: ['excuses', 'circle', circleId, status],
    staleTime: 0,
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (page: { next_cursor: string | null }) => page.next_cursor ?? undefined,
    queryFn: ({ pageParam: cursor }) =>
      unwrap(api.GET('/circles/{circleId}/excuse-requests', { params: { path: { circleId }, query: { status, cursor } } })),
  })

/** The person's own request for one session, or null. Staff of the circle would also be sent other people's. */
export const myExcuseForQuery = (circleId: string, target: ExcuseTarget, myId: string) =>
  queryOptions({
    queryKey: ['excuses', 'mine', circleId, target],
    staleTime: 0,
    queryFn: async () => {
      const { data } = await unwrap(api.GET('/circles/{circleId}/excuse-requests', { params: { path: { circleId }, query: target } }))
      return data.find((request) => request.student_id === myId) ?? null
    },
  })
