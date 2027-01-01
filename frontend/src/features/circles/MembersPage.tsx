import { useMutation, useQuery } from '@tanstack/react-query'
import { Ban, MessageSquare, UserMinus, UserRoundCog } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router'
import { api, unwrap } from '@/api/client'
import { useUser } from '@/auth/store'
import { useBlockedIds, useSafetyActions, useUnblock } from '@/features/chat/safety'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { Badge, ConfirmDialog, LoadError, Menu, PersonInitial, SectionTitle, SelectField, toast, type MenuItem } from '@/ui'
import { staffErrorText } from './circleErrors'
import { roleText } from './labels'
import { useReloadCircles } from './queries'
import { canChangeRole, canOpenDirectChat, canRemoveMember } from './roleRules'
import { circleMembersQuery, isStaffRole, useCircle, useCircleRole, type CircleMember, type CircleRole } from './useCircle'

type OpenDialog = { kind: 'role' | 'remove'; member: CircleMember } | null

export function MembersPage() {
  const { t } = useLocale()
  const circle = useCircle()
  const members = useQuery(circleMembersQuery(circle.id))
  const [dialog, setDialog] = useState<OpenDialog>(null)
  const close = () => setDialog(null)
  return (
    <section>
      <SectionTitle>{t('أعضاء الحلقة', 'Circle members')} ({members.data?.length})</SectionTitle>
      {circle.is_archived && <p className="mb-4 text-muted">{t('الحلقة مؤرشفة. لا يمكن تعديل الأعضاء.', 'This circle is archived. Members cannot be changed.')}</p>}
      {members.error && <div className="mb-4"><LoadError error={members.error} title={t('حدث خطأ أثناء تحميل الأعضاء', 'Could not load circle members')} onRetry={() => void members.refetch()} /></div>}
      <ul className="divide-y divide-line rounded-xl border border-line bg-surface">
        {members.data?.map((member) => <MemberRow key={member.user_id} member={member} onOpen={(kind) => setDialog({ kind, member })} />)}
      </ul>
      {dialog?.kind === 'role' && <RoleDialog circleId={circle.id} member={dialog.member} onClose={close} />}
      {dialog?.kind === 'remove' && <RemoveDialog circleId={circle.id} member={dialog.member} onClose={close} />}
    </section>
  )
}

function MemberRow({ member, onOpen }: { member: CircleMember; onOpen: (kind: 'role' | 'remove') => void }) {
  const { t, pick } = useLocale()
  const { date } = useDateTexts()
  const me = useUser()
  const { is_archived: isArchived } = useCircle()
  const { role } = useCircleRole()
  const userId = member.user_id!
  const name = pick(personName(member.display_name ?? null))
  const viewer = { userId: me.id, role, isArchived }
  const safety = useSafetyActions()
  const isBlocked = useBlockedIds().has(userId)
  const unblock = useUnblock(userId)
  const actions: MenuItem[] = [
    ...(canChangeRole(viewer, member) ? [{ label: t('إدارة الدور', 'Change role'), icon: UserRoundCog, onSelect: () => onOpen('role') }] : []),
    ...(canRemoveMember(viewer, member) ? [{ label: t('إزالة العضو', 'Remove member'), icon: UserMinus, danger: true, onSelect: () => onOpen('remove') }] : []),
    ...(userId === me.id ? [] : safety.itemsFor({ userId, name })),
    ...(isBlocked ? [{ label: t('إلغاء الحظر', 'Unblock'), icon: Ban, disabled: unblock.isPending, onSelect: unblock.run }] : []),
  ]
  return (
    <li className="flex items-center gap-3 px-4 py-2">
      <PersonInitial name={name} />
      <div className="flex min-w-0 flex-1 flex-col items-start gap-1 sm:flex-row sm:items-center sm:justify-between">
        <div className="min-w-0">
          <p className="font-semibold break-words">{name}</p>
          {member.joined_at && <p className="text-sm text-muted">{t('انضم في', 'Joined')}: {date(member.joined_at)}</p>}
        </div>
        <Badge tone={isStaffRole(member.role) ? 'green' : 'neutral'}>{pick(roleText[member.role ?? 'student'])}</Badge>
      </div>
      {canOpenDirectChat(viewer, member) && (
        <Link to={`/chats/${userId}`} aria-label={t(`محادثة مباشرة مع ${name}`, `Direct chat with ${name}`)} title={t('محادثة مباشرة', 'Direct chat')} className="grid size-12 shrink-0 place-items-center rounded-xl text-primary hover:bg-soft">
          <MessageSquare className="size-5" aria-hidden />
        </Link>
      )}
      <Menu label={t(`خيارات ${name}`, `Options for ${name}`)} items={actions} />
      {safety.dialog}
    </li>
  )
}

