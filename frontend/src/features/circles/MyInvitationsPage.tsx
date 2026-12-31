import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { ChevronLeft, KeyRound, MailOpen } from 'lucide-react'
import { Link, useNavigate } from 'react-router'
import { api, unwrap, type Schema } from '@/api/client'
import { useLocale } from '@/i18n/locale'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card, EmptyState, LoadError, Loading, PageHeader, toast } from '@/ui'
import { CircleBadge } from './CircleCard'
import { joinErrorText } from './circleErrors'
import { unknownInvitation } from './labels'
import { ownershipQuestion } from './OwnershipRequestsPage'
import { myInvitationsQuery, myOwnershipRequestsQuery, useReloadCircles } from './queries'
import { useReloadOnNotice } from './useReloadOnNotice'

/** Named invitations and ownership requests that wait for my answer. */
export function MyInvitationsPage() {
  const { t, pick } = useLocale()
  const reload = useReloadCircles()
  useReloadOnNotice(() => void reload())
  const invitations = useQuery(myInvitationsQuery)
  const transfers = useQuery(myOwnershipRequestsQuery)
  return (
    <div className="mx-auto max-w-3xl">
      <PageHeader back="/circles" title={t('دعوات الحلقات', 'Circle invitations')} />
      <div className="flex flex-col gap-4">
        {(invitations.isPending || transfers.isPending) && <Loading label={t('جارٍ تحميل الدعوات...', 'Loading invitations...')} />}
        {invitations.error && <LoadError error={invitations.error} title={t('تعذر تحميل الدعوات', 'Could not load invitations')} onRetry={() => void invitations.refetch()} />}
        {transfers.error && <LoadError error={transfers.error} title={t('تعذر تحميل طلبات الملكية', 'Could not load ownership requests')} onRetry={() => void transfers.refetch()} />}
        {invitations.data?.length === 0 && transfers.data?.length === 0 && <EmptyState icon={MailOpen} title={t('لا توجد دعوات معلقة', 'No pending invitations')} />}
        {transfers.data?.map((transfer) => (
          <Link key={transfer.id} to={`/ownership-requests/${transfer.id}`} className="flex items-center gap-3 rounded-xl border border-line bg-surface p-4 hover:border-primary">
            <span className="grid size-12 shrink-0 place-items-center rounded-2xl bg-gold text-on-gold"><KeyRound className="size-6" aria-hidden /></span>
            <span className="min-w-0 flex-1">
              <span className="block font-semibold">{t('طلب نقل ملكية حلقة', 'Circle ownership request')}</span>
              <span className="block text-muted">{pick(ownershipQuestion(transfer))}</span>
            </span>
            <ChevronLeft className="flip size-5 shrink-0 text-muted" aria-hidden />
          </Link>
        ))}
        {invitations.data?.map((invitation) => <InvitationCard key={invitation.id} invitation={invitation} />)}
      </div>
    </div>
  )
}

function InvitationCard({ invitation }: { invitation: Schema<'CircleInvitation'> }) {
  const { t, pick } = useLocale()
  const { date } = useDateTexts()
  const navigate = useNavigate()
  const reload = useReloadCircles()
  const queryClient = useQueryClient()
  const accept = useMutation({
    mutationFn: () => unwrap(api.POST('/circle-invitations/{invitationId}/accept', { params: { path: { invitationId: invitation.id } } })),
    onSuccess: async () => {
      toast(t('تم قبول الدعوة', 'Invitation accepted'))
      await reload(invitation.circle_id)
      await navigate(`/circles/${invitation.circle_id}`)
    },
    // A withdrawn invitation leaves the list, and its card cannot say why any more.
    onError: async (error) => {
      await reload()
      if (!queryClient.getQueryData(myInvitationsQuery.queryKey)?.some(({ id }) => id === invitation.id)) toast(pick(joinErrorText(error, 'public')))
    },
  })
  return (
    <Card className="flex flex-wrap items-center gap-3">
      <CircleBadge />
      <div className="min-w-0 flex-1 basis-52">
        <p className="font-semibold">{invitation.role === 'teacher' ? t('دعوة لتولي دور المعلم', 'Teacher invitation') : invitation.role === 'student' ? t('دعوة للانضمام كطالب', 'Student invitation') : pick(unknownInvitation)}</p>
        <p className="text-sm text-muted">{date(invitation.created_at)}</p>
        <p className="text-sm break-all text-muted">{t('معرّف الحلقة', 'Circle ID')}: <bdi>{invitation.circle_id}</bdi></p>
        {accept.error && <p role="alert" className="text-danger">{t('تعذر قبول الدعوة', 'Could not accept invitation')}. {pick(joinErrorText(accept.error, 'public'))}</p>}
      </div>
      {(invitation.role === 'teacher' || invitation.role === 'student') && <Button busy={accept.isPending} onClick={() => accept.mutate()}>{t('قبول', 'Accept')}</Button>}
    </Card>
  )
}
