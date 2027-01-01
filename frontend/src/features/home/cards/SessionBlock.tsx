import { FileClock, Flag } from 'lucide-react'
import { useEffect, useReducer, type ReactNode } from 'react'
import { Link } from 'react-router'
import type { Schema } from '@/api/client'
import { inPartOrder, type AssignmentPartName } from '@/features/progress/assignment'
import { myProgressPath } from '@/features/progress/paths'
import { roomPath } from '@/features/sessions/paths'
import type { Text } from '@/i18n/locale'
import { weekday, localDate } from '@/lib/dates'
import { cx } from '@/ui'
import { countedParts } from '../counts'
import { useHomeTexts, type HomeTexts } from '../useHomeTexts'

type Session = Schema<'HomeSession'>

const minute = 60_000
const hour = 60 * minute
const day = 24 * hour

/** The one gold button of Home, or its quiet form when something else is more important. */
export const roomButton = (isGold: boolean) =>
  cx('inline-flex min-h-12 items-center justify-center rounded-xl px-5 py-2 text-center font-bold transition-colors max-sm:w-full max-sm:px-0',
    isGold ? 'bg-accent text-on-accent hover:bg-accent-soft hover:text-on-accent' : 'border border-on-room hover:bg-room')

/** The current time of the server, renewed each time a whole minute before `target` is over. */
function useMinutesTo(target: string | undefined, readNow: () => number) {
  const [, renew] = useReducer((count: number) => count + 1, 0)
  const now = readNow()
  const left = target ? Date.parse(target) - now : 0
  useEffect(() => {
    if (left <= 0) return
    const timer = window.setTimeout(renew, (left % minute) + 1)
    return () => window.clearTimeout(timer)
  }, [left])
  return { now, left }
}

interface SessionBlockProps {
  session: Session | undefined
  sessionDays: string[]
  readNow: () => number
  isStaff: boolean
  isNarrow: boolean
  /** What the session is waiting for. While it is live only a wide screen has room for that, and nothing to press. It leaves the gold to the button of the session when that has one. */
  preparation?: (state: { isLive: boolean; isDue: boolean; hasGold: boolean; isCircleNamed: boolean }) => ReactNode
}

/** The next session of one side: how long is left, or that it is time, or that it is live. */
export function SessionBlock({ session: given, sessionDays, readNow, isStaff, isNarrow, preparation }: SessionBlockProps) {
  const { t, name, sessionTime } = useHomeTexts()
  // Nothing true can be said about a state from a newer server, not even that no session is planned.
  const isUnknown = given !== undefined && !['upcoming', 'due', 'live'].includes(given.state)
  const session = isUnknown ? undefined : given
  const { now, left } = useMinutesTo(session?.state === 'upcoming' ? session.starts_at : undefined, readNow)
  const isLive = session?.state === 'live'
  // The next answer says so too, but it may not arrive.
  const isDue = session?.state === 'due' || (session?.state === 'upcoming' && left <= 0)
  const opensCalendar = isDue && isStaff
  const hasExcuse = !isLive && (session?.excuse_status === 'pending' || session?.excuse_status === 'approved')
  return (
    <section aria-label={t('الجلسة القادمة', 'Next session')} className="grid grid-cols-[minmax(0,1fr)] gap-x-6 gap-y-1 rounded-3xl bg-room px-[min(1rem,4vw)] py-4 text-on-room sm:grid-cols-[auto_minmax(0,1fr)] sm:items-center sm:gap-y-4 sm:px-6 xl:grid-cols-[auto_minmax(0,1fr)_minmax(0,1.6fr)] xl:gap-x-5 [&_:focus-visible]:outline-accent">
      {!isUnknown && <Countdown session={session} isDue={isDue} left={left} />}
      <div className={cx('flex min-w-0 flex-col items-start gap-2', isUnknown && 'sm:col-span-2')}>
        {session && <h2 className="font-bold break-words sm:text-xl">{name(session.circle_name)}{!isLive && `${t('، ', ' · ')}${sessionTime(session.starts_at, now)}`}</h2>}
        {hasExcuse && (
          <p className="flex items-center gap-2">
            <FileClock className="size-5 shrink-0" aria-hidden />
            {session.excuse_status === 'pending' ? t('عذرك بانتظار الرد', 'Your excuse awaits an answer') : t('قُبل عذرك عن هذه الجلسة', 'Your excuse for this session was accepted')}
          </p>
        )}
        {isLive && session.session_id && <Link to={roomPath(session.circle_id, session.session_id)} className={roomButton(true)}>{t('انضمام', 'Join')}</Link>}
        {opensCalendar && <Link to="/calendar" className={roomButton(true)}>{t('افتح التقويم', 'Open calendar')}</Link>}
        {!isLive && (!isNarrow || isUnknown) && <SevenDays marked={sessionDays} now={now} />}
      </div>
      {!(isLive && isNarrow) && preparation?.({ isLive, isDue, hasGold: opensCalendar || session?.excuse_status === 'approved', isCircleNamed: session !== undefined })}
    </section>
  )
}

