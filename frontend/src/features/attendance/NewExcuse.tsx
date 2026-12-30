import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Navigate, useNavigate } from 'react-router'
import { useUser } from '@/auth/store'
import { endedSessionsQuery } from '@/features/progress/queries'
import { calendarQuery } from '@/features/scheduling/queries'
import { useLocale } from '@/i18n/locale'
import { useDateTexts } from '@/lib/useDateTexts'
import { Card, Loading, LoadError, SectionTitle, toast } from '@/ui'
import { ExcuseForm } from './ExcuseForm'
import type { ExcuseTarget } from './excuses'
import { useSubmitExcuse } from './excuseWrites'
import { myExcuseForQuery } from './queries'

/** Writes an excuse for one session, or opens the one already sent. */
export function NewExcuse({ circleId, circleName, target }: { circleId: string; circleName: string; target: ExcuseTarget }) {
  const { t } = useLocale()
  const navigate = useNavigate()
  const client = useQueryClient()
  const { id: myId } = useUser()
  const { dateTime } = useDateTexts()
  const mine = myExcuseForQuery(circleId, target, myId)
  const existing = useQuery(mine)
  const startsAt = useSessionStart(circleId, target)
  const send = useSubmitExcuse(circleId, target, () => client.fetchQuery(mine), (request) => {
    toast(t('تم إرسال العذر', 'Excuse sent'))
    void navigate(`/excuses/${request.id}`, { replace: true })
  })
  if (existing.isPending) return <Loading label={t('جارٍ تحميل العذر...', 'Loading the excuse...')} />
  if (existing.isError) return <LoadError error={existing.error} onRetry={() => void existing.refetch()} />
  if (existing.data && !send.isPending) return <Navigate to={`/excuses/${existing.data.id}`} replace />
  return (
    <Card className="mx-auto flex w-full max-w-2xl flex-col gap-4 p-5">
      <SectionTitle>{t('العذر', 'Excuse')}</SectionTitle>
      <div>
        <p className="font-semibold">{circleName}</p>
        {startsAt && <p className="text-muted">{dateTime(startsAt)}</p>}
      </div>
      <ExcuseForm isSending={send.isPending} error={send.error} onSend={(reason) => send.mutate(reason)} onCancel={() => void navigate(-1)} />
    </Card>
  )
}

/** When the session starts, which its address does not say. The page works without it. */
function useSessionStart(circleId: string, target: ExcuseTarget): string | null {
  const month = 'schedule_id' in target ? target.original_local_date.slice(0, 7) : null
  const calendar = useQuery({ ...calendarQuery(month ?? ''), enabled: month !== null })
  const ended = useQuery({ ...endedSessionsQuery(circleId), enabled: month === null })
  if ('schedule_id' in target) {
    return calendar.data?.items.find((item) => item.schedule_id === target.schedule_id && item.original_local_date === target.original_local_date)?.starts_at ?? null
  }
  return ended.data?.find((session) => session.id === target.session_id)?.actual_start ?? null
}
