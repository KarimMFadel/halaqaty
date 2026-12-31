import { useQuery } from '@tanstack/react-query'
import { useUser } from '@/auth/store'
import { inPartOrder, type AssignmentPartName } from './assignment'
import { useProgressLabels } from './labels'
import { NextAssignmentEditor } from './NextAssignmentEditor'
import { Panel, RetryNote } from './parts'
import { myAssignmentsQuery } from './queries'
import { rangeText } from './quran'

export { dueRange } from './assignment'

interface NextAssignmentCardProps {
  circleId: string
  studentId: string
  /** The live session it is shown in. Unsaved choices do not carry over to another one. */
  sessionId?: string
  /** The type of the round the student just finished: what is left of that part is filled in, ready to save. */
  completedRoundType?: string
  onSaved?: () => void
}

/** A student's next assignment: their own to read, or anyone else's for the circle's staff to change. */
export function NextAssignmentCard({ circleId, studentId, sessionId, completedRoundType, onSaved }: NextAssignmentCardProps) {
  const user = useUser()
  if (studentId === user.id) return <MyNextAssignment circleId={circleId} />
  return <NextAssignmentEditor key={`${sessionId}:${studentId}`} circleId={circleId} studentId={studentId} completedRoundType={completedRoundType} onSaved={onSaved} />
}

/** What the signed-in student prepares for next time, in one circle or in all of them. It takes no space while nothing is open. */
export function MyNextAssignment({ circleId }: { circleId?: string }) {
  const { t, name, language } = useProgressLabels()
  const { data, error, refetch } = useQuery(myAssignmentsQuery)
  if (!data) {
    return error && <RetryNote message={t('تعذر تحميل واجبك القادم.', 'Could not load your next assignment.')} onRetry={() => void refetch()} />
  }
  const assignments = data.filter((assignment) => !circleId || assignment.circle_id === circleId)
  if (assignments.length === 0) return null
  return (
    <Panel title={t('واجبك القادم', 'Your next assignment')}>
      {assignments.map((assignment) => (
        <div key={assignment.circle_id} className="flex flex-col gap-2 border-t border-line pt-3">
          <p className="text-sm text-muted">{name(assignment.circle_name)}</p>
          <dl className="flex flex-col gap-2">
            {inPartOrder(assignment.parts).map((open) => <PartText key={open.part} part={open.part} value={rangeText(open.range, language)} />)}
          </dl>
        </div>
      ))}
    </Panel>
  )
}

/** A part's name above its range, inside a `dl`. */
export function PartText({ part, value }: { part: AssignmentPartName; value: string | null }) {
  const { t, recitationType } = useProgressLabels()
  return (
    <div>
      <dt className="text-sm text-muted">{recitationType(part)}</dt>
      {value === null ? <dd className="text-muted">{t('لم يُحدد', 'Not set')}</dd> : <dd className="font-semibold">{value}</dd>}
    </div>
  )
}
