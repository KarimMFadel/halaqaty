import { useMutation } from '@tanstack/react-query'
import { Hourglass } from 'lucide-react'
import { api, unwrap, type Schema } from '@/api/client'
import { ApiError, errorText } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { Button, Card, toast } from '@/ui'
import { requestWaiting } from './labels'
import { useReloadCircles } from './queries'

/** My own request that waits for a teacher or supervisor, with a way to withdraw it. */
export function WaitingJoinRequest({ request }: { request: Schema<'JoinRequest'> }) {
  const { t, pick } = useLocale()
  const reload = useReloadCircles()
  const withdraw = useMutation({
    mutationFn: () => unwrap(api.DELETE('/circles/{circleId}/join-requests/mine', { params: { path: { circleId: request.circle_id } } })),
    onSuccess: () => reload(),
    onError: (error) => {
      // Answered meanwhile: an accepted request is a membership now.
      if (!(error instanceof ApiError) || error.status !== 404) return
      toast(t('تمت الإجابة على هذا الطلب بالفعل', 'This request was already answered'))
      void reload(request.circle_id)
    },
  })
  return (
    <Card className="flex flex-wrap items-center gap-3">
      <span className="grid size-12 shrink-0 place-items-center rounded-2xl bg-gold text-on-gold"><Hourglass className="size-6" aria-hidden /></span>
      <div className="min-w-0 flex-1">
        <p className="font-semibold break-words">{request.circle_name}</p>
        <p className="text-sm text-muted">{pick(requestWaiting)}</p>
        {withdraw.error && <p role="alert" className="text-sm text-danger">{pick(errorText(withdraw.error))}</p>}
      </div>
      <Button variant="outlined" busy={withdraw.isPending} onClick={() => withdraw.mutate()}>{t('سحب الطلب', 'Withdraw')}</Button>
    </Card>
  )
}