function Countdown({ session, isDue, left }: { session: Session | undefined; isDue: boolean; left: number }) {
  const { t, language } = useHomeTexts()
  const parts = (): { before?: string; main: string; after?: string } => {
    if (!session) return { main: t('لا جلسة مقررة', 'No session is planned') }
    if (session.state === 'live') return { main: t('الآن', 'Now'), after: t('الجلسة مباشرة', 'Session is live') }
    if (isDue) return { main: t('حان الموعد', 'It is time'), after: t('ولم تبدأ الجلسة بعد', 'The session has not started yet') }
    const before = t('بعد', 'In')
    if (left < minute) return { before, main: t('أقل من دقيقة', 'less than a minute') }
    const [word, size] = left >= 2 * day ? (['day', day] as const) : left >= hour ? (['hour', hour] as const) : (['minute', minute] as const)
    const { digits, noun } = countedParts(word, Math.floor(left / size), language)
    return digits ? { before, main: digits, after: noun } : { before, main: noun }
  }
  const { before, main, after } = parts()
  const isNumber = /^\d+$/.test(main)
  return (
    <p className="flex min-w-0 flex-wrap items-baseline gap-x-2 sm:max-w-48 sm:min-w-36 sm:flex-col sm:items-center sm:border-e sm:border-on-room/30 sm:pe-6 sm:text-center">
      {before && <span>{before}</span>}
      <strong className={cx('leading-tight', isNumber ? 'text-4xl sm:text-[3.5rem] sm:leading-none' : 'text-2xl sm:py-2 sm:text-3xl')}>{main}</strong>
      {after && <span>{after}</span>}
    </p>
  )
}

/** The seven days from today, as one link to Calendar. The days are dates, so they have no time zone. */
function SevenDays({ marked, now }: { marked: string[]; now: number }) {
  const { t, language, zone } = useHomeTexts()
  const today = Date.parse(localDate(new Date(now), zone))
  const names = marked.map((date) => weekday(date, language, 'UTC')).join(t('، ', ', '))
  const label = names ? t(`التقويم. أيام الجلسات في 7 أيام: ${names}`, `Calendar. Days with sessions in 7 days: ${names}`) : t('التقويم. لا جلسات في 7 أيام', 'Calendar. No sessions in 7 days')
  return (
    <Link to="/calendar" aria-label={label} className="flex min-h-12 w-full gap-1 rounded-xl text-center text-xs">
      {Array.from({ length: 7 }, (_, index) => {
        const date = new Date(today + index * day)
        const iso = date.toISOString().slice(0, 10)
        return (
          <span key={iso} className={cx('flex min-w-0 flex-1 flex-col justify-center rounded-[10px] py-1 sm:max-w-11', marked.includes(iso) ? 'bg-accent text-on-accent' : 'bg-on-room/10')}>
            {language === 'ar' ? weekday(date, language, 'UTC').replace(/^ال/, '') : weekday(date, language, 'UTC').slice(0, 3)}
            <b className="text-sm leading-tight">{date.getUTCDate()}</b>
          </span>
        )
      })}
    </Link>
  )
}

/** The panel inside the block that says what to do before the session. */
export function Preparation({ title, children, action }: { title?: ReactNode; children?: ReactNode; action?: ReactNode }) {
  return (
    <div className="grid min-w-0 grid-cols-[minmax(0,1fr)] items-center gap-x-4 gap-y-2 rounded-2xl bg-room-panel px-[min(1rem,10vw-0.875rem)] py-3 sm:col-span-2 sm:grid-cols-[minmax(0,1fr)_auto] xl:col-span-1">
      <div className="flex min-w-0 flex-col gap-1 break-words">
        {title && <p className="font-bold sm:text-lg sm:leading-snug">{title}</p>}
        {children}
      </div>
      {action}
    </div>
  )
}

const partNames: Record<AssignmentPartName, Text> = {
  new_memorization: ['حفظ جديد', 'new'],
  revision: ['مراجعة قريبة', 'near revision'],
  old_revision: ['مراجعة بعيدة', 'far revision'],
}

function partText({ part, range, rest }: Schema<'AssignmentPart'>, texts: HomeTexts) {
  const left = rest ? texts.t(`بقي ${texts.range(rest)}`, `${texts.range(rest)} left`) : texts.range(range)
  return `${left}${texts.t(' ', ', ')}${texts.pick(partNames[part])}`
}

/** What the student prepares. Without a planned session the circle is named, because the block names none. */
export function AssignmentPreparation({ assignment, isCircleNamed, isLive, isDue, hasGold }: { assignment: Schema<'HomeAssignment'> | undefined; isCircleNamed: boolean; isLive: boolean; isDue: boolean; hasGold: boolean }) {
  const texts = useHomeTexts()
  const { t } = texts
  if (!assignment) {
    return <Preparation title={t('لم يُحدّد واجب بعد', 'No assignment yet')}><p>{t('يظهر هنا عندما يحدده معلمك', 'It appears here when your teacher sets it')}</p></Preparation>
  }
  const [first, ...others] = inPartOrder(assignment.parts)
  const completes = assignment.completes_surah_id
  return (
    <Preparation title={first && partText(first, texts)} action={!isLive && !isDue && <Link to={myProgressPath()} className={roomButton(!hasGold)}>{t('افتح الواجب', 'Open assignment')}</Link>}>
      {others.map((part) => <p key={part.part}>{t('و', 'and ')}{partText(part, texts)}</p>)}
      {completes !== undefined && (
        <p className="flex flex-wrap items-center gap-x-2 font-bold text-accent-soft">
          <Flag className="size-5 shrink-0" aria-hidden /><span className="min-w-0 flex-[1_1_7rem]">{t(`بها تكتمل تلاوتك لسورة ${texts.surahOf(completes)}`, `This completes Surah ${texts.surahOf(completes)}`)}</span>
        </p>
      )}
      {!isCircleNamed && <p className="text-sm">{texts.name(assignment.circle_name)}</p>}
    </Preparation>
  )
}
