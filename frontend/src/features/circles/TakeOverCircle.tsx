import { useMutation } from '@tanstack/react-query'
import { UserCheck } from 'lucide-react'
import { useState } from 'react'
import { api, unwrap } from '@/api/client'
import { errorKey, errorText } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { Button, ConfirmDialog, toast } from '@/ui'
import { useReloadCircles } from './queries'
import { useCircle } from './useCircle'

/** Takes over an archived circle whose owner's account is erased or closed, and reopens it (OQ-071). */
export function TakeOverCircle() {
  const { t, pick } = useLocale()
  const { id: circleId } = useCircle()
  const reload = useReloadCircles()
  const [isConfirming, setConfirming] = useState(false)
  const takeOver = useMutation({
    mutationFn: () => unwrap(api.POST('/circles/{circleId}/takeover', { params: { path: { circleId } } })),
    onSuccess: () => {
      toast(t('أصبحت صاحب الحلقة، وفُتحت من جديد.', 'You now own this circle, and it is open again.'))
      void reload(circleId)
    },
    onError: (error) => {
      if (errorKey(error) !== 'ERR_CIRCLE_TAKEOVER_UNAVAILABLE') return
      toast(t('تولّى شخص آخر هذه الحلقة، أو لم يعد ذلك ممكنًا.', 'Someone else took over this circle, or it can no longer be taken over.'))
      setConfirming(false)
      void reload(circleId)
    },
  })
  return (
    <>
      <p className="basis-full">{t('لم يعد مالكها قادرًا على إدارتها. يمكنك تولي مسؤوليتها.', 'Its owner can no longer manage it. You can take it over.')}</p>
      <Button icon={UserCheck} onClick={() => { takeOver.reset(); setConfirming(true) }}>{t('تولَّ الحلقة وأعد فتحها', 'Take over and reopen')}</Button>
      {isConfirming && (
        <ConfirmDialog title={t('تتولّى هذه الحلقة؟', 'Take over this circle?')} confirm={t('تولَّ الحلقة', 'Take over')} busy={takeOver.isPending} error={takeOver.error && pick(errorText(takeOver.error))} onConfirm={() => takeOver.mutate()} onClose={() => setConfirming(false)}>
          <p>{t('ستصبح صاحب الحلقة ومعلمًا فيها، وتُفتح الحلقة من جديد، ويصل إشعار إلى كل أعضائها.', 'You will own the circle and teach in it. The circle opens again, and all its members are told.')}</p>
        </ConfirmDialog>
      )}
    </>
  )
}
