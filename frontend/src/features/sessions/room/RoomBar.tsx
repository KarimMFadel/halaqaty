import { Ellipsis, Hand, HandGrab, Lock, LockOpen, MessageCircle, MicOff, Users, type LucideIcon } from 'lucide-react'
import { useLocale } from '@/i18n/locale'
import { cx } from '@/ui'
import { handsRaisedText } from '../labels'
import { liveSession, raisedHands, type LiveView } from '../liveSession'
import { MicrophoneButton } from './MicrophoneButton'
import { RoomMenu } from './RoomMenu'

export type RoomPanel = 'turn' | 'people' | 'chat'

interface RoomBarProps {
  view: LiveView
  panel: RoomPanel
  hasNewMessages: boolean
  onPanel: (panel: RoomPanel) => void
}

/** Always in reach: the microphone, then people, chat, and the hand or the teacher's own actions. */
export function RoomBar({ view, panel, hasNewMessages, onPanel }: RoomBarProps) {
  const { t, pick } = useLocale()
  const isLive = view.status === 'connected' && !view.isDeparting
  const isHandRaised = view.participants.some((person) => person.user_id === view.userId && person.hand_raised_at !== null)
  const hands = view.isModerator ? raisedHands(view.participants) : 0
  const toggleHand = () => liveSession.setHand(!isHandRaised)
  const toggle = (chosen: RoomPanel) => onPanel(panel === chosen ? 'turn' : chosen)

  const people = <BarButton icon={Users} label={t('المشاركون', 'People')} isPressed={panel === 'people'} badge={hands} badgeLabel={pick(handsRaisedText(hands))} onClick={() => toggle('people')} />
  const chat = <BarButton icon={MessageCircle} label={t('المحادثة', 'Chat')} isPressed={panel === 'chat'} hasDot={hasNewMessages} badgeLabel={t('رسائل جديدة', 'New messages')} onClick={() => toggle('chat')} />
  const hand = <BarButton icon={isHandRaised ? HandGrab : Hand} label={isHandRaised ? t('إنزال اليد', 'Lower hand') : t('رفع اليد', 'Raise hand')} isPressed={isHandRaised} isDisabled={!isLive} onClick={toggleHand} />
  const more = (
    <RoomMenu
      label={t('المزيد', 'More')}
      isAbove
      className={barButton(false, 'w-full')}
      items={[
        { label: isHandRaised ? t('إنزال يدي', 'Lower my hand') : t('رفع يدي', 'Raise my hand'), icon: Hand, disabled: !isLive, onSelect: toggleHand },
        { label: t('كتم الجميع', 'Mute everyone'), icon: MicOff, disabled: !isLive, onSelect: () => void liveSession.muteAll() },
        {
          label: view.isLocked ? t('إلغاء قفل الجلسة', 'Unlock the session') : t('قفل الجلسة', 'Lock the session'),
          detail: view.isLocked ? t('يستطيع آخرون الدخول من جديد', 'Others can join again') : t('لا يدخل أحد جديد', 'Nobody new can join'),
          icon: view.isLocked ? LockOpen : Lock,
          disabled: !isLive,
          onSelect: () => void liveSession.setLock(!view.isLocked),
        },
      ]}
    >
      <Ellipsis className="size-6" aria-hidden />{t('المزيد', 'More')}
    </RoomMenu>
  )
  return (
    <footer className="border-t border-line bg-surface pb-[env(safe-area-inset-bottom)]">
      {view.isAudioLive && view.isMicrophoneOn && (
        <p className="flex items-center justify-center gap-2 px-4 pt-1.5 text-sm font-semibold text-primary">
          <span className="size-2.5 rounded-full bg-primary motion-safe:animate-pulse" aria-hidden />
          {view.status === 'connected' ? t('ميكروفونك مفتوح، والجميع يسمعك', 'Your microphone is on. Everyone can hear you') : t('ميكروفونك مفتوح', 'Your microphone is on')}
        </p>
      )}
      <div role="toolbar" aria-label={t('أدوات الحلقة', 'Circle controls')} className="mx-auto grid max-w-2xl grid-cols-[1.35fr_1fr_1fr_1fr] gap-1 p-2">
        <MicrophoneButton view={view} />
        {view.isModerator ? <>{people}{chat}{more}</> : <>{hand}{chat}{people}</>}
      </div>
    </footer>
  )
}

interface BarButtonProps {
  icon: LucideIcon
  label: string
  isPressed: boolean
  isDisabled?: boolean
  /** A number on the icon, hidden at zero. */
  badge?: number
  hasDot?: boolean
  badgeLabel?: string
  onClick: () => void
}

const barButton = (isPressed: boolean, more = '') =>
  cx('flex min-h-16 flex-col items-center justify-center gap-0.5 rounded-2xl px-1 text-xs disabled:opacity-40', isPressed ? 'bg-soft text-on-soft' : 'hover:bg-soft', more)

function BarButton({ icon: Icon, label, isPressed, isDisabled, badge = 0, hasDot, badgeLabel, onClick }: BarButtonProps) {
  const isMarked = badge > 0 || hasDot
  return (
    <button type="button" aria-pressed={isPressed} disabled={isDisabled} onClick={onClick} className={barButton(isPressed)}>
      <span className="relative">
        <Icon className="size-6" aria-hidden />
        {isMarked && (
          <span aria-hidden className={cx('absolute -end-2 -top-1.5 rounded-full bg-danger text-on-danger', badge > 0 ? 'grid h-4.5 min-w-4.5 place-items-center px-1 text-[11px] leading-none font-semibold' : 'size-2.5')}>
            {badge > 0 && badge}
          </span>
        )}
      </span>
      {label}
      {isMarked && <span className="sr-only">, {badgeLabel}</span>}
    </button>
  )
}
