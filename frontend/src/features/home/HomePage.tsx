import { WifiOff } from 'lucide-react'
import { useUser } from '@/auth/store'
import { dayMonth, weekday } from '@/lib/dates'
import { Button, cx } from '@/ui'
import { useIsNarrow } from './CardGrid'
import { JourneyCard } from './cards/JourneyCard'
import { NewsCard } from './cards/NewsCard'
import { StartOptions } from './cards/StartOptions'
import { Circles } from './Circles'
import { KeepFocus } from './KeepFocus'
import { Learning } from './Learning'
import { serverTime, useHome, type Home } from './queries'
import { useSide, type Side } from './side'
import { useHomeTexts } from './useHomeTexts'

/** What is coming, what waits for the person, how they are doing, and what is new. Every card opens the page with the details. */
export function HomePage() {
  const { t, language, zone, name } = useHomeTexts()
  const user = useUser()
  const { data: home, isError, refetch } = useHome()
  const { side, hasBoth, choose } = useSide(home)
  const ownName = user.display_name?.trim()
  const now = home && serverTime(home)
  return (
    <KeepFocus className="flex flex-col gap-2 leading-normal sm:gap-4">
      <header className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
        <div className="min-w-0">
          <h1 className="text-xl leading-snug font-bold break-words text-title sm:text-[1.75rem]">{ownName ? t(`أهلاً، ${name(ownName)}`, `Hello, ${name(ownName)}`) : t('أهلاً بك', 'Welcome')}</h1>
          <p className="min-h-5 text-sm text-muted max-sm:hidden">{now && t(`${weekday(new Date(now), language, zone)} ${dayMonth(new Date(now), language, zone)}`, `${weekday(new Date(now), language, zone)}, ${dayMonth(new Date(now), language, zone)}`)}</p>
        </div>
        {home && hasBoth && side && <SideSwitch side={side} home={home} onChoose={choose} />}
      </header>
      {home && isError && <p role="status" className="text-sm text-muted">{t('قد لا تكون هذه البيانات محدّثة', 'This may be out of date')}</p>}
      {home ? <HomeContent home={home} side={side} /> : isError ? <LoadFailed onRetry={() => void refetch()} /> : <Skeleton />}
    </KeepFocus>
  )
}

function HomeContent({ home, side }: { home: Home; side: Side | null }) {
  const isNarrow = useIsNarrow()
  const readNow = () => serverTime(home)
  const now = readNow()
  const news = home.news.length > 0 && <NewsCard news={home.news} now={now} />
  if (side === 'learning' && home.learning) return <Learning side={home.learning} now={now} readNow={readNow} isNarrow={isNarrow} news={news} />
  if (side === 'circles' && home.circles) return <Circles side={home.circles} readNow={readNow} isNarrow={isNarrow} news={news} />
  return home.start && <><StartOptions start={home.start} /><JourneyCard juz={home.start.journey.juz} />{news}</>
}

/** Both sides are already here, so switching loads nothing. */
function SideSwitch({ side, home, onChoose }: { side: Side; home: Home; onChoose: (side: Side) => void }) {
  const { t } = useHomeTexts()
  const sides = [['learning', t('حفظي', 'My learning')], ['circles', t('حلقاتي', 'My circles')]] as const
  return (
    <div role="group" aria-label={t('عرض الرئيسية', 'Home view')} className="flex flex-wrap gap-1 rounded-[0.875rem] bg-line/50 p-1 max-sm:w-full">
      {sides.map(([value, label]) => (
        <button key={value} type="button" aria-pressed={value === side} onClick={() => onChoose(value)} className={cx('flex min-h-12 items-center justify-center gap-2 rounded-[0.625rem] px-4 font-bold max-sm:flex-1', value === side ? 'bg-surface text-primary shadow-sm' : 'hover:bg-surface/60')}>
          {label}{' '}
          {value !== side && home[value]?.session?.state === 'live' && <span className="rounded-lg bg-room px-2 text-sm text-on-room">{t('الآن', 'Now')}</span>}
        </button>
      ))}
    </div>
  )
}

function LoadFailed({ onRetry }: { onRetry: () => void }) {
  const { t } = useHomeTexts()
  return (
    <section role="alert" className="flex min-h-75 flex-col items-center justify-center gap-2 rounded-[1.125rem] border border-line bg-surface p-4 text-center">
      <WifiOff className="size-5" aria-hidden />
      <h2 className="text-xl font-bold">{t('تعذّر تحميل الرئيسية', 'Home could not load')}</h2>
      <p className="text-sm text-muted">{t('تحقق من الاتصال، ثم حاول مرة أخرى.', 'Check your connection, then try again.')}</p>
      <Button onClick={onRetry} className="mt-2">{t('إعادة المحاولة', 'Try again')}</Button>
    </section>
  )
}

/** The shapes of the loaded page, so that nothing jumps when the data arrives. */
function Skeleton() {
  const { t } = useHomeTexts()
  const block = 'animate-pulse bg-line/50'
  return (
    <>
      <p role="status" className="sr-only">{t('جارٍ التحميل', 'Loading')}</p>
      <div className={cx(block, 'h-60 rounded-3xl sm:h-33')} />
      <div className="grid grid-cols-2 gap-2 sm:gap-4 xl:grid-cols-12">
        {['col-span-2 h-29 xl:col-span-5', 'h-36 xl:col-span-4', 'h-36 xl:col-span-3', 'max-sm:hidden xl:col-span-8', 'max-sm:hidden xl:col-span-4'].map((shape) => <div key={shape} className={cx(block, 'rounded-[1.125rem] sm:h-55', shape)} />)}
      </div>
    </>
  )
}
