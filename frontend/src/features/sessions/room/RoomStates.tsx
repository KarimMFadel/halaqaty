import { AudioLines, CalendarClock, CircleAlert, CircleCheck, Radio, UserX, WifiOff, type LucideIcon, Lock } from 'lucide-react'
import { useEffect, useState, type ReactNode } from 'react'
import type { Schema } from '@/api/client'
import { useLocale, type Text } from '@/i18n/locale'
import { Button, LinkButton, LoadError, Spinner } from '@/ui'
import type { LiveView } from '../liveSession'
import { roomPath, sessionsPath, summaryPath } from '../paths'
import { LeaveButton } from './LeaveButton'

interface StatePageProps {
  icon?: LucideIcon
  title: string
  detail?: string | null
  /** An error is announced at once. */
  isAlert?: boolean
  children?: ReactNode
}

/** What the room says while the person is not in it. */
function StatePage({ icon: Icon, title, detail, isAlert, children }: StatePageProps) {
  return (
    <main className="live-room grid min-h-dvh place-content-center justify-items-center gap-4 p-6 text-center">
      <span className="grid size-24 place-items-center rounded-full bg-(--stage) text-(--stage-ink)">{Icon ? <Icon className="size-11" aria-hidden /> : <Spinner className="size-11" />}</span>
      <div role={isAlert ? 'alert' : 'status'} className="max-w-md">
        <h1 className="text-2xl font-semibold text-title">{title}</h1>
        {detail && <p className="mt-2 text-muted">{detail}</p>}
      </div>
      {children && <div className="flex flex-wrap justify-center gap-3">{children}</div>}
    </main>
  )
}

interface WaitingProps {
  circleId: string
  session: Schema<'Session'> | undefined
  isStaff: boolean
  isLoading: boolean
  error: unknown
  onRetry: () => void
  onEnter: () => void
}

/** Before entering. The press that enters also lets the browser play the sound. */
export function Waiting({ circleId, session, isStaff, isLoading, error, onRetry, onEnter }: WaitingProps) {
  const { t } = useLocale()
  const back = <LinkButton variant="outlined" to={sessionsPath(circleId)}>{t('رجوع', 'Go back')}</LinkButton>
  if (isLoading) return <StatePage title={t('جارٍ تحميل الجلسة...', 'Loading the session...')} />
  if (error) return <main className="grid min-h-dvh place-content-center p-6"><LoadError error={error} title={t('تعذر تحميل الجلسات', 'Could not load sessions')} onRetry={onRetry} />{back}</main>
  if (!session) return <StatePage icon={CircleAlert} title={t('هذه الجلسة غير موجودة', 'This session was not found')} detail={t('ربما انتهت منذ مدة، أو أن الرابط غير صحيح.', 'It may have ended a while ago, or the link may be wrong.')}>{back}</StatePage>
  const microphoneOff = t('تدخل وميكروفونك مغلق حتى تفتحه.', 'You enter with your microphone off until you turn it on.')
  if (session.status === 'active') {
    return (
      <StatePage icon={Radio} title={t('الجلسة مباشرة الآن', 'The session is live')} detail={microphoneOff}>
        <Button icon={AudioLines} onClick={onEnter}>{t('انضمام', 'Join')}</Button>
        {back}
      </StatePage>
    )
  }
  if (session.status !== 'scheduled') return <StatePage icon={CircleAlert} title={t('حالة الجلسة: غير معروف', 'Session status: Unknown')} detail={t('أعد تحميل الصفحة.', 'Reload the page.')}>{back}</StatePage>
  const title = t('لم تبدأ الجلسة بعد', 'The session has not started')
  if (!isStaff) return <StatePage icon={CalendarClock} title={title} detail={t('يمكنك الدخول عندما يبدأ المعلم الجلسة.', 'You can enter when the teacher starts it.')}>{back}</StatePage>
  return (
    <StatePage icon={CalendarClock} title={title} detail={microphoneOff}>
      <Button icon={AudioLines} onClick={onEnter}>{t('بدء الجلسة', 'Start session')}</Button>
      {back}
    </StatePage>
  )
}

const slowAfter = 5_000
const verySlowAfter = 15_000

export function Entering({ onBack }: { onBack: () => void }) {
  const { t } = useLocale()
  const [stage, setStage] = useState<'usual' | 'slow' | 'verySlow'>('usual')
  useEffect(() => {
    const timers = [setTimeout(() => setStage('slow'), slowAfter), setTimeout(() => setStage('verySlow'), verySlowAfter)]
    return () => timers.forEach(clearTimeout)
  }, [])
  const title = {
    usual: t('جارٍ دخول الحلقة...', 'Entering the circle...'),
    slow: t('يستغرق الدخول وقتًا أطول من المعتاد...', 'Entering is taking longer than usual...'),
    verySlow: t('ما زلنا نحاول. يمكنك الانتظار أو الرجوع.', 'Still trying. You can wait or go back.'),
  }[stage]
  return <StatePage title={title} detail={t('ميكروفونك مغلق.', 'Your microphone is off.')}>{stage === 'verySlow' && <Button variant="outlined" onClick={onBack}>{t('رجوع', 'Go back')}</Button>}</StatePage>
}

