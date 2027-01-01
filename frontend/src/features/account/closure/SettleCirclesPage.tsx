import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useRef } from 'react'
import { useNavigate } from 'react-router'
import { api, unwrap } from '@/api/client'
import { ApiError } from '@/api/errors'
import { useUser } from '@/auth/store'
import { isStaffRole } from '@/features/circles/useCircle'
import { useLocale, type Text } from '@/i18n/locale'
import { fullDate } from '@/lib/dates'
import { personName } from '@/lib/personName'
import { useRealtimeEvents } from '@/realtime/realtime'
import { Button, Card, LinkButton, Loading, PageHeader, SelectField, Spinner } from '@/ui'
import { Notice } from '../Notice'
import { closureProblemTexts, type ClosureKind, type ClosureProblem } from './closeAccount'
import { circlesToArchive, closureStatusQuery, isWaitingForAnswer, useClosureContext, type OwnedCircle } from './closureStatus'

/** Where an owner decides what happens to each circle before closing. */
export function SettleCirclesPage({ kind }: { kind: ClosureKind }) {
  const { t } = useLocale()
  const navigate = useNavigate()
  const { choices } = useClosureContext()
  const { data: status, isError, isFetching, refetch } = useQuery(closureStatusQuery)
  // The answer to a request arrives as a notification.
  useRealtimeEvents((event) => {
    if (event.type === 'notification.updated') void refetch()
  })
  const circles = status?.owned_circles
  const confirmPath = `/account-closure/${kind}`

  // The last circle found a new owner while this page was open.
  const hadCircles = useRef(false)
  useEffect(() => {
    if (!circles) return
    if (hadCircles.current && circles.length === 0) void navigate(confirmPath)
    hadCircles.current = circles.length > 0
  }, [circles, navigate, confirmPath])

  const unsettled = circles ? circles.length - circlesToArchive(circles, choices).length : 0
  return (
    <>
      <PageHeader title={t('حلقاتك أولًا', 'Your circles first')} back="/account-closure" />
      <div className="flex flex-col gap-4">
        {isError && !isFetching && (
          <Notice tone="problem" action={<Button variant="outlined" onClick={() => void refetch()}>{t('إعادة المحاولة', 'Retry')}</Button>}>
            {t('تعذر تحميل حلقاتك. تحقق من الاتصال ثم أعد المحاولة.', 'We could not load your circles. Check your connection, then retry.')}
          </Notice>
        )}
        {!circles && isFetching && <Loading />}
        {circles && circles.length > 0 && (
          <p className="text-lg">{t('أنت مالك هذه الحلقات. اختر لكل حلقة ما يحدث لها قبل إغلاق حسابك.', 'You own these circles. Choose what happens to each one before your account closes.')}</p>
        )}
        {circles?.map((circle) => <CircleCard key={circle.circle_id} circle={circle} />)}
        {circles?.some(isWaitingForAnswer) && (
          <p className="text-muted">{t('يمكنك الخروج والعودة لاحقًا. سيبقى حسابك مفتوحًا، ويصلك إشعار عند الرد.', 'You can leave and come back later. Your account stays open, and we will notify you of the answer.')}</p>
        )}
        {unsettled > 0 && <p role="status">{t(`بقيت حلقات لم يُحسم أمرها: ${unsettled}`, `Circles still to settle: ${unsettled}`)}</p>}
        <Button className="sm:self-start sm:px-10" disabled={!circles || isError || unsettled > 0} onClick={() => void navigate(confirmPath)}>{t('متابعة', 'Continue')}</Button>
      </div>
    </>
  )
}

const transferProblem = (error: unknown): ClosureProblem => {
  if (!(error instanceof ApiError) || error.status !== 0) return 'not-completed'
  return navigator.onLine ? 'unknown-outcome' : 'offline'
}

/** Sends or cancels the request for a new owner. The server's list then decides what the card shows, after a refusal too. */
function useOwnershipRequest(circleId: string) {
  const queryClient = useQueryClient()
  const { choices, choose } = useClosureContext()
  const params = { path: { circleId } }
  const change = async (request: Promise<unknown>) => {
    let problem: ClosureProblem | undefined
    try {
      await request
    } catch (error) {
      problem = transferProblem(error)
    }
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ['circle', circleId] }),
      queryClient.invalidateQueries({ queryKey: closureStatusQuery.queryKey }),
    ])
    choose(circleId, problem ? { outcome: choices[circleId]?.outcome, problem } : {})
  }
  return useMutation({
    mutationFn: (newOwnerId: string | null) =>
      change(
        newOwnerId
          ? unwrap(api.POST('/circles/{circleId}/ownership-transfer', { params, body: { recipient_user_id: newOwnerId } }))
          : unwrap(api.DELETE('/circles/{circleId}/ownership-transfer', { params })),
      ),
  })
}

