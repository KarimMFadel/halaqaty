import { useInfiniteQuery, useQuery } from '@tanstack/react-query'
import type { ReactNode } from 'react'
import { Button, Card } from '@/ui'
import { surahStatusLabel, useProgressLabels } from './labels'
import { Panel, Section } from './parts'
import type { ProgressLinks, ProgressTab } from './ProgressTabs'
import { mapQuery, sessionsQuery, statisticsQuery, type Scope } from './queries'
import { countStatuses, StatusIcon } from './QuranMap'
import { RecitationRows } from './RecitationList'
import { periodNames, RateCards } from './Statistics'

const recentCount = 5

interface OverviewProps {
  scope: Scope
  links: ProgressLinks
  aside?: ReactNode
  endsWithAccess: boolean
  onOpenTab: (tab: ProgressTab) => void
}

/** The other parts at a glance: Surah statuses, this month's rates, and the latest recitations. */
export function Overview({ scope, links, aside, endsWithAccess, onOpenTab }: OverviewProps) {
  const { t } = useProgressLabels()
  const more = (tab: ProgressTab, label: string) => <Button variant="text" onClick={() => onOpenTab(tab)}>{label}</Button>
  return (
    <div className="grid items-start gap-5 lg:grid-cols-[minmax(0,1fr)_22rem]">
      {aside && <div className="flex flex-col gap-5 lg:order-2">{aside}</div>}
      <div className={`flex min-w-0 flex-col gap-5 ${aside ? '' : 'lg:col-span-2'}`}>
        <Panel title={t('سور القرآن', 'Surahs of the Quran')} action={more('map', t('عرض الخريطة', 'View the map'))}>
          <SurahCounts scope={scope} />
        </Panel>
        <MonthRates scope={scope} endsWithAccess={endsWithAccess} action={more('statistics', t('كل الإحصائيات', 'All statistics'))} />
        <section className="flex flex-col gap-2">
          <div className="flex items-center justify-between">
            <h2 className="text-lg font-semibold">{t('آخر التلاوات', 'Latest recitations')}</h2>
            {more('recitations', t('كل التلاوات', 'All recitations'))}
          </div>
          <LatestRecitations scope={scope} links={links} />
        </section>
      </div>
    </div>
  )
}

function SurahCounts({ scope }: { scope: Scope }) {
  const { pick } = useProgressLabels()
  return (
    <Section query={useQuery(mapQuery(scope))}>
      {({ surahs }) => (
        <dl className="grid grid-cols-2 gap-3 sm:grid-cols-5">
          {countStatuses(surahs).map(({ status, count }) => {
            const { icon, text } = surahStatusLabel(status)
            return (
              <div key={status} className="flex flex-col gap-1">
                <dt className="flex items-center gap-2 text-sm text-muted"><StatusIcon status={status} icon={icon} />{pick(text)}</dt>
                <dd className="text-2xl font-bold">{count}</dd>
              </div>
            )
          })}
        </dl>
      )}
    </Section>
  )
}

function MonthRates({ scope, endsWithAccess, action }: { scope: Scope; endsWithAccess: boolean; action: ReactNode }) {
  const labels = useProgressLabels()
  const query = useQuery(statisticsQuery(scope))
  return (
    <section className="flex flex-col gap-2">
      <div className="flex items-center justify-between">
        <h2 className="text-lg font-semibold">{query.data ? periodNames(labels, query.data.thisMonth.to_date, endsWithAccess).thisMonth : labels.t('هذا الشهر', 'This month')}</h2>
        {action}
      </div>
      <Section query={query}>{({ thisMonth }) => <RateCards totals={thisMonth.totals} />}</Section>
    </section>
  )
}

function LatestRecitations({ scope, links }: { scope: Scope; links: ProgressLinks }) {
  const { t } = useProgressLabels()
  return (
    <Section query={useInfiniteQuery(sessionsQuery(scope, true))}>
      {({ pages }) => {
        const latest = pages.flatMap((page) => page.data).flatMap((session) => session.recitations).slice(0, recentCount)
        return latest.length === 0
          ? <Card className="text-muted">{t('ستظهر التلاوات المكتملة هنا.', 'Completed recitations will appear here.')}</Card>
          : <RecitationRows recitations={latest} links={links} />
      }}
    </Section>
  )
}
