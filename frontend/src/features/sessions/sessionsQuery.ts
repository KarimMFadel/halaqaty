import { queryOptions, useQueryClient } from '@tanstack/react-query'
import { useEffect } from 'react'
import { api, unwrap } from '@/api/client'
import { realtime, useRealtimeEvents, useRealtimeReconnected } from '@/realtime/realtime'

const liveListRefresh = 30_000

export const sessionsQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['circle', circleId, 'sessions', 'all'],
    queryFn: async () => (await unwrap(api.GET('/circles/{circleId}/sessions', { params: { path: { circleId }, query: { limit: 100 } } }))).data ?? [],
    // Only the people in a session hear that it ended, so a list that shows a live one asks.
    refetchInterval: ({ state }) => state.data?.some((session) => session.status === 'active') && liveListRefresh,
  })

/** Reads the circle's sessions again when one starts or ends. */
export function useFollowSessions(circleId: string) {
  const client = useQueryClient()
  const reload = () => void client.invalidateQueries({ queryKey: ['circle', circleId, 'sessions'] })
  useEffect(() => realtime.subscribe(`circle.${circleId}`), [circleId])
  useRealtimeEvents(({ type }) => (type === 'session.started' || type === 'session.ended') && reload())
  useRealtimeReconnected(reload)
}
