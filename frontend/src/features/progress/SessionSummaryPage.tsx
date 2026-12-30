import { useQuery } from '@tanstack/react-query'
import { FileText, Share, Users } from 'lucide-react'
import { useState } from 'react'
import { useParams } from 'react-router'
import { Button, Card, EmptyState, LinkButton, LoadError, Loading, PersonInitial } from '@/ui'
import type { OpenPart } from './assignment'
import { attendanceLabel, useProgressLabels, type Recitation } from './labels'
import { RetryNote, StatusChip, Unavailable } from './parts'
import { circleAssignmentsQuery, endedSessionsQuery, isUnavailable, sessionAttendanceQuery, sessionTurnsQuery } from './queries'
import { SessionReportDialog } from './SessionReportDialog'
import { StaffHeader } from './StaffHeader'
import { summarizeSession, type SessionStudent } from './sessionSummary'
import { useStaffCircle } from './useStaffStudent'

/** An ended session for the circle's current staff: attendance with who recited, the grades, and a report for each parent. */
export function SessionSummaryPage() {
  const labels = useProgressLabels()
  const { t } = labels
  const { sessionId = '' } = useParams()
  const { circleId, circleName, base } = useStaffCircle()
  const attendance = useQuery(sessionAttendanceQuery(sessionId))
  const turns = useQuery(sessionTurnsQuery(circleId, sessionId))
  const assignments = useQuery(circleAssignmentsQuery(circleId))
  const startedAt = useQuery(endedSessionsQuery(circleId)).data?.find((session) => session.id === sessionId)?.actual_start ?? undefined
  const [reported, setReported] = useState<SessionStudent | null>(null)
  const [shared, setShared] = useState<ReadonlySet<string>>(new Set())
  const all = [attendance, turns, assignments]
  const retry = () => all.forEach((query) => void query.refetch())

  const header = <StaffHeader title={t('ملخص الجلسة', 'Session summary')} facts={[startedAt && labels.dateTime(startedAt)]} back={base} actions={<LinkButton variant="outlined" to={`/circles/${circleId}/sessions/${sessionId}/attendance`}>{t('الحضور', 'Attendance')}</LinkButton>} />
  if (isUnavailable(turns.error) || isUnavailable(attendance.error)) return <>{header}<Unavailable /></>
  if (!attendance.data || !turns.data) {
    const error = attendance.error ?? turns.error
    return <>{header}{error ? <LoadError error={error} onRetry={retry} title={t('تعذّر تحميل التسميع', 'Could not load the recitations')} /> : <Loading label={t('جارٍ تحميل الملخص...', 'Loading the summary...')} />}</>
  }
  const { recited, notRecited, deleted } = summarizeSession(attendance.data, turns.data)
  const total = recited.length + notRecited.length
  if (total + deleted.length === 0) {
    return <>{header}<EmptyState icon={Users} title={t('لم تظهر سجلات هذه الجلسة بعد', "This session's records are not here yet")} action={<Button variant="outlined" onClick={retry}>{t('إعادة المحاولة', 'Retry')}</Button>} /></>
  }
  // A report could tell a parent something that is no longer true, so it waits for every answer.
  const hasFailed = all.some((query) => query.isError)
  const isCurrent = !hasFailed && all.every((query) => !query.isFetching)
  // Only current students are in the list of assignments.
  const partsOf = (student: SessionStudent) => (hasFailed ? undefined : assignments.data?.find((entry) => entry.student_id === student.id)?.parts)
  const card = (student: SessionStudent) => (
    <SessionStudentCard key={student.id} student={student} parts={partsOf(student)} isReady={isCurrent} isShared={shared.has(student.id)} onReport={() => setReported(student)} />
  )
  const reportedParts = reported && partsOf(reported)
  return (
    <>
      {header}
      {hasFailed && <RetryNote message={assignments.isError && !attendance.isError && !turns.isError
        ? t('تعذّر تحميل الواجبات، فلا يمكن إعداد التقارير', 'Could not load the assignments, so no report can be made')
        : t('قد لا يكون هذا أحدث ملخص', 'This may not be the latest summary')} onRetry={retry} />}
      {total > 0 && <h2 className="mb-3 text-lg font-semibold">{recited.length === 0 ? t('لم يسمّع أحد في هذه الجلسة', 'Nobody recited in this session') : t(`سمّعوا: ${recited.length} من ${total}`, `Recited: ${recited.length} of ${total}`)}</h2>}
      <div className="grid items-start gap-4 lg:grid-cols-2">{recited.map(card)}</div>
      {recited.length > 0 && notRecited.length > 0 && <h2 className="mt-6 mb-3 text-lg font-semibold">{t('لم يسمّعوا في هذه الجلسة', 'Did not recite in this session')}</h2>}
      <div className="grid items-start gap-4 lg:grid-cols-2">{notRecited.map(card)}</div>
      {deleted.length > 0 && (
        <>
          <h2 className="mt-6 mb-3 text-lg font-semibold">{t('حسابات محذوفة', 'Deleted accounts')}</h2>
          <div className="grid items-start gap-4 lg:grid-cols-2">
            {deleted.map((record, index) => <Card key={index} className="flex items-center justify-between gap-3"><span className="text-muted">{labels.person(null)}</span><StatusChip label={attendanceLabel(record.status)} /></Card>)}
          </div>
        </>
      )}
      {reported && reportedParts && (
        <SessionReportDialog student={reported} assignment={reportedParts} circleName={circleName} startedAt={startedAt} onShared={() => setShared(new Set([...shared, reported.id]))} onClose={() => setReported(null)} />
      )}
    </>
  )
}

interface SessionStudentCardProps {
  student: SessionStudent
  /** Undefined for a person whose report cannot be shared. */
  parts: OpenPart[] | undefined
  isReady: boolean
  isShared: boolean
  onReport: () => void
}

function SessionStudentCard({ student, parts, isReady, isShared, onReport }: SessionStudentCardProps) {
  const labels = useProgressLabels()
  const { t } = labels
  const name = labels.person(student.name)
  return (
    <Card className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center gap-3">
        <PersonInitial name={student.name === 'Member' ? t('عضو', 'Member') : student.name} />
        <h3 className="min-w-0 flex-1 font-semibold">{name}</h3>
        <StatusChip label={attendanceLabel(student.attendance?.status ?? null)} />
      </div>
      {student.turns.map((turn) => <Turn key={turn.id} turn={turn} />)}
      {parts && (
        <div className="flex flex-wrap items-center gap-3">
          <Button variant="outlined" icon={FileText} disabled={!isReady} aria-label={t(`تقرير المتابعة: ${name}`, `Follow-up report: ${name}`)} onClick={onReport}>{t('تقرير', 'Report')}</Button>
          {isShared && <StatusChip label={{ icon: Share, text: ['فُتحت المشاركة', 'Share opened'] }} />}
        </div>
      )}
    </Card>
  )
}

function Turn({ turn }: { turn: Recitation }) {
  const labels = useProgressLabels()
  return (
    <div className="flex flex-wrap items-end justify-between gap-x-3 border-t border-line pt-3">
      <div>
        <p className="text-sm text-muted">{labels.recitationType(turn.type)}</p>
        <p className="font-semibold">{labels.recitationTitle(turn)}</p>
      </div>
      {/* A round may be held without grades, so nothing is missing. */}
      {turn.grade && <p className="font-semibold">{labels.grade(turn.grade)}</p>}
    </div>
  )
}