interface MemberDialogProps {
  circleId: string
  member: CircleMember
  onClose: () => void
}

/** Changes a role at once, except teacher: that needs the person's own agreement, so it sends an invitation. */
function RoleDialog({ circleId, member, onClose }: MemberDialogProps) {
  const { t, pick } = useLocale()
  const reload = useReloadCircles()
  const choices = (Object.keys(roleText) as CircleRole[]).filter((known) => known !== member.role)
  const [role, setRole] = useState<CircleRole>(choices.at(-1)!)
  const name = pick(personName(member.display_name ?? null))
  const userId = member.user_id!
  const isInvitation = role === 'teacher'
  const change = useMutation({
    mutationFn: async () => {
      if (isInvitation) await unwrap(api.POST('/circles/{circleId}/invitations', { params: { path: { circleId } }, body: { recipient_user_id: userId, role: 'teacher' } }))
      else await unwrap(api.PUT('/circles/{circleId}/members/{userId}/role', { params: { path: { circleId, userId } }, body: { role } }))
    },
    onSuccess: () => {
      if (isInvitation) toast(t('أُرسلت دعوة المعلم؛ يلزم قبولها', 'Teacher invitation sent; acceptance is required'))
      onClose()
      void reload(circleId)
    },
  })
  return (
    <ConfirmDialog title={t('تأكيد تغيير الدور', 'Change role')} confirm={t('تأكيد', 'Confirm')} busy={change.isPending} error={change.error && pick(staffErrorText(change.error))} onConfirm={() => change.mutate()} onClose={onClose}>
      <SelectField label={t('الدور', 'Role')} value={role} onChange={(event) => { setRole(event.target.value as CircleRole); change.reset() }}>
        {choices.map((choice) => <option key={choice} value={choice}>{pick(roleText[choice])}</option>)}
      </SelectField>
      <p>
        {isInvitation
          ? t(`سيتم إرسال دعوة إلى ${name}. لن يصبح معلماً حتى يقبلها.`, `${name} will get an invitation and becomes a teacher only after accepting it.`)
          : t(`تغيير دور ${name} إلى ${roleText[role][0]}؟`, `Change ${name} to ${roleText[role][1]}?`)}
      </p>
    </ConfirmDialog>
  )
}

function RemoveDialog({ circleId, member, onClose }: MemberDialogProps) {
  const { t, pick } = useLocale()
  const reload = useReloadCircles()
  const name = pick(personName(member.display_name ?? null))
  const remove = useMutation({
    mutationFn: () => unwrap(api.DELETE('/circles/{circleId}/members/{userId}', { params: { path: { circleId, userId: member.user_id! } } })),
    onSuccess: () => {
      onClose()
      void reload(circleId)
    },
  })
  return (
    <ConfirmDialog title={t('إزالة عضو', 'Remove member')} confirm={t('إزالة', 'Remove')} danger busy={remove.isPending} error={remove.error && pick(staffErrorText(remove.error))} onConfirm={() => remove.mutate()} onClose={onClose}>
      <p>{t(`إزالة ${name} من الحلقة؟`, `Remove ${name} from the circle?`)}</p>
    </ConfirmDialog>
  )
}