function CircleCard({ circle }: { circle: OwnedCircle }) {
  const { t, pick, language } = useLocale()
  const { choices } = useClosureContext()
  const request = useOwnershipRequest(circle.circle_id)
  const problem = choices[circle.circle_id]?.problem
  const { transfer } = circle
  return (
    <Card className="flex flex-col gap-4 p-5">
      <h2 id={`circle-${circle.circle_id}`} className="text-xl font-semibold"><bdi>{circle.name}</bdi></h2>
      {circle.has_active_session && (
        <Notice tone="problem" action={<LinkButton variant="outlined" to={`/circles/${circle.circle_id}/sessions`}>{t('الانتقال إلى الجلسة', 'Go to session')}</LinkButton>}>
          {t('توجد جلسة نشطة في هذه الحلقة. لا يمكن إغلاق حسابك قبل انتهائها.', 'This circle has a live session. Your account cannot close until it ends.')}
        </Notice>
      )}
      {transfer && isWaitingForAnswer(circle) ? (
        <>
          <p role="status">
            {t(
              `في انتظار رد \u2068${pick(personName(transfer.to_display_name))}\u2069 حتى ${fullDate(transfer.expires_at, language)}`,
              `Waiting for \u2068${pick(personName(transfer.to_display_name))}\u2069 to answer, until ${fullDate(transfer.expires_at, language)}`,
            )}
          </p>
          <Button variant="outlined" className="self-start" aria-describedby={`circle-${circle.circle_id}`} busy={request.isPending} onClick={() => request.mutate(null)}>{t('إلغاء الطلب', 'Cancel request')}</Button>
        </>
      ) : <CircleOutcome circle={circle} isBusy={request.isPending} onSend={(newOwnerId) => request.mutate(newOwnerId)} />}
      {problem && <Notice tone="problem">{pick(closureProblemTexts[problem])}</Notice>}
    </Card>
  )
}

/** What happened to the last request, without a reason or anything about the other person's account. */
const pastRequestTexts: Partial<Record<NonNullable<OwnedCircle['transfer']>['state'], Text>> = {
  refused: ['لم يُقبل الطلب. اختر من جديد.', 'The request was declined. Choose again.'],
  expired: ['انتهت مهلة الطلب دون رد. اختر من جديد.', 'The request expired without an answer. Choose again.'],
  unavailable: ['لم يعد هذا الطلب ممكنًا. اختر من جديد.', 'This request is no longer possible. Choose again.'],
}

function CircleOutcome({ circle, isBusy, onSend }: { circle: OwnedCircle; isBusy: boolean; onSend: (newOwnerId: string) => void }) {
  const { t, pick } = useLocale()
  const me = useUser()
  const { choices, choose } = useClosureContext()
  const { circle_id: circleId } = circle
  const { outcome, newOwnerId } = choices[circleId] ?? {}
  const { data: people, isError, refetch } = useQuery({
    queryKey: ['circle', circleId, 'members', 'possible-owners'],
    queryFn: async () => {
      const members = (await unwrap(api.GET('/circles/{circleId}/members', { params: { path: { circleId } } }))).data ?? []
      return members.filter((member) => member.user_id !== me.id && isStaffRole(member.role))
    },
  })
  const hasNobody = people?.length === 0
  const pastRequest = circle.transfer && pastRequestTexts[circle.transfer.state]
  const option = (value: 'hand-over' | 'archive', label: string) => (
    <label className="flex min-h-12 items-center gap-3">
      <input
        type="radio"
        name={`outcome-${circleId}`}
        className="size-5 shrink-0 accent-primary"
        checked={outcome === value}
        disabled={isBusy}
        onChange={() => {
          choose(circleId, { outcome: value })
          // Someone may have joined, left, or changed role since the last look.
          if (value === 'hand-over') void refetch()
        }}
      />
      {label}
    </label>
  )
  return (
    <>
      {!outcome && pastRequest && <p role="status" className="font-semibold">{pick(pastRequest)}</p>}
      {hasNobody && <p>{t('لا يوجد معلم أو مشرف آخر في هذه الحلقة. يمكنك أرشفتها.', 'There is no other teacher or supervisor in this circle. You can archive it.')}</p>}
      <fieldset aria-describedby={`circle-${circleId}`}>
        <legend className="text-muted">{t('ماذا يحدث للحلقة؟', 'What happens to this circle?')}</legend>
        {!hasNobody && option('hand-over', t('نقلها إلى مالك آخر', 'Hand it over'))}
        {option('archive', t('أرشفتها عند إغلاق حسابي', 'Archive it when I close'))}
      </fieldset>
      {outcome === 'archive' && (
        <p className="text-muted">
          {t(
            'تبقى سجلاتها محفوظة، ولا تقبل نشاطًا جديدًا، ويصل إشعار إلى أعضائها. ولن تعود نشطة إذا رجعت.',
            'Its records stay, it accepts no new activity, and its members are notified. It does not become active again if you return.',
          )}
        </p>
      )}
      {outcome === 'hand-over' && isError && (
        <Notice tone="problem" action={<Button variant="outlined" onClick={() => void refetch()}>{t('إعادة المحاولة', 'Retry')}</Button>}>{pick(closureProblemTexts['not-completed'])}</Notice>
      )}
      {outcome === 'hand-over' && !isError && !people && <Spinner className="text-primary" />}
      {outcome === 'hand-over' && people && !hasNobody && (
        <div className="flex flex-col gap-4">
          <SelectField
            label={t('المالك الجديد', 'New owner')}
            hint={t('أمامه 7 أيام للرد، وتبقى الحلقة لك حتى يوافق.', 'They have 7 days to answer. The circle stays yours until they accept.')}
            value={newOwnerId ?? ''}
            disabled={isBusy}
            onChange={(event) => choose(circleId, { outcome, newOwnerId: event.target.value })}
          >
            <option value="" disabled>{t('اختر شخصًا', 'Choose a person')}</option>
            {people.map((person) => (
              <option key={person.user_id} value={person.user_id}>
                {pick(personName(person.display_name ?? ''))} · {person.role === 'teacher' ? t('معلم', 'Teacher') : t('مشرف', 'Supervisor')}
              </option>
            ))}
          </SelectField>
          <Button variant="outlined" className="self-start" aria-describedby={`circle-${circleId}`} busy={isBusy} disabled={!newOwnerId} onClick={() => newOwnerId && onSend(newOwnerId)}>{t('إرسال الطلب', 'Send request')}</Button>
        </div>
      )}
    </>
  )
}
