import { Hand, MessageCircleQuestionMark, UserMinus } from 'lucide-react'
import { useState } from 'react'
import { useSafetyActions, useBlockedIds, useUnblock } from '@/features/chat/safety'
import { roleText } from '@/features/circles/labels'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { Button, ConfirmDialog, Menu, PersonInitial, type MenuItem } from '@/ui'
import { liveSession, type LiveView } from '../liveSession'
import { presentPeople } from '../participants'
import { YouMark } from './OrderRow'

/** Who is present, with raised hands, and what staff can do for each person. */
export function PeoplePanel({ view }: { view: LiveView }) {
  const { t } = useLocale()
  const [removing, setRemoving] = useState<{ userId: string; name: string } | null>(null)
  const present = presentPeople(view.participants)
  return (
    <>
      <h2 className="font-semibold max-lg:sr-only">{t(`المشاركون (${present.length})`, `People (${present.length})`)}</h2>
      {present.length === 0 && <p className="py-4 text-muted">{t('لا يوجد مشاركون حاضرون بعد', 'No participants are present yet')}</p>}
      <ul>
        {present.map(({ user_id: userId, display_name: name, ...person }) => {
          // A row without an identity is an erased person: nothing can be done about them.
          if (!userId || name === null) return null
          return <PersonRow key={userId} view={view} person={{ ...person, userId, name }} onRemove={setRemoving} />
        })}
      </ul>
      {removing && (
        <ConfirmDialog
          title={t(`إزالة ${removing.name} من الجلسة؟`, `Remove ${removing.name} from the session?`)}
          confirm={t('إزالة', 'Remove')}
          danger
          onClose={() => setRemoving(null)}
          onConfirm={() => { setRemoving(null); void liveSession.remove(removing.userId) }}
        >
          <p>{t('ينتهي حضور هذا المشارك في الجلسة ويتوقف الصوت عنه.', 'They leave the session and stop hearing it.')}</p>
        </ConfirmDialog>
      )}
    </>
  )
}

interface PersonRowProps {
  view: LiveView
  person: { userId: string; name: string; role: 'teacher' | 'supervisor' | 'student'; hand_raised_at: string | null }
  onRemove: (person: { userId: string; name: string }) => void
}

function PersonRow({ view, person: { userId, role, hand_raised_at: handRaisedAt, ...person }, onRemove }: PersonRowProps) {
  const { t, pick } = useLocale()
  const safety = useSafetyActions()
  const unblock = useUnblock(userId)
  const isBlocked = useBlockedIds().has(userId)
  const name = pick(personName(person.name))
  const isSelf = userId === view.userId
  const isEnabled = view.status === 'connected'
  const wasAsked = view.asked.has(userId)
  const isHandRaised = handRaisedAt !== null

  const staffItems = (items: MenuItem[]): MenuItem[] => [
    {
      label: wasAsked ? t('تم إرسال الطلب', 'Request sent') : t('اطلب منه التحدث', 'Ask to speak'),
      icon: MessageCircleQuestionMark,
      disabled: !isEnabled || wasAsked,
      onSelect: () => void liveSession.askToSpeak(userId),
    },
    ...items,
    { label: t('إزالة من الجلسة', 'Remove from the session'), icon: UserMinus, danger: true, disabled: !isEnabled, onSelect: () => onRemove({ userId, name }) },
  ]
  const safetyItems = [
    ...safety.itemsFor({ userId, name }),
    ...(isBlocked ? [{ label: t('إلغاء الحظر', 'Unblock'), disabled: unblock.isPending, onSelect: unblock.run }] : []),
  ]
  return (
    <li className="flex min-h-16 items-center gap-3 border-b border-line py-1 last:border-0">
      <PersonInitial name={name} className="size-9 shrink-0 text-sm" />
      <div className="min-w-0 flex-1">
        <span className="break-words">{name}</span>
        {isSelf && <YouMark />}
        <span className="block text-sm text-muted">{pick(roleText[role])}{isHandRaised && ` · ${t('رافع اليد', 'Hand raised')}`}</span>
        {wasAsked && <span role="status" className="block text-sm text-muted">{t('تم إرسال الطلب', 'Request sent')}</span>}
      </div>
      {isHandRaised && <Hand className="size-5 shrink-0 text-primary" aria-hidden />}
      {view.isModerator && <Button variant="text" disabled={!isEnabled} aria-label={t(`كتم ${name}`, `Mute ${name}`)} onClick={() => void liveSession.mute(userId)}>{t('كتم', 'Mute')}</Button>}
      {!isSelf && <Menu label={t(`إجراءات أخرى: ${name}`, `More actions for ${name}`)} items={view.isModerator ? staffItems(safetyItems) : safetyItems} />}
      {isSelf && view.isModerator && <span className="w-12" />}
      {safety.dialog}
    </li>
  )
}
