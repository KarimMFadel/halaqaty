import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { CalendarCheck2, Pencil } from 'lucide-react'
import { useState } from 'react'
import { useParams } from 'react-router'
import { api, unwrap, type Schema } from '@/api/client'
import { errorText } from '@/api/errors'
import { useUser } from '@/auth/store'
import { useCircle, useCircleRole } from '@/features/circles/useCircle'
import { attendanceLabel } from '@/features/progress/labels'
import { isUnavailable, endedSessionsQuery, sessionAttendanceQuery } from '@/features/progress/queries'
import { RetryNote, RowList, StatusChip } from '@/features/progress/parts'
import { useLocale, type Text } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { useRetryKey } from '@/lib/useRetryKey'
import { Button, Card, Dialog, EmptyState, IconButton, LinkButton, Loading, LoadError, PageHeader, PersonInitial, SelectField, TextArea, toast } from '@/ui'
import { canCorrect, correctionText } from './corrections'

type Attendance = Schema<'Attendance'>
type Status = Attendance['status']
const statuses: readonly Status[] = ['present', 'late', 'absent', 'excused']

/** Who attended an ended session. Staff correct anyone's record but their own; a student sees only their own. */
export function AttendancePage() {
  const { t, pick } = useLocale()
  const { sessionId = '' } = useParams()
  const circle = useCircle()
  const { isStaff } = useCircleRole()
  const { id: myId } = useUser()
  const { dateTime } = useDateTexts()
  const query = useQuery(sessionAttendanceQuery(sessionId))
  const startedAt = useQuery(endedSessionsQuery(circle.id)).data?.find((session) => session.id === sessionId)?.actual_start
  const [correcting, setCorrecting] = useState<Attendance | null>(null)
  const viewer = { id: myId, isStaff, isArchived: circle.is_archived ?? false }
  const nameOf = (record: Attendance, index: number) =>
    record.display_name === '' ? t(`العضو ${index + 1}`, `Member ${index + 1}`) : pick(personName(record.display_name))
  return (
    <>
      <PageHeader
        title={t('الحضور', 'Attendance')}
        subtitle={startedAt && dateTime(startedAt)}
        back={`/circles/${circle.id}/sessions`}
        actions={isStaff && <LinkButton variant="outlined" to={`/circles/${circle.id}/progress/sessions/${sessionId}`}>{t('ملخص الجلسة', 'Session summary')}</LinkButton>}
      />
      {query.isPending && <Loading label={t('جارٍ تحميل الحضور...', 'Loading attendance...')} />}
      {query.error && (query.data && !isUnavailable(query.error)
        ? <RetryNote message={pick(errorText(query.error))} onRetry={() => void query.refetch()} />
        : <LoadError error={query.error} title={isUnavailable(query.error) ? t('لا يمكن عرض الحضور', 'Attendance is unavailable') : t('تعذر تحميل الحضور', 'Unable to load attendance')} onRetry={() => void query.refetch()} />)}
      {query.data?.length === 0 && (
        <EmptyState icon={CalendarCheck2} title={t('لا توجد سجلات حضور', 'No attendance records')} hint={t('ستظهر سجلات الحضور بعد انتهاء الجلسة', 'Attendance records appear after the session ends')} />
      )}
      {query.data && query.data.length > 0 && !isUnavailable(query.error) && (
        <>
          <Counts records={query.data} />
          <RowList>
            {query.data.map((record, index) => {
                const name = nameOf(record, index)
                return (
                  <li key={record.user_id ?? `erased-${index}`} className="flex min-h-16 items-center gap-3 px-4 py-2">
                    <PersonInitial name={name} />
                    <div className="min-w-0 flex-1">
                      <p className="font-semibold">{name}</p>
                      {record.correction?.reason && <p className="text-sm wrap-anywhere text-muted">{pick(correctionText(record.correction.reason))}</p>}
                    </div>
                    <StatusChip label={attendanceLabel(record.status)} tone={record.status === 'absent' || record.status === 'late' ? 'gold' : 'soft'} />
                    {canCorrect(viewer, record.user_id) && <IconButton icon={Pencil} label={t(`تصحيح حضور ${name}`, `Correct attendance for ${name}`)} onClick={() => setCorrecting(record)} />}
                  </li>
                )
              })}
          </RowList>
        </>
      )}
      {correcting?.user_id && <CorrectionDialog record={correcting} userId={correcting.user_id} name={pick(personName(correcting.display_name))} onClose={() => setCorrecting(null)} />}
    </>
  )
}

/** How many people have each status. A student sees only their own record, so nothing is counted for them. */
function Counts({ records }: { records: Attendance[] }) {
  const { pick } = useLocale()
  if (records.length < 2) return null
  return (
    <dl className="mb-4 grid grid-cols-2 gap-3 sm:grid-cols-4">
      {statuses.map((status) => (
        <Card key={status} className="flex flex-col-reverse">
          <dt className="text-sm text-muted">{pick(attendanceLabel(status).text)}</dt>
          <dd className="text-2xl font-semibold">{records.filter((record) => record.status === status).length}</dd>
        </Card>
      ))}
    </dl>
  )
}

function CorrectionDialog({ record, userId, name, onClose }: { record: Attendance; userId: string; name: string; onClose: () => void }) {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const keyFor = useRetryKey()
  const [status, setStatus] = useState<Status>(record.status)
  const [reason, setReason] = useState('')
  const correct = useMutation({
    mutationFn: () => {
      const body = { status, reason: reason.trim() }
      return unwrap(api.PATCH('/sessions/{sessionId}/attendance/{userId}', { params: { path: { sessionId: record.session_id, userId }, header: { 'Idempotency-Key': keyFor(body) } }, body }))
    },
    onSuccess: () => {
      toast(t('تم حفظ التصحيح', 'Correction saved'))
      onClose()
      void client.invalidateQueries({ queryKey: ['progress'] })
    },
    // After a lost answer only the server knows what is recorded.
    onSettled: () => client.invalidateQueries({ queryKey: ['session', record.session_id] }),
  })
  const failure: Text = ['لم يُؤكَّد حفظ التصحيح. أعد التحميل لترى الحضور المسجل.', 'The correction was not confirmed. Reload to see the recorded attendance.']
  return (
    <Dialog
      title={t('تصحيح الحضور', 'Correct attendance')}
      busy={correct.isPending}
      onClose={onClose}
      actions={
        <>
          <Button variant="text" onClick={onClose} disabled={correct.isPending}>{t('إلغاء', 'Cancel')}</Button>
          <Button onClick={() => correct.mutate()} busy={correct.isPending} disabled={reason.trim() === '' || !statuses.includes(status)}>{t('حفظ', 'Save')}</Button>
        </>
      }
    >
      <p className="font-semibold">{name}</p>
      <SelectField label={t('الحضور', 'Attendance')} value={status} onChange={(event) => setStatus(event.target.value as Status)}>
        {!statuses.includes(status) && <option value={status} disabled>{pick(attendanceLabel(status).text)}</option>}
        {statuses.map((option) => <option key={option} value={option}>{pick(attendanceLabel(option).text)}</option>)}
      </SelectField>
      <TextArea label={t('سبب التصحيح', 'Reason for correction')} hint={`${[...reason].length} / 1000`} maxLength={1000} dir="auto" value={reason} onChange={(event) => setReason(event.target.value)} />
      {correct.error && <p role="alert" className="text-danger">{pick(correct.error && isUnavailable(correct.error) ? errorText(correct.error) : failure)}</p>}
    </Dialog>
  )
}
