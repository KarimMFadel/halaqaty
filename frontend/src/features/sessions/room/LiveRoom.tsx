import { useQuery } from '@tanstack/react-query'
import { ArrowRight, Lock, Settings2 } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router'
import { CircleConversation } from '@/features/chat/ConversationView'
import { circleQuery } from '@/features/circles/useCircle'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useRealtimeEvents } from '@/realtime/realtime'
import { cx } from '@/ui'
import { presentText } from '../labels'
import type { LiveView } from '../liveSession'
import { presentPeople } from '../participants'
import { sessionsPath } from '../paths'
import { currentTurn, teacherStep } from '../turns'
import { LeaveButton } from './LeaveButton'
import { SoundSettings } from './MicrophoneDialogs'
import { PeoplePanel } from './PeoplePanel'
import { RoomBar, type RoomPanel } from './RoomBar'
import { RoomNotices } from './RoomNotices'
import { RoomStage } from './RoomStage'
import { StaffTurnPanel } from './StaffTurnPanel'
import { StudentTurnPanel, TurnAnnouncement } from './StudentTurnPanel'
import { useDueAssignment } from './useDueAssignment'

/** The room while the person is in it: the circle, the order beside or under it, people, chat, and the bar. */
export function LiveRoom({ view, circleId, onLeft }: { view: LiveView; circleId: string; onLeft: () => void }) {
  const { t } = useLocale()
  const [panel, setPanel] = useState<RoomPanel>('turn')
  const { hasNewMessages, markSeen } = useNewMessages(circleId, view.userId, panel === 'chat')
  const due = useDueAssignment(view)
  const { queue } = view
  const isGrading = view.isModerator && teacherStep(queue?.queue ?? null, view.userId, queue?.gradingEntryId ?? null).main === 'saveGrade'
  const showPanel = (next: RoomPanel) => {
    if (next === 'chat') markSeen()
    setPanel(next)
  }
  const isTurn = panel === 'turn'
  return (
    <div className="live-room flex h-dvh flex-col overflow-hidden bg-canvas">
      <RoomHeader view={view} circleId={circleId} onLeft={onLeft} />
      <RoomNotices view={view} isOrderShown={isTurn} />
      <TurnAnnouncement view={view} />
      <main className={cx('flex min-h-0 flex-1 flex-col lg:flex-row lg:overflow-hidden', panel !== 'chat' && 'overflow-y-auto')}>
        <div className={cx('lg:flex lg:min-w-0 lg:flex-1 lg:overflow-y-auto lg:bg-(--stage)', !isTurn && 'max-lg:hidden')}>
          <RoomStage
            queue={queue?.queue ?? null}
            participants={view.participants}
            isKnown={Boolean(queue?.queue) || queue?.status === 'ready'}
            isSmall={view.isModerator}
            isLine={isGrading || Boolean(queue?.completedTurn)}
          />
        </div>
        <section className="flex min-h-0 flex-1 flex-col max-lg:min-h-fit lg:w-[30rem] lg:flex-none lg:overflow-y-auto lg:border-s lg:border-line xl:w-[34rem]">
          {!isTurn && <PanelStrip view={view} panel={panel} onBack={() => setPanel('turn')} />}
          {/* It stays while people or chat show, so a grade in progress is kept. */}
          <div hidden={!isTurn} className={cx('flex-1 flex-col px-4 pt-3 lg:px-6 lg:pt-5', isTurn && 'flex')}>
            {view.isModerator ? <StaffTurnPanel view={view} due={due} /> : <StudentTurnPanel view={view} due={due.range} />}
          </div>
          {panel === 'people' && <div className="px-4 pt-2 pb-24 lg:px-6 lg:pt-5"><PeoplePanel view={view} /></div>}
          {panel === 'chat' && <div className="flex min-h-0 flex-1 flex-col bg-surface"><CircleConversation circleId={circleId} title={t('محادثة الحلقة', 'Circle chat')} /></div>}
        </section>
      </main>
      <RoomBar view={view} panel={panel} hasNewMessages={hasNewMessages} onPanel={showPanel} />
    </div>
  )
}

