import { useMutation, useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { useNavigate } from 'react-router'
import { api, unwrap } from '@/api/client'
import { errorKey } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { Button, ConfirmDialog, toast } from '@/ui'
import type { CircleSummary } from './CircleCard'
import { joinErrorText } from './circleErrors'
import { isWaitingRequest } from './invite'
import { needsApproval, requestWaiting } from './labels'
import { myJoinRequestsQuery, useReloadCircles } from './queries'

/** Joins a public circle, or asks to, after a confirmation. Shows the waiting request instead when there is one. */
export function JoinPublicCircle({ circle }: { circle: CircleSummary }) {
  const { t, pick } = useLocale()
  const navigate = useNavigate()
  const reload = useReloadCircles()
  const [isConfirming, setConfirming] = useState(false)
  const requests = useQuery(myJoinRequestsQuery)
  const circleId = circle.id!
  const join = useMutation({
    mutationFn: () => unwrap(api.POST('/circles/{circleId}/join', { params: { path: { circleId } } })),
    onSuccess: async (answer) => {
      await reload(circleId)
      setConfirming(false)
      if (isWaitingRequest(answer)) toast(pick(requestWaiting))
      else void navigate(`/circles/${circleId}`)
    },
    onError: (error) => {
      if (errorKey(error) === 'user is already a circle member') void reload(circleId)
    },
  })

  if (requests.data?.some((request) => request.circle_id === circleId)) {
    return <p className="flex min-h-12 items-center justify-center rounded-xl bg-soft px-4 text-center font-semibold text-on-soft">{pick(requestWaiting)}</p>
  }
  const asks = needsApproval(circle)
  return (
    <>
      <Button className="w-full" onClick={() => { join.reset(); setConfirming(true) }}>{asks ? t('اطلب الانضمام', 'Ask to join') : t('انضمام', 'Join')}</Button>
      {isConfirming && (
        <ConfirmDialog
          title={t('تأكيد الانضمام', 'Confirm joining')}
          confirm={asks ? t('اطلب الانضمام', 'Ask to join') : t('انضمام', 'Join')}
          busy={join.isPending}
          error={join.error && pick(joinErrorText(join.error, 'public'))}
          onConfirm={() => join.mutate()}
          onClose={() => setConfirming(false)}
        >
          <p>
            {asks
              ? t(`سيصل طلبك إلى معلّم ${circle.name} أو مشرفها. هل تريد إرساله؟`, `Your request goes to a teacher or supervisor of ${circle.name}. Send it?`)
              : t(`هل تريد الانضمام إلى ${circle.name}؟`, `Do you want to join ${circle.name}?`)}
          </p>
        </ConfirmDialog>
      )}
    </>
  )
}
