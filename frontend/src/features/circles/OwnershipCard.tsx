import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { api, unwrap, type Schema } from '@/api/client'
import { errorText } from '@/api/errors'
import { useUser } from '@/auth/store'
import { useLocale, type Text } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card, LoadError, Loading, SelectField } from '@/ui'
import { roleText } from './labels'
import { ownedCirclesQuery, useReloadCircles } from './queries'
import { circleMembersQuery, isStaffRole, useCircle } from './useCircle'

type Transfer = Schema<'OwnershipTransfer'>

/** What happened to the last request, without a reason or anything about the other person's account. */
const pastRequest: Partial<Record<Transfer['state'], Text>> = {
  refused: ['لم يُقبل الطلب. اختر من جديد.', 'The request was declined. Choose again.'],
  expired: ['انتهت مهلة الطلب دون رد. اختر من جديد.', 'The request expired without an answer. Choose again.'],
  unavailable: ['لم يعد هذا الطلب ممكنًا. اختر من جديد.', 'This request is no longer possible. Choose again.'],
}

function useReloadOwnership(circleId: string) {
  const queryClient = useQueryClient()
  const reload = useReloadCircles()
  return () => Promise.all([queryClient.invalidateQueries(ownedCirclesQuery), reload(circleId)])
}

/** Lets the owner ask a teacher or supervisor to take the circle. Nobody else sees it. */
export function OwnershipCard() {
  const { t } = useLocale()
  const circle = useCircle()
  const owned = useQuery(ownedCirclesQuery)
  if (owned.isPending) return <Loading />
  if (owned.error) return <LoadError error={owned.error} onRetry={() => void owned.refetch()} />
  const mine = owned.data.owned_circles.find((known) => known.circle_id === circle.id)
  if (!mine) return null
  return (
    <Card>
      <h2 className="mb-3 text-lg font-semibold">{t('ملكية الحلقة', 'Circle ownership')}</h2>
      {mine.transfer?.state === 'pending' ? <WaitingTransfer transfer={mine.transfer} /> : <AskNewOwner circleId={circle.id} last={mine.transfer} />}
    </Card>
  )
}

function WaitingTransfer({ transfer }: { transfer: Transfer }) {
  const { t, pick } = useLocale()
  const { date } = useDateTexts()
  const reload = useReloadOwnership(transfer.circle_id)
  const cancel = useMutation({
    mutationFn: () => unwrap(api.DELETE('/circles/{circleId}/ownership-transfer', { params: { path: { circleId: transfer.circle_id } } })),
    onSettled: reload,
  })
  const person = pick(personName(transfer.to_display_name))
  const lastDay = date(transfer.expires_at)
  return (
    <div className="flex flex-col items-start gap-3">
      <p role="status">{t(`في انتظار رد ${person} حتى ${lastDay}`, `Waiting for ${person} to answer, until ${lastDay}`)}</p>
      {cancel.error && <p role="alert" className="text-danger">{pick(errorText(cancel.error))}</p>}
      <Button variant="outlined" busy={cancel.isPending} onClick={() => cancel.mutate()}>{t('إلغاء الطلب', 'Cancel request')}</Button>
    </div>
  )
}

function AskNewOwner({ circleId, last }: { circleId: string; last?: Transfer }) {
  const { t, pick } = useLocale()
  const me = useUser()
  const members = useQuery(circleMembersQuery(circleId))
  const reload = useReloadOwnership(circleId)
  const [personId, setPersonId] = useState('')
  const send = useMutation({
    mutationFn: () => unwrap(api.POST('/circles/{circleId}/ownership-transfer', { params: { path: { circleId } }, body: { recipient_user_id: personId } })),
    onSettled: reload,
  })
  const people = members.data?.filter((member) => member.user_id !== me.id && member.role && isStaffRole(member.role)) ?? []
  const lastText = last && pastRequest[last.state]
  if (people.length === 0) return <p className="text-muted">{t('لا يوجد معلم أو مشرف آخر في هذه الحلقة. يمكنك أرشفتها.', 'There is no other teacher or supervisor in this circle. You can archive it.')}</p>
  return (
    <div className="flex flex-col gap-4">
      {lastText && <p role="status">{pick(lastText)}</p>}
      <SelectField
        label={t('المالك الجديد', 'New owner')}
        hint={t('أمامه 7 أيام للرد، وتبقى الحلقة لك حتى يوافق.', 'They have 7 days to answer. The circle stays yours until they accept.')}
        value={personId}
        onChange={(event) => setPersonId(event.target.value)}
      >
        <option value="">{t('اختر شخصًا', 'Choose a person')}</option>
        {people.map((person) => <option key={person.user_id} value={person.user_id}>{pick(personName(person.display_name ?? null))} ({pick(roleText[person.role!])})</option>)}
      </SelectField>
      {send.error && <p role="alert" className="text-danger">{pick(errorText(send.error))}</p>}
      <Button variant="outlined" disabled={!people.some((person) => person.user_id === personId)} busy={send.isPending} onClick={() => send.mutate()}>{t('إرسال الطلب', 'Send request')}</Button>
    </div>
  )
}
