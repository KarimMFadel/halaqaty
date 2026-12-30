import { useQuery } from '@tanstack/react-query'
import { api, unwrap } from '@/api/client'
import { assignmentParts, dueRange } from '@/features/progress/assignment'
import type { AyahRange } from '@/features/progress/quran'
import type { LiveView } from '../liveSession'
import { currentTurn } from '../turns'

export interface DueAssignment {
  /** What is left of the assignment of the person whose turn this is about. */
  range: AyahRange | null
  /** It may still arrive. */
  isLoading: boolean
  /** Set when it could not be read, so the round's range is used. */
  retry: (() => void) | null
}

/** For staff, the current student's assignment for this round; for a student, their own. */
export function useDueAssignment({ circleId, session, queue: state, isModerator, userId }: LiveView): DueAssignment {
  const queue = state?.queue ?? null
  const studentId = isModerator ? currentTurn(queue)?.student_id : userId
  const hasPart = assignmentParts.some((part) => part === queue?.round_type)
  const query = useQuery({
    // A completed turn uses part of the assignment up, so it is read again with every turn.
    queryKey: ['progress', 'assignments', 'live', session?.id, isModerator, queue?.round_id, studentId, queue?.entries.filter((entry) => entry.status === 'completed').length],
    enabled: Boolean(circleId && studentId && hasPart && session?.actual_start),
    queryFn: async () => {
      if (!isModerator) {
        const { data } = await unwrap(api.GET('/students/me/assignments'))
        return data.find((assignment) => assignment.circle_id === circleId)?.parts ?? []
      }
      const { data } = await unwrap(api.GET('/circles/{circleId}/assignments', { params: { path: { circleId: circleId ?? '' } } }))
      return data.find((assignment) => assignment.student_id === studentId)?.parts ?? []
    },
  })
  return {
    range: query.data && hasPart ? dueRange(query.data, queue?.round_type, session?.actual_start) : null,
    isLoading: query.isLoading,
    retry: query.isError && isModerator ? () => void query.refetch() : null,
  }
}
