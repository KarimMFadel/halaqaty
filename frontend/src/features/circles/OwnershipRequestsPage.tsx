import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useParams } from 'react-router'
import { api, unwrap, type Schema } from '@/api/client'
import { ApiError, errorText } from '@/api/errors'
import { useUser } from '@/auth/store'
import { useLocale, type Text } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card, EmptyState, LinkButton, LoadError, Loading, PageHeader } from '@/ui'
import { myOwnershipRequestsQuery, ownedCirclesQuery, useReloadCircles } from './queries'
import { circleMembersQuery } from './useCircle'

type Transfer = Schema<'OwnershipTransfer'>
type Answer = 'accepted' | 'declined' | 'gone'

export function ownershipQuestion(transfer: Transfer): Text {
  const [arabicName, englishName] = personName(transfer.from_display_name)
  return [
    `يطلب منك ${arabicName} أن تصبح مالك حلقة «${transfer.circle_name}».`,
    `${englishName} is asking you to become the owner of "${transfer.circle_name}".`,
  ]
}

/** Requests to own a circle that wait for my answer: all of them, or the one a notice opened. */
export function OwnershipRequestsPage() {
  const { t } = useLocale()
  const { transferId } = useParams()
  const requests = useQuery(myOwnershipRequestsQuery)
  // An answered request leaves the list, but its result stays on the page.
  const [answers, setAnswers] = useState<{ transfer: Transfer; answer: Answer }[]>([])
  const waiting = requests.data?.filter((transfer) =>
    (!transferId || transfer.id === transferId) && !answers.some((answered) => answered.transfer.id === transfer.id))
  const isEmpty = waiting?.length === 0 && answers.length === 0
  return (
    <div className="mx-auto max-w-2xl">
      <PageHeader back="/my-invitations" title={t('طلب نقل ملكية حلقة', 'Circle ownership request')} />
      <div className="flex flex-col gap-4">
        {requests.isPending && <Loading />}
        {requests.error && <LoadError error={requests.error} onRetry={() => void requests.refetch()} />}
        {isEmpty && <EmptyState title={transferId ? t('لم يعد هذا الطلب متاحًا.', 'This request is no longer available.') : t('لا توجد دعوات معلقة', 'No pending invitations')} action={<LinkButton to="/circles">{t('العودة إلى الحلقات', 'Back to circles')}</LinkButton>} />}
        {answers.map(({ transfer, answer }) => <AnsweredCard key={transfer.id} transfer={transfer} answer={answer} />)}
        {waiting?.map((transfer) => <RequestCard key={transfer.id} transfer={transfer} onAnswered={(answer) => setAnswers((known) => [...known, { transfer, answer }])} />)}
      </div>
    </div>
  )
}

function AnsweredCard({ transfer, answer }: { transfer: Transfer; answer: Answer }) {
  const { t } = useLocale()
  const words = {
    accepted: t(`أصبحت مالك حلقة «${transfer.circle_name}».`, `You now own "${transfer.circle_name}".`),
    declined: t('رفضت الطلب. لم يتغير شيء في الحلقة.', 'You declined. Nothing changed in the circle.'),
    gone: t('لم يعد هذا الطلب متاحًا.', 'This request is no longer available.'),
  }
  return (
    <Card role="status" className="flex flex-col items-center gap-4 py-8 text-center">
      <p className="text-lg font-semibold">{words[answer]}</p>
      {answer === 'accepted' && <LinkButton to={`/circles/${transfer.circle_id}`}>{t('فتح الحلقة', 'Open circle')}</LinkButton>}
    </Card>
  )
}

/** States every effect of accepting before it takes the answer (FR-037). */
function RequestCard({ transfer, onAnswered }: { transfer: Transfer; onAnswered: (answer: Answer) => void }) {
  const { t, pick } = useLocale()
  const { date } = useDateTexts()
  const me = useUser()
  const queryClient = useQueryClient()
  const reload = useReloadCircles()
  const members = useQuery(circleMembersQuery(transfer.circle_id))
  const answer = useMutation({
    mutationFn: async (accepts: boolean) => {
      const params = { path: { transferId: transfer.id } }
      if (accepts) await unwrap(api.POST('/ownership-transfers/{transferId}/accept', { params }))
      else await unwrap(api.POST('/ownership-transfers/{transferId}/refuse', { params }))
    },
    onSuccess: (_, accepts) => finish(accepts ? 'accepted' : 'declined'),
    onError: (error) => {
      if (error instanceof ApiError && (error.status === 404 || error.status === 409)) finish('gone')
    },
  })
  const finish = (given: Answer) => {
    onAnswered(given)
    void queryClient.invalidateQueries(ownedCirclesQuery)
    void reload(transfer.circle_id)
  }
  if (members.isPending) return <Loading />
  if (members.error) return <LoadError error={members.error} onRetry={() => void members.refetch()} />
  const role = members.data.find((member) => member.user_id === me.id)?.role
  const sender = pick(personName(transfer.from_display_name))
  const lastDay = date(transfer.expires_at)
  return (
    <Card className="flex flex-col gap-4 sm:p-6">
      <p className="text-lg">{pick(ownershipQuestion(transfer))}</p>
      <p className="rounded-xl bg-gold p-3 font-semibold text-on-gold">{t(`يمكنك الرد حتى ${lastDay}.`, `You can answer until ${lastDay}.`)}</p>
      <div>
        <h2 className="font-semibold">{t('إذا وافقت', 'If you accept')}</h2>
        <ul className="list-disc ps-6">
          <li>{t('تصبح مالك الحلقة ومسؤولًا عنها فورًا.', 'You own the circle and are responsible for it at once.')}</li>
          <li>{role === 'teacher' ? t('يبقى دورك معلمًا.', 'You stay a teacher.') : role === 'supervisor' ? t('يتغير دورك من مشرف إلى معلم.', 'Your role changes from supervisor to teacher.') : t('يصبح دورك معلمًا.', 'You become a teacher.')}</li>
          <li>{t(`يبقى ${sender} معلمًا في الحلقة.`, `${sender} stays a teacher in the circle.`)}</li>
        </ul>
      </div>
      {answer.error && <p role="alert" className="text-danger">{pick(errorText(answer.error))}</p>}
      <div className="flex flex-wrap gap-3">
        <Button disabled={answer.isPending} busy={answer.isPending && answer.variables} onClick={() => answer.mutate(true)}>{t('قبول الملكية', 'Accept ownership')}</Button>
        <Button variant="outlined" disabled={answer.isPending} busy={answer.isPending && !answer.variables} onClick={() => answer.mutate(false)}>{t('رفض', 'Decline')}</Button>
      </div>
    </Card>
  )
}
