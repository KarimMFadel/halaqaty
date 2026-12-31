import { useQueries, useQuery } from '@tanstack/react-query'
import { useUser } from '@/auth/store'
import { canOpenDirectChat } from '@/features/circles/roleRules'
import { circleMembersQuery, myCirclesQuery, type CircleMember, type CircleRole } from '@/features/circles/useCircle'

export interface Person { userId: string; name: string; role: CircleRole }

/** Everyone this person may write to in private, once each, from the members of their active circles. */
export function directPeople(circles: readonly CircleMember[][], myId: string): Person[] {
  const people = new Map<string, Person>()
  for (const members of circles) {
    const myRole = members.find((member) => member.user_id === myId)?.role
    if (!myRole) continue
    for (const member of members) {
      const { user_id: userId, display_name: name = '', role } = member
      if (!userId || !role || people.has(userId) || !canOpenDirectChat({ userId: myId, role: myRole, isArchived: false }, member)) continue
      people.set(userId, { userId, name, role })
    }
  }
  return [...people.values()].sort((a, b) => a.name.localeCompare(b.name))
}

export function useDirectPeople() {
  const { id: myId } = useUser()
  const circles = useQuery(myCirclesQuery)
  const members = useQueries({ queries: (circles.data ?? []).map(({ id = '' }) => circleMembersQuery(id)) })
  return {
    people: directPeople(members.flatMap(({ data }) => (data ? [data] : [])), myId),
    isLoading: circles.isPending || members.some(({ isPending }) => isPending),
    error: members.find(({ error }) => error)?.error,
    retry: () => members.forEach((query) => query.isError && void query.refetch()),
  }
}
