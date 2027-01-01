import { queryOptions, useQuery } from '@tanstack/react-query'
import { useParams } from 'react-router'
import { api, unwrap, type Schema } from '@/api/client'
import { useUser } from '@/auth/store'

/** The server also sends `is_private`, which the contract's `Circle` leaves out. */
export type Circle = Schema<'Circle'> & { is_private?: boolean }
export type CircleMember = Schema<'CircleMember'>
export type CircleRole = NonNullable<CircleMember['role']>

export const circleQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['circle', circleId, 'detail'],
    queryFn: (): Promise<Circle> => unwrap(api.GET('/circles/{circleId}', { params: { path: { circleId } } })),
  })

export const circleMembersQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['circle', circleId, 'members'],
    queryFn: async () => (await unwrap(api.GET('/circles/{circleId}/members', { params: { path: { circleId } } }))).data ?? [],
  })

export const myCirclesQuery = queryOptions({
  queryKey: ['circles', 'mine'],
  queryFn: async () => (await unwrap(api.GET('/circles'))).data ?? [],
})

/** The circle of the current page. `CircleLayout` shows its pages only once it is loaded. */
export function useCircle(): Circle & { id: string } {
  const { circleId = '' } = useParams()
  const { data } = useQuery(circleQuery(circleId))
  if (!data) throw new Error('useCircle needs a page inside CircleLayout')
  return { ...data, id: circleId }
}

/** The person's own role in the circle of the current page. `isStaff` is a teacher or a supervisor. */
export function useCircleRole(): { role: CircleRole; isStaff: boolean } {
  const { circleId = '' } = useParams()
  const { id } = useUser()
  const { data } = useQuery(circleMembersQuery(circleId))
  const role = data?.find((member) => member.user_id === id)?.role
  if (!role) throw new Error('useCircleRole needs a page inside CircleLayout')
  return { role, isStaff: isStaffRole(role) }
}

/** Names the staff roles, so a role of a newer server gives no more than a student has. */
export const isStaffRole = (role: CircleRole | undefined) => role === 'teacher' || role === 'supervisor'
