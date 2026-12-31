import { useQuery } from '@tanstack/react-query'
import { useLocation, useParams, useSearchParams } from 'react-router'
import { circleQuery } from '@/features/circles/useCircle'
import { formerCirclesPath, staffPath } from './paths'
import { circleProgressQuery, formerCirclesQuery, isUnavailable, mapQuery, type Scope } from './queries'

/** The circle whose staff pages are open, for its current staff or for former staff. */
export function useStaffCircle() {
  const { circleId = '' } = useParams()
  const isFormer = useLocation().pathname.startsWith(formerCirclesPath)
  const circle = useQuery({ ...circleQuery(circleId), enabled: !isFormer })
  const former = useQuery({ ...formerCirclesQuery, enabled: isFormer })
  const circleName = isFormer ? former.data?.find((entry) => entry.circle_id === circleId)?.circle_name : circle.data?.name
  return { circleId, circleName, isFormer, base: staffPath(circleId, isFormer) }
}

/**
 * The student whose progress staff have open, and how far their access goes.
 *
 * The student's map in this circle says what the server allows: whether the
 * reader may assess and see the student's other circles, and when former staff
 * lost access.
 */
export function useStaffStudent() {
  const { studentId = '' } = useParams()
  const [search, setSearch] = useSearchParams()
  const circle = useStaffCircle()
  const { circleId } = circle
  const own: Scope = { kind: 'student', circleId, studentId, allCircles: false }
  const map = useQuery(mapQuery(own))
  const summary = useQuery(circleProgressQuery(circleId))
  const canAssess = map.data?.can_assess ?? false
  const wantsAll = canAssess && search.get('scope') === 'all'
  const combined = useQuery({ ...mapQuery({ ...own, allCircles: true }), enabled: wantsAll })
  const isLost = isUnavailable(map.error)
  // Only the teacher role may be gone: then the page returns to this circle.
  const allCircles = wantsAll && !isUnavailable(combined.error)
  return {
    ...circle,
    studentId,
    studentName: summary.data?.data.find((student) => student.student_id === studentId)?.display_name,
    isLost,
    canAssess,
    accessUntil: map.data ? map.data.access_until : (summary.data?.access_until ?? null),
    scope: { ...own, allCircles } satisfies Scope,
    showAllCircles: (all: boolean) =>
      setSearch((params) => { if (all) params.set('scope', 'all'); else params.delete('scope'); return params }, { replace: true }),
    studentPath: `${circle.base}/students/${studentId}`,
  }
}
export type StaffStudent = ReturnType<typeof useStaffStudent>
