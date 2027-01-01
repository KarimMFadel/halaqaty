import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Copy, RefreshCw, Send, X } from 'lucide-react'
import { useState } from 'react'
import { api, unwrap, type Schema } from '@/api/client'
import { errorText } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card, ConfirmDialog, EmptyState, IconButton, LoadError, Loading, SectionTitle, SelectField, toast } from '@/ui'
import { staffErrorText } from './circleErrors'
import { archivedNotice, roleText, unknownInvitation } from './labels'
import { PersonSearch, type FoundPerson } from './PersonSearch'
import { circleInvitationsQuery } from './queries'
import { circleMembersQuery, circleQuery, useCircle, useCircleRole } from './useCircle'
import { useCopyLink } from './useCopyLink'

type Invitation = Schema<'CircleInvitation'>

export function InvitationsPage() {
  const { pick } = useLocale()
  const circle = useCircle()
  if (circle.is_archived) return <EmptyState title={pick(archivedNotice)} />
  return (
    <div className="grid items-start gap-6 lg:grid-cols-2">
      <InviteLinkCard />
      <InvitePerson />
      <div className="lg:col-span-2"><PendingInvitations /></div>
    </div>
  )
}

/** Every member may share the link (OQ-070). Only a teacher may replace it. */
function InviteLinkCard() {
  const { t, pick } = useLocale()
  const circle = useCircle()
  const { role } = useCircleRole()
  const copyLink = useCopyLink()
  const queryClient = useQueryClient()
  const [isConfirming, setConfirming] = useState(false)
  const refresh = useMutation({
    mutationFn: () => unwrap(api.POST('/circles/{circleId}/invite-code/refresh', { params: { path: { circleId: circle.id } } })),
    onSuccess: async () => {
      await queryClient.invalidateQueries(circleQuery(circle.id))
      setConfirming(false)
    },
  })
  const link = circle.invite_link
  return (
    <Card>
      <h2 className="mb-3 text-lg font-semibold">{t('رابط الدعوة', 'Invite link')}</h2>
      <p dir="ltr" className="rounded-xl bg-soft p-3 text-center text-xl font-bold tracking-wide text-on-soft select-all">{circle.invite_code}</p>
      <p dir="ltr" className="mt-3 text-sm break-all text-muted select-all">{link}</p>
      <div className="mt-4 flex flex-wrap gap-2">
        <Button icon={Copy} onClick={() => void copyLink(link, ['تم نسخ رابط الدعوة', 'Invite link copied'])}>{t('نسخ رابط الدعوة', 'Copy invite link')}</Button>
        {role === 'teacher' && <Button variant="outlined" icon={RefreshCw} onClick={() => { refresh.reset(); setConfirming(true) }}>{t('تحديث رابط الدعوة', 'Refresh invite link')}</Button>}
      </div>
      {isConfirming && (
        <ConfirmDialog title={t('تحديث رابط الدعوة', 'Refresh invite link')} confirm={t('تحديث', 'Refresh')} busy={refresh.isPending} error={refresh.error && pick(errorText(refresh.error))} onConfirm={() => refresh.mutate()} onClose={() => setConfirming(false)}>
          <p>{t('سيتوقف الرابط السابق عن العمل.', 'The current link will stop working.')}</p>
        </ConfirmDialog>
      )}
    </Card>
  )
}

/** Students invite students; a teacher or supervisor may also invite a teacher. */
function InvitePerson() {
  const { t, pick } = useLocale()
  const circle = useCircle()
  const { isStaff } = useCircleRole()
  const queryClient = useQueryClient()
  const [role, setRole] = useState<Invitation['role']>('student')
  const invitations = circleInvitationsQuery(circle.id)
  const invite = useMutation({
    mutationFn: (person: FoundPerson) => unwrap(api.POST('/circles/{circleId}/invitations', { params: { path: { circleId: circle.id } }, body: { recipient_user_id: person.id, role } })),
    onSuccess: (sent) => {
      toast(sent.role === 'teacher' ? t('أُرسلت دعوة المعلم؛ يلزم قبولها', 'Teacher invitation sent; acceptance is required') : t('أُرسلت دعوة الطالب', 'Student invitation sent'))
      void queryClient.invalidateQueries(invitations)
    },
  })
  return (
    <Card className="flex flex-col gap-4">
      <h2 className="text-lg font-semibold">{t('دعوة عضو', 'Invite a member')}</h2>
      {isStaff && (
        <SelectField label={t('الدور', 'Role')} value={role} onChange={(event) => setRole(event.target.value as Invitation['role'])}>
          <option value="student">{pick(roleText.student)}</option>
          <option value="teacher">{pick(roleText.teacher)}</option>
        </SelectField>
      )}
      <PersonSearch
        label={t('ابحث عن مستخدم', 'Search for a user')}
        action={(person) => (
          <IconButton icon={Send} className="[&_svg]:rtl:-scale-x-100" label={t(`إرسال الدعوة إلى ${person.display_name}`, `Send invitation to ${person.display_name}`)} disabled={invite.isPending} onClick={() => invite.mutate(person)} />
        )}
      />
      {invite.error && <p role="alert" className="text-danger">{pick(staffErrorText(invite.error))}</p>}
    </Card>
  )
}

