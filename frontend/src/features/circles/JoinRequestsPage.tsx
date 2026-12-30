import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Inbox } from 'lucide-react'
import { api, unwrap, type Schema } from '@/api/client'
import { errorText } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card, Checkbox, EmptyState, LoadError, Loading, PersonInitial } from '@/ui'
import { OptionText } from './CircleForm'
import { isAccessLost, staffErrorText } from './circleErrors'
import { approvalHint, approvalTitle, archivedNotice, needsApproval } from './labels'
import { joinRequestsQuery } from './queries'
import { circleQuery, useCircle, useCircleRole } from './useCircle'

export function JoinRequestsPage() {
  const { t, pick } = useLocale()
  const circle = useCircle()
  const { isStaff } = useCircleRole()
  const requests = useQuery({ ...joinRequestsQuery(circle.id), enabled: isStaff && !circle.is_archived })
  if (circle.is_archived) return <EmptyState title={pick(archivedNotice)} />
  if (!isStaff || isAccessLost(requests.error)) return <EmptyState title={t('لا تملك صلاحية إدارة الحلقة', 'You are not allowed to manage this circle')} />
  return (
    <div className="flex flex-col gap-6">
      <JoinPolicy />
      {requests.isPending && <Loading label={t('جارٍ تحميل الطلبات...', 'Loading requests...')} />}
      {requests.error && <LoadError error={requests.error} title={t('تعذر تحميل الطلبات', 'Could not load the requests')} onRetry={() => void requests.refetch()} />}
      {requests.data?.length === 0 && <EmptyState icon={Inbox} title={t('لا توجد طلبات تنتظر', 'No requests are waiting')} />}
      <ul className="grid gap-4 lg:grid-cols-2">{requests.data?.map((request) => <li key={request.id}><RequestCard request={request} /></li>)}</ul>
    </div>
  )
}

/** A supervisor may change this setting too, but only alone in the request (ADR-039). */
function JoinPolicy() {
  const { pick } = useLocale()
  const circle = useCircle()
  const queryClient = useQueryClient()
  const save = useMutation({
    mutationFn: (asksFirst: boolean) => unwrap(api.PUT('/circles/{circleId}', { params: { path: { circleId: circle.id } }, body: { join_policy: asksFirst ? 'approval' : 'open' } })),
    onSettled: () => queryClient.invalidateQueries(circleQuery(circle.id)),
  })
  return (
    <Card>
      <Checkbox checked={save.isPending ? save.variables : needsApproval(circle)} disabled={save.isPending} onChange={(event) => save.mutate(event.target.checked)} label={<OptionText title={pick(approvalTitle)} hint={pick(approvalHint)} />} />
      {save.error && <p role="alert" className="text-danger">{pick(errorText(save.error))}</p>}
    </Card>
  )
}

function RequestCard({ request }: { request: Schema<'JoinRequest'> }) {
  const { t, pick } = useLocale()
  const { date } = useDateTexts()
  const queryClient = useQueryClient()
  const path = { circleId: request.circle_id, requestId: request.id }
  const answer = useMutation({
    mutationFn: (accepts: boolean) =>
      unwrap(accepts
        ? api.POST('/circles/{circleId}/join-requests/{requestId}/accept', { params: { path } })
        : api.POST('/circles/{circleId}/join-requests/{requestId}/decline', { params: { path } })),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['circle', request.circle_id] }),
  })
  const name = pick(personName(request.requester_display_name))
  return (
    <Card className="flex flex-col gap-3">
      <div className="flex items-center gap-3">
        <PersonInitial name={name} />
        <div className="min-w-0">
          <p className="font-semibold break-words">{name}</p>
          <p className="text-sm text-muted">{date(request.created_at)}</p>
        </div>
      </div>
      {answer.error && <p role="alert" className="text-danger">{pick(staffErrorText(answer.error))}</p>}
      <div className="grid grid-cols-2 gap-3">
        <Button variant="outlined" disabled={answer.isPending} busy={answer.isPending && !answer.variables} onClick={() => answer.mutate(false)}>{t('رفض', 'Decline')}</Button>
        <Button disabled={answer.isPending} busy={answer.isPending && answer.variables} onClick={() => answer.mutate(true)}>{t('قبول', 'Accept')}</Button>
      </div>
    </Card>
  )
}