type Problem = NonNullable<LiveView['problem']>
const problems: Record<Problem, { icon: LucideIcon; title: Text; detail: Text; canRetry: boolean }> = {
  lost: { icon: WifiOff, title: ['تعذر الاتصال', 'Connection was interrupted'], detail: ['تحقق من الإنترنت ثم حاول مرة أخرى.', 'Check your internet, then try again.'], canRetry: true },
  timedOut: { icon: CircleAlert, title: ['حدث خطأ', 'Something went wrong'], detail: ['حاول مرة أخرى بعد قليل.', 'Try again in a moment.'], canRetry: true },
  elsewhere: { icon: Radio, title: ['الجلسة مفتوحة في مكان آخر', 'The session is open somewhere else'], detail: ['دخلت الجلسة من نافذة أو جهاز آخر، فتوقف الصوت هنا.', 'You entered it from another tab or device, so the sound stopped here.'], canRetry: true },
  locked: { icon: Lock, title: ['الجلسة مقفلة', 'The session is locked'], detail: ['المعلم أقفل الدخول الآن. حاول مرة أخرى بعد قليل.', 'The teacher closed entry for now. Try again in a moment.'], canRetry: true },
  full: { icon: CircleAlert, title: ['لا يمكنك دخول الجلسة الآن', 'You cannot enter the session now'], detail: ['قد يكون عدد الحاضرين قد اكتمل. حاول مرة أخرى بعد قليل.', 'It may be full. Try again in a moment.'], canRetry: true },
  tooEarly: { icon: CalendarClock, title: ['لم يحن موعد هذه الجلسة بعد', 'This session has not reached its start time yet'], detail: ['ابدأها عند وقتها.', 'Start it when it is due.'], canRetry: false },
  removed: { icon: UserX, title: ['تمت إزالتك من الجلسة', 'You were removed from the session'], detail: ['تواصل مع معلم الحلقة لمعرفة السبب.', 'Contact the circle teacher to ask why.'], canRetry: false },
  refused: { icon: CircleAlert, title: ['انتهت صلاحية الوصول إلى الجلسة', 'Session access has ended'], detail: ['إعادة المحاولة غير متاحة. يمكنك مغادرة الجلسة.', 'Retry is unavailable. Leave the session.'], canRetry: false },
}

export function EntryProblem({ problem, onRetry, onLeave }: { problem: LiveView['problem']; onRetry: () => void; onLeave: () => void }) {
  const { t, pick } = useLocale()
  const { icon, title, detail, canRetry } = problems[problem ?? 'timedOut']
  return (
    <StatePage icon={icon} title={pick(title)} detail={pick(detail)} isAlert>
      {canRetry && <Button onClick={onRetry}>{problem === 'elsewhere' ? t('المتابعة هنا', 'Continue here') : t('إعادة المحاولة', 'Retry')}</Button>}
      <Button variant="outlined" onClick={onLeave}>{problem === 'removed' || problem === 'refused' ? t('مغادرة', 'Leave') : t('رجوع', 'Go back')}</Button>
    </StatePage>
  )
}

export function Ended({ circleId, sessionId, isStaff }: { circleId: string; sessionId: string; isStaff: boolean }) {
  const { t } = useLocale()
  return (
    <StatePage icon={CircleCheck} title={t('انتهت الجلسة', 'Session ended')} detail={isStaff ? t('يمكنك الآن مراجعة الحضور وتصحيحه.', 'You can now review and correct attendance.') : null}>
      <LinkButton to={summaryPath(circleId, sessionId, isStaff)}>{isStaff ? t('ملخص الجلسة', 'Session summary') : t('مراجعة الحضور', 'Review attendance')}</LinkButton>
      <LinkButton variant="outlined" to={sessionsPath(circleId)}>{t('رجوع', 'Go back')}</LinkButton>
    </StatePage>
  )
}

/** One person is in one room at a time. */
export function OtherRoomOpen({ view, circleId, sessionId }: { view: LiveView; circleId: string; sessionId: string }) {
  const { t } = useLocale()
  return (
    <StatePage icon={Radio} title={t('أنت في جلسة أخرى الآن', 'You are in another session now')} detail={t('غادرها أولًا لتدخل هذه الجلسة.', 'Leave it first to enter this one.')}>
      <LinkButton to={roomPath(circleId, sessionId)}>{t('العودة إليها', 'Return to it')}</LinkButton>
      <LeaveButton className="min-h-12 rounded-lg border border-outline px-5 font-semibold hover:bg-soft disabled:opacity-60">{view.isDeparting ? t('لحظة من فضلك...', 'One moment...') : t('مغادرتها', 'Leave it')}</LeaveButton>
    </StatePage>
  )
}