function RoomHeader({ view, circleId, onLeft }: { view: LiveView; circleId: string; onLeft: () => void }) {
  const { t, pick } = useLocale()
  const { data: circle } = useQuery(circleQuery(circleId))
  const [showsSound, setShowsSound] = useState(false)
  const back = t('العودة إلى الحلقة مع بقائك في الجلسة', 'Back to the circle. You stay in the session.')
  return (
    <header className="on-stage flex items-center gap-1 bg-(--stage) px-2 pt-3 pb-2 text-(--stage-ink) lg:px-4">
      <Link to={sessionsPath(circleId)} aria-label={back} title={back} className="grid size-12 shrink-0 place-items-center rounded-xl hover:bg-white/10"><ArrowRight className="flip size-6" aria-hidden /></Link>
      <div className="min-w-0 flex-1">
        <h1 className="truncate text-lg leading-snug font-semibold"><bdi>{circle?.name ?? t('الجلسة المباشرة', 'Live session')}</bdi></h1>
        <p className="flex flex-wrap items-center gap-x-2 text-sm text-(--stage-muted)">
          <span className="size-2 rounded-full bg-(--stage-now)" aria-hidden />
          {t('مباشر', 'Live')} · {pick(presentText(presentPeople(view.participants).length))}
          {view.isLocked && <span className="flex items-center gap-1"><Lock className="size-3.5" aria-hidden />{t('الجلسة مقفلة', 'Session locked')}</span>}
        </p>
        <p className="sr-only" role="status">{view.status === 'connected' && t('تم الاتصال. يمكنك الاستماع الآن.', 'Connected. You can listen now.')}</p>
      </div>
      <button type="button" aria-label={t('إعدادات الصوت', 'Sound settings')} title={t('إعدادات الصوت', 'Sound settings')} onClick={() => setShowsSound(true)} className="grid size-12 shrink-0 place-items-center rounded-xl hover:bg-white/10"><Settings2 className="size-5" aria-hidden /></button>
      <LeaveButton onLeft={onLeft} className="min-h-12 rounded-lg border border-(--stage-ink) px-4 font-semibold hover:bg-white/10 disabled:opacity-60">
        {view.isDeparting ? t('لحظة من فضلك...', 'One moment...') : t('مغادرة', 'Leave')}
      </LeaveButton>
      {showsSound && <SoundSettings onClose={() => setShowsSound(false)} />}
    </header>
  )
}

/** On a phone, people and chat cover the circle: this says whose turn it is, and leads back. */
function PanelStrip({ view, panel, onBack }: { view: LiveView; panel: RoomPanel; onBack: () => void }) {
  const { t, pick } = useLocale()
  const current = currentTurn(view.queue?.queue ?? null)
  const name = pick(personName(current?.student_name ?? null))
  const count = presentPeople(view.participants).length
  const back = t('العودة إلى الدور', 'Back to the recitation')
  return (
    <div className="on-stage flex min-h-14 items-center bg-(--stage) px-2 text-(--stage-ink) lg:bg-surface lg:text-ink">
      <button type="button" aria-label={back} title={back} onClick={onBack} className="grid size-12 shrink-0 place-items-center rounded-xl hover:bg-white/10 lg:hover:bg-soft"><ArrowRight className="flip size-5" aria-hidden /></button>
      <div className="py-1.5 leading-snug">
        {panel === 'people' && <p className="font-semibold lg:hidden">{t(`المشاركون (${count})`, `People (${count})`)}</p>}
        <p className={cx(panel === 'people' ? 'text-sm' : 'font-semibold', 'lg:text-base lg:font-semibold')}>
          {!current ? <span className={cx(panel === 'people' && 'max-lg:hidden')}>{back}</span>
          : current.status === 'reciting' ? t(`يتلو الآن: ${name}`, `Reciting now: ${name}`)
          : t(`جاء الدور: ${name}`, `Up now: ${name}`)}
        </p>
      </div>
    </div>
  )
}

/** Whether someone else wrote while the chat was not on screen. */
function useNewMessages(circleId: string, userId: string | null, isChatShown: boolean) {
  const [hasNewMessages, setHasNew] = useState(false)
  useRealtimeEvents(({ type, payload }) => {
    if (type === 'chat.message' && payload.circle_id === circleId && payload.sender_id !== userId && !isChatShown) setHasNew(true)
  })
  return { hasNewMessages, markSeen: () => setHasNew(false) }
}