function PendingInvitations() {
  const { t, pick } = useLocale()
  const { date } = useDateTexts()
  const circle = useCircle()
  const { isStaff } = useCircleRole()
  const invitations = useQuery(circleInvitationsQuery(circle.id))
  const members = useQuery(circleMembersQuery(circle.id))
  const [revoking, setRevoking] = useState<Invitation | null>(null)
  // The contract names no recipient; only someone who is already a member is known by name.
  const recipientName = (invitation: Invitation) => {
    const member = members.data?.find((known) => known.user_id === invitation.recipient_user_id)
    return member ? pick(personName(member.display_name ?? null)) : invitation.recipient_user_id
  }
  return (
    <section>
      <SectionTitle>{t('الدعوات المعلقة', 'Pending invitations')}</SectionTitle>
      {invitations.isPending && <Loading label={t('جارٍ تحميل الدعوات...', 'Loading invitations...')} />}
      {invitations.error && <LoadError error={invitations.error} title={t('تعذر تحميل الدعوات', 'Could not load invitations')} onRetry={() => void invitations.refetch()} />}
      {invitations.data?.length === 0 && <EmptyState title={t('لا توجد دعوات معلقة', 'No pending invitations')} />}
      {(invitations.data?.length ?? 0) > 0 && (
        <ul className="divide-y divide-line rounded-xl border border-line bg-surface">
          {invitations.data!.map((invitation) => (
            <li key={invitation.id} className="flex items-center gap-3 px-4 py-2">
              <div className="min-w-0 flex-1">
                <p className="font-semibold">{invitation.role === 'teacher' ? t('دعوة معلم', 'Teacher invitation') : invitation.role === 'student' ? t('دعوة طالب', 'Student invitation') : pick(unknownInvitation)}</p>
                <p className="text-sm break-all text-muted">{recipientName(invitation)}</p>
                <p className="text-sm text-muted">{date(invitation.created_at)}</p>
              </div>
              {isStaff && <IconButton icon={X} label={t('إلغاء الدعوة', 'Revoke invitation')} onClick={() => setRevoking(invitation)} />}
            </li>
          ))}
        </ul>
      )}
      {revoking && <RevokeDialog invitation={revoking} onClose={() => setRevoking(null)} />}
    </section>
  )
}

function RevokeDialog({ invitation, onClose }: { invitation: Invitation; onClose: () => void }) {
  const { t, pick } = useLocale()
  const queryClient = useQueryClient()
  const circleId = invitation.circle_id
  const revoke = useMutation({
    mutationFn: () => unwrap(api.DELETE('/circles/{circleId}/invitations/{invitationId}', { params: { path: { circleId, invitationId: invitation.id } } })),
    onSuccess: async () => {
      await queryClient.invalidateQueries(circleInvitationsQuery(circleId))
      onClose()
    },
  })
  return (
    <ConfirmDialog title={t('إلغاء الدعوة؟', 'Revoke invitation?')} confirm={t('إلغاء الدعوة', 'Revoke')} danger busy={revoke.isPending} error={revoke.error && pick(errorText(revoke.error))} onConfirm={() => revoke.mutate()} onClose={onClose}>
      <p>{t('لن يتمكن المستلم من قبول هذه الدعوة.', 'The recipient will no longer be able to accept this invitation.')}</p>
    </ConfirmDialog>
  )
}
