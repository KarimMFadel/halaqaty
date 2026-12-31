import { useMutation } from '@tanstack/react-query'
import { LogOut } from 'lucide-react'
import { useState } from 'react'
import { useNavigate } from 'react-router'
import { api, unwrap } from '@/api/client'
import { errorKey, errorText } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { Button, ConfirmDialog, Dialog, LinkButton, Menu } from '@/ui'
import { useReloadCircles } from './queries'
import { useCircle } from './useCircle'

/** The header menu of a circle. Its owner and its last teacher cannot leave; they read why instead. */
export function LeaveCircle() {
  const { t, pick } = useLocale()
  const { id: circleId } = useCircle()
  const navigate = useNavigate()
  const reload = useReloadCircles()
  const [isOpen, setOpen] = useState(false)
  const leave = useMutation({
    mutationFn: () => unwrap(api.POST('/circles/{circleId}/leave', { params: { path: { circleId } } })),
    onSuccess: async () => {
      await navigate('/circles')
      await reload(circleId)
    },
  })
  const close = () => setOpen(false)
  const refusal = leave.error && errorKey(leave.error)
  const isOwner = refusal === 'ERR_CIRCLE_OWNER_LEAVE'
  return (
    <>
      <Menu label={t('خيارات الحلقة', 'Circle options')} items={[{ label: t('مغادرة الحلقة', 'Leave circle'), icon: LogOut, danger: true, onSelect: () => { leave.reset(); setOpen(true) } }]} />
      {isOpen && (isOwner || refusal === 'ERR_CIRCLE_LAST_TEACHER' ? (
        <Dialog
          title={isOwner ? t('أنت مالك الحلقة', 'You own this circle') : t('أنت المعلم الوحيد في الحلقة', 'You are the only teacher')}
          onClose={close}
          actions={
            <>
              <Button variant="text" onClick={close}>{t('حسناً', 'OK')}</Button>
              <LinkButton to={`/circles/${circleId}/manage`} onClick={close}>{t('إدارة الحلقة', 'Manage circle')}</LinkButton>
            </>
          }
        >
          <p>
            {isOwner
              ? t('لا يمكن لمالك الحلقة مغادرتها. انقل الملكية لمعلم أو مشرف في الحلقة يوافق، أو أرشف الحلقة.', 'The owner cannot leave the circle. Transfer ownership to a teacher or supervisor of the circle who accepts, or archive the circle.')
              : t('قبل المغادرة، ادعُ معلماً آخر وانتظر حتى يقبل الدعوة، أو أرشف الحلقة.', 'Before you leave, invite another teacher and wait until they accept, or archive the circle.')}
          </p>
        </Dialog>
      ) : (
        <ConfirmDialog title={t('مغادرة الحلقة؟', 'Leave circle?')} confirm={t('مغادرة', 'Leave')} danger busy={leave.isPending} error={leave.error && pick(errorText(leave.error))} onConfirm={() => leave.mutate()} onClose={close}>
          <p>{t('لن تبقى عضواً في هذه الحلقة. يبقى سجل تسميعك وحضورك محفوظاً، ويمكنك الانضمام مرة أخرى لاحقاً.', 'You will no longer be a member of this circle. Your recitation and attendance history is kept, and you can join again later.')}</p>
        </ConfirmDialog>
      ))}
    </>
  )
}
