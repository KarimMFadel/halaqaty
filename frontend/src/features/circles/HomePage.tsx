import { queryOptions, useQueries, useQuery, useQueryClient } from '@tanstack/react-query'
import { ChartNoAxesColumn, Link2, Search } from 'lucide-react'
import { Link } from 'react-router'
import { api, unwrap } from '@/api/client'
import { useUser } from '@/auth/store'
import { useLocale } from '@/i18n/locale'
import { localDate } from '@/lib/dates'
import { sessionTitle } from '@/lib/sessionTitle'
import { useDateTexts, useViewerTimeZone } from '@/lib/useDateTexts'
import { LinkButton, LoadError, Loading, SectionTitle } from '@/ui'
import { MyCircleCard } from './CircleCard'
import { Shortcut } from './CircleOverviewPage'
import { NoCircles } from './CirclesPage'
import { LiveSessionBanner } from './LiveSessionBanner'
import { monthAfter, nextSession, type CalendarItem } from './nextSession'
import { liveSessionQuery } from './queries'
import { myCirclesQuery } from './useCircle'
import { useReloadOnNotice } from './useReloadOnNotice'

const calendarMonth = async (month: string) => (await unwrap(api.GET('/calendar/me', { params: { query: { month } } }))).items

const nextSessionQuery = (timeZone: string) =>
  queryOptions({
    queryKey: ['calendar', 'next', timeZone],
    queryFn: async () => {
      const now = new Date()
      const month = localDate(now, timeZone).slice(0, 7)
      // On the last days of a month the next session is in the month after.
      return nextSession(await calendarMonth(month), now) ?? nextSession(await calendarMonth(monthAfter(month)), now)
    },
  })

export function HomePage() {
  const { t } = useLocale()
  const user = useUser()
  const queryClient = useQueryClient()
  const timeZone = useViewerTimeZone()
  const circles = useQuery(myCirclesQuery)
  const next = useQuery(nextSessionQuery(timeZone))
  const live = useQueries({ queries: (circles.data ?? []).map((circle) => liveSessionQuery(circle.id!)) })
  useReloadOnNotice(() => {
    void queryClient.invalidateQueries({ queryKey: ['circles'] })
    void queryClient.invalidateQueries({ queryKey: ['calendar'] })
    void queryClient.invalidateQueries({ predicate: ({ queryKey }) => queryKey[0] === 'circle' && queryKey[2] === 'sessions' })
  })
  const name = user.display_name?.trim()
  return (
    <>
      <header className="mb-6">
        <h1 className="text-2xl font-semibold text-title sm:text-3xl">{name ? t(`أهلاً، ${name}`, `Hello, ${name}`) : t('أهلاً بك', 'Welcome')}</h1>
        <p className="text-muted">{t('لنواصل رحلة الحفظ اليوم', 'Let’s continue your memorization journey today')}</p>
      </header>
      <div className="mb-8 flex flex-col gap-4 empty:hidden">
        {live.map(({ data: session }, index) => session && <LiveSessionBanner key={session.id} circleId={session.circle_id} sessionId={session.id} circleName={circles.data?.[index]?.name} />)}
        {next.error && (
          <LoadError
            error={next.error}
            title={next.data
              ? t('تعذّر تحديث التقويم. قد تكون الجلسة المعروضة غير محدثة.', 'Could not refresh the calendar. The session shown may be out of date.')
              : t('تعذّر تحميل التقويم. حاول مرة أخرى لمعرفة جلساتك القادمة.', 'Could not load the calendar. Retry to see your upcoming sessions.')}
            onRetry={() => void next.refetch()}
          />
        )}
        {next.data && <NextSessionCard item={next.data} />}
      </div>
      <div className="grid items-start gap-8 lg:grid-cols-[1fr_18rem]">
        <section>
          <SectionTitle action={<Link to="/circles" className="flex min-h-12 items-center font-semibold text-primary hover:underline">{t('عرض الكل', 'See all')}</Link>}>{t('حلقاتي', 'My circles')}</SectionTitle>
          {circles.isPending && <Loading label={t('جارٍ تحميل حلقاتك...', 'Loading your circles...')} />}
          {circles.error && <LoadError error={circles.error} title={t('تعذّر تحميل الحلقات', 'Could not load circles')} onRetry={() => void circles.refetch()} />}
          {circles.data?.length === 0 && <NoCircles />}
          <ul className="grid gap-4 sm:grid-cols-2">{circles.data?.map((circle) => <li key={circle.id}><MyCircleCard circle={circle} /></li>)}</ul>
        </section>
        <section className="order-first lg:order-none">
          <SectionTitle>{t('وصول سريع', 'Quick access')}</SectionTitle>
          <div className="grid gap-3 sm:grid-cols-3 lg:grid-cols-1">
            <Shortcut to="/circles?tab=discover" icon={Search} label={t('اكتشاف حلقة', 'Discover a circle')} />
            <Shortcut to="/circles/join" icon={Link2} label={t('رابط الدعوة', 'Invite link')} />
            <Shortcut to="/progress" icon={ChartNoAxesColumn} label={t('تقدمي', 'My progress')} />
          </div>
        </section>
      </div>
    </>
  )
}

function NextSessionCard({ item }: { item: CalendarItem }) {
  const { t, pick } = useLocale()
  const { dateTime } = useDateTexts()
  return (
    <section className="flex flex-wrap items-end justify-between gap-4 rounded-3xl bg-room p-6 text-on-room">
      <div className="min-w-0">
        <h2 className="font-semibold">{t('الجلسة القادمة', 'Next session')}</h2>
        <p className="text-2xl font-semibold break-words">{item.circle_name}</p>
        <p className="break-words">{pick(sessionTitle(item.title))}</p>
        <p>{dateTime(item.starts_at)}</p>
      </div>
      <LinkButton to="/calendar" className="bg-gold! text-on-gold!">{t('عرض التقويم', 'View calendar')}</LinkButton>
    </section>
  )
}
