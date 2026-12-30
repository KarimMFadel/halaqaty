import { useMutation, useQueryClient } from '@tanstack/react-query'
import { Archive } from 'lucide-react'
import { useState } from 'react'
import { useNavigate } from 'react-router'
import { api, unwrap, type Schema } from '@/api/client'
import { errorKey, errorText } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { Button, Card, ConfirmDialog, EmptyState, toast } from '@/ui'
import { CircleForm } from './CircleForm'
import { archivedNotice } from './labels'
import { OwnershipCard } from './OwnershipCard'
import { liveSessionQuery, useReloadCircles } from './queries'
import { useCircle, useCircleRole } from './useCircle'

/** What only a teacher may do: edit the circle, archive it and, for its owner, hand it over. */
export function ManageCirclePage() {
  const { t, pick } = useLocale()
  const circle = useCircle()
  const { role } = useCircleRole()
  if (circle.is_archived) return <EmptyState title={pick(archivedNotice)} />
  if (role !== 'teacher') return <EmptyState title={t('لا تملك صلاحية إدارة الحلقة', 'You are not allowed to manage this circle')} />
  return (
    <div className="grid items-start gap-6 lg:grid-cols-[1fr_22rem]">
      <EditCard />
      <div className="flex flex-col gap-6">
        <OwnershipCard />
        <ArchiveCard />
      </div>
    </div>
  )
}

function EditCard() {
  const { t } = useLocale()
  const circle = useCircle()
  const reload = useReloadCircles()
  const save = useMutation({
    mutationFn: (body: Schema<'UpdateCircleRequest'>) => unwrap(api.PUT('/circles/{circleId}', { params: { path: { circleId: circle.id } }, body })),
    onSuccess: async () => {
      await reload(circle.id)
      toast(t('تم حفظ التغييرات', 'Changes saved'))
    },
  })
  return (
    <Card className="sm:p-6">
      <h2 className="mb-4 text-lg font-semibold">{t('تعديل الحلقة', 'Edit circle')}</h2>
      <CircleForm circle={circle} submitLabel={t('حفظ التغييرات', 'Save changes')} busy={save.isPending} error={save.error} onSubmit={(settings) => save.mutate(settings)} />
    </Card>
  )
}

function ArchiveCard() {
  const { t, pick } = useLocale()
  const { id: circleId } = useCircle()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const reload = useReloadCircles()
  const [isConfirming, setConfirming] = useState(false)
  const archive = useMutation({
    mutationFn: () => unwrap(api.DELETE('/circles/{circleId}', { params: { path: { circleId } } })),
    onSuccess: async () => {
      await navigate(`/circles/${circleId}`)
      await reload(circleId)
    },
  })
  const openSession = useMutation({
    mutationFn: () => queryClient.fetchQuery({ ...liveSessionQuery(circleId), staleTime: 0, networkMode: 'always' }),
    onSuccess: (session) => {
      if (session) return navigate(`/circles/${circleId}/room/${session.id}`)
      toast(t('انتهت الجلسة. يمكنك أرشفة الحلقة الآن.', 'The session has ended. You can archive the circle now.'))
      archive.reset()
    },
  })
  const detail = t('ستبقى السجلات والتقارير محفوظة، لكن لن تقبل الحلقة نشاطاً جديداً.', 'Records and reports are kept, but the circle accepts no new activity.')
  const isInSession = archive.error != null && errorKey(archive.error) === 'ERR_CIRCLE_SESSION_ACTIVE'
  const close = () => setConfirming(false)
  return (
    <Card>
      <h2 className="mb-2 text-lg font-semibold">{t('أرشفة الحلقة', 'Archive circle')}</h2>
      <p className="mb-4 text-muted">{detail}</p>
      <Button variant="danger" icon={Archive} onClick={() => { archive.reset(); setConfirming(true) }}>{t('أرشفة', 'Archive')}</Button>
      {isConfirming && (isInSession ? (
        <ConfirmDialog key="session" title={t('أرشفة الحلقة', 'Archive circle')} confirm={t('الانتقال إلى الجلسة', 'Go to session')} busy={openSession.isPending} error={openSession.error && pick(errorText(openSession.error))} onConfirm={() => openSession.mutate()} onClose={close}>
          <p>{t('توجد جلسة نشطة في الحلقة. أنهِ الجلسة أولاً ثم أرشف الحلقة.', 'This circle has an active session. End the session first, then archive the circle.')}</p>
        </ConfirmDialog>
      ) : (
        <ConfirmDialog key="archive" title={t('أرشفة الحلقة', 'Archive circle')} confirm={t('أرشفة', 'Archive')} danger busy={archive.isPending} error={archive.error && pick(errorText(archive.error))} onConfirm={() => archive.mutate()} onClose={close}>
          <p>{detail}</p>
        </ConfirmDialog>
      ))}
    </Card>
  )
}
