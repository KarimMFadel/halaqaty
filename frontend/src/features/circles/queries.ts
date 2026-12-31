import { infiniteQueryOptions, queryOptions, useQueryClient } from '@tanstack/react-query'
import { api, unwrap } from '@/api/client'
import { myCirclesQuery, type CircleRole } from './useCircle'

export const myCirclesByRoleQuery = (role: CircleRole) =>
  queryOptions({
    queryKey: ['circles', 'mine', role],
    queryFn: async () => (await unwrap(api.GET('/circles', { params: { query: { role } } }))).data ?? [],
  })

/** All my circles, or only those where I have one role. */
export const myCirclesIn = (role: CircleRole | null) => (role ? myCirclesByRoleQuery(role) : myCirclesQuery)

export const discoverQuery = (search: string) =>
  infiniteQueryOptions({
    queryKey: ['circles', 'discover', search],
    queryFn: ({ pageParam }) =>
      unwrap(api.GET('/circles/discover', { params: { query: { query: search || undefined, cursor: pageParam } } })),
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (page) => page.next_cursor ?? undefined,
  })

export const myJoinRequestsQuery = queryOptions({
  queryKey: ['circles', 'my-join-requests'],
  queryFn: async () => (await unwrap(api.GET('/users/me/join-requests'))).data,
})

export const myInvitationsQuery = queryOptions({
  queryKey: ['circles', 'my-invitations'],
  queryFn: async () => (await unwrap(api.GET('/users/me/circle-invitations'))).data,
})

export const myOwnershipRequestsQuery = queryOptions({
  queryKey: ['circles', 'my-ownership-requests'],
  queryFn: () => unwrap(api.GET('/users/me/ownership-transfers')),
})

/** The circles I own and their last ownership request. The contract shows ownership nowhere else. */
export const ownedCirclesQuery = queryOptions({
  queryKey: ['account', 'closure'],
  queryFn: () => unwrap(api.GET('/auth/me/closure')),
})

export const joinRequestsQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['circle', circleId, 'join-requests'],
    queryFn: async () => (await unwrap(api.GET('/circles/{circleId}/join-requests', { params: { path: { circleId } } }))).data,
  })

export const circleInvitationsQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['circle', circleId, 'invitations'],
    queryFn: async () => (await unwrap(api.GET('/circles/{circleId}/invitations', { params: { path: { circleId } } }))).data,
  })

/** The live session of a circle, if there is one. */
export const liveSessionQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['circle', circleId, 'sessions', 'live-one'],
    queryFn: async () => {
      const page = await unwrap(api.GET('/circles/{circleId}/sessions', { params: { path: { circleId }, query: { status: 'active' } } }))
      // The server answers with every session, whatever `status` asks for.
      return page.data?.find((session) => session.status === 'active') ?? null
    },
  })

/** Loads a circle and every list of circles again after a change. */
export function useReloadCircles() {
  const queryClient = useQueryClient()
  return (circleId?: string) =>
    Promise.all([
      queryClient.invalidateQueries({ queryKey: ['circles'] }),
      circleId && queryClient.invalidateQueries({ queryKey: ['circle', circleId] }),
    ])
}
