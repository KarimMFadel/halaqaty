import { useQuery } from '@tanstack/react-query'
import { useSearchParams } from 'react-router'
import type { Schema } from '@/api/client'
import { Card } from '@/ui'
import { attendanceLabel, useProgressLabels, type ProgressLabels } from './labels'
import { CoverageBar, Panel, Section, Segments } from './parts'
import { statisticsQuery, type Scope } from './queries'
import { WeeklyAyahs } from './WeeklyAyahs'

type Totals = Schema<'StatsTotals'>

/** Former staff see periods that end in the past, so those are named by what they were. */
export const periodNames = ({ t, month }: ProgressLabels, lastDay: string, endsWithAccess: boolean) =>
  endsWithAccess
    ? { lastWeek: t('آخر أسبوع كامل', 'Last full week'), thisMonth: month(lastDay) }
    : { lastWeek: t('الأسبوع الماضي', 'Last week'), thisMonth: t('هذا الشهر', 'This month') }

/** Rates, attendance counts and recited Ayahs of last week or this month, over the latest weeks. */
export function Statistics({ scope, endsWithAccess }: { scope: Scope; endsWithAccess: boolean }) {
  const labels = useProgressLabels()
  const { t } = labels
  const [search, setSearch] = useSearchParams()
  const period = search.get('period') === 'week' ? 'lastWeek' : 'thisMonth'
  return (
    <Section query={useQuery(statisticsQuery(scope))}>
      {(periods) => {
        const names = periodNames(labels, periods.thisMonth.to_date, endsWithAccess)
        const shown = periods[period]
        return (
          <>
            <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
              <Segments
                name={t('الفترة', 'Period')}
                options={[['lastWeek', names.lastWeek], ['thisMonth', names.thisMonth]]}
                selected={period}
                onSelect={(chosen) => setSearch((params) => { params.set('period', chosen === 'lastWeek' ? 'week' : 'month'); return params }, { replace: true, preventScrollReset: true })}
              />
              <p className="text-sm text-muted">{labels.dayRange(shown.from_date, shown.to_date)}</p>
            </div>
            <RateCards totals={shown.totals} />
            <div className="grid gap-4 lg:grid-cols-2">
              <AttendanceCounts totals={shown.totals} />
              <Panel title={t('الآيات المسموعة', 'Recited Ayahs')}>
                <Figures figures={[[names.lastWeek, periods.lastWeek.totals.recited_ayahs], [names.thisMonth, periods.thisMonth.totals.recited_ayahs]]} />
                <p className="text-sm text-muted">{t('تشمل التكرار، وليست التغطية.', 'Includes repeats; not coverage.')}</p>
              </Panel>
            </div>
            <WeeklyAyahs buckets={periods.recent.buckets} />
          </>
        )
      }}
    </Section>
  )
}

export function RateCards({ totals }: { totals: Totals }) {
  const { t } = useProgressLabels()
  return (
    <div className="grid gap-4 sm:grid-cols-2">
      <RateCard name={t('نسبة الحضور', 'Attendance rate')} rate={totals.attendance} />
      <RateCard name={t('نسبة التسميع', 'Practice rate')} rate={totals.practice} />
    </div>
  )
}

function RateCard({ name, rate }: { name: string; rate: Schema<'Rate'> }) {
  const labels = useProgressLabels()
  return (
    <Card className="flex flex-col gap-1 p-5">
      <p className="text-sm text-muted">{name}</p>
      <p className={rate.percent === null ? 'text-xl text-muted' : 'text-3xl font-bold'}>{labels.rate(rate)}</p>
      <p className="text-sm text-muted">{labels.rateSessions(rate)}</p>
      {rate.percent !== null && <CoverageBar percent={rate.percent} className="mt-1" />}
    </Card>
  )
}

function AttendanceCounts({ totals: { attendance_counts: counts } }: { totals: Totals }) {
  const { t, pick } = useProgressLabels()
  const notInRate = counts.excused_without_recitation
  const figures = [
    ['present', counts.present],
    ['late', counts.late],
    ['excused', counts.excused_with_recitation + notInRate],
    ['absent', counts.absent],
  ] as const
  return (
    <Panel title={t('الحضور', 'Attendance')}>
      <Figures figures={figures.map(([status, count]) => [pick(attendanceLabel(status).text), count])} />
      {notInRate > 0 && <p className="text-sm text-muted">{t(`بعذر دون تلاوة، خارج النسبة: ${notInRate}`, `Excused, not in the rate: ${notInRate}`)}</p>}
    </Panel>
  )
}

function Figures({ figures }: { figures: (readonly [name: string, count: number])[] }) {
  return (
    <dl className="flex gap-4">
      {figures.map(([name, count]) => (
        <div key={name} className="flex flex-1 flex-col-reverse justify-end">
          <dt className="text-sm text-muted">{name}</dt>
          <dd className="text-2xl font-bold">{count}</dd>
        </div>
      ))}
    </dl>
  )
}
