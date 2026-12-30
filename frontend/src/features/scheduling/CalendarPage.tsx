import { useQuery } from '@tanstack/react-query'
import { CalendarDays, ChevronLeft, ChevronRight } from 'lucide-react'
import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router'
import { useLocale } from '@/i18n/locale'
import { dayMonth } from '@/lib/dates'
import { useViewerTimeZone } from '@/lib/useDateTexts'
import { Button, Card, EmptyState, IconButton, LinkButton, Loading, LoadError, PageHeader, SectionTitle } from '@/ui'
import { itemsByDay, nextStartChange, type CalendarItem } from './calendarItems'
import { asUtcNoon } from './localDates'
import { MonthGrid } from './MonthGrid'
import { addMonths } from './monthWeeks'
import { OverlapList } from './overlaps'
import { calendarQuery } from './queries'
import { todayIn } from './schedulePlan'
import { SessionCard } from './SessionCard'

/** Every session of the person's circles, one month at a time. The month and the day live in the address. */
export function CalendarPage() {
  const { t, language } = useLocale()
  const zone = useViewerTimeZone()
  const [params, setParams] = useSearchParams()
  const today = todayIn(zone)
  const asked = params.get('month')
  const month = asked && /^[1-9]\d{3}-(0[1-9]|1[0-2])$/.test(asked) ? asked : today.slice(0, 7)
  const query = useQuery({ ...calendarQuery(month), staleTime: 0 })
  const items = query.data?.items
  const days = itemsByDay(items ?? [], month, zone)
  const askedDay = params.get('day')
  const selected = askedDay && days.has(askedDay) ? askedDay : null
  const now = useStartClock(items)

  const showMonth = (next: string) => setParams({ month: next }, { replace: true })
  const showDay = (day: string | null) => setParams({ month, ...(day && day !== selected && { day }) }, { replace: true })
  const title = new Intl.DateTimeFormat(language === 'ar' ? 'ar-EG-u-nu-latn' : 'en-US', { month: 'long', year: 'numeric', timeZone: 'UTC' }).format(new Date(`${month}-01T12:00:00Z`))
  const shown = selected ? days.get(selected)! : [...days.values()].flat()

  return (
    <>
      <PageHeader
        title={t('التقويم', 'Calendar')}
        actions={
          <div className="flex items-center gap-1">
            {month !== today.slice(0, 7) && <Button variant="text" className="whitespace-nowrap" onClick={() => setParams({}, { replace: true })}>{t('الشهر الحالي', 'This month')}</Button>}
            <IconButton icon={PreviousIcon} label={t('الشهر السابق', 'Previous month')} onClick={() => showMonth(addMonths(month, -1))} />
            <h2 aria-live="polite" className="min-w-36 text-center text-lg font-semibold">{title}</h2>
            <IconButton icon={NextIcon} label={t('الشهر التالي', 'Next month')} onClick={() => showMonth(addMonths(month, 1))} />
          </div>
        }
      />
      <div className="grid gap-6 xl:grid-cols-[minmax(0,1fr)_22rem]">
        <Card className="h-fit p-2 lg:p-4">
          <MonthGrid month={month} today={today} days={days} selected={selected} onSelect={showDay} />
        </Card>
        <section aria-label={t('الجلسات', 'Sessions')} className="flex min-w-0 flex-col gap-3">
          {query.isError && (
            <LoadError
              error={query.error}
              title={items ? t('تعذر تحديث التقويم — تظهر آخر البيانات المحمّلة', 'Could not refresh — showing last loaded data') : undefined}
              onRetry={() => void query.refetch()}
            />
          )}
          {query.isPending && <Loading label={t('جارٍ تحميل التقويم...', 'Loading the calendar...')} />}
          {query.data && query.data.warnings.length > 0 && <OverlapList warnings={query.data.warnings} timeZone={zone} />}
          {selected && (
            <SectionTitle action={<Button variant="text" onClick={() => showDay(null)}>{t('عرض كل الشهر', 'Show whole month')}</Button>}>
              {t('جلسات', 'Sessions on')} {dayMonth(asUtcNoon(selected), language, 'UTC')}
            </SectionTitle>
          )}
          {shown.map((item) => <SessionCard key={item.occurrence_key} item={item} now={now} showDate={!selected} />)}
          {items && shown.length === 0 && (
            <EmptyState
              icon={CalendarDays}
              title={t('لا توجد جلسات هذا الشهر', 'No sessions this month')}
              hint={t('يضيف المعلم أو المشرف الجلسات من صفحة الحلقة، ثم «المواعيد».', 'A teacher or supervisor adds sessions from the circle page, under Schedule.')}
              action={<LinkButton to="/circles" variant="outlined">{t('الذهاب إلى الحلقات', 'Go to circles')}</LinkButton>}
            />
          )}
        </section>
      </div>
    </>
  )
}

const PreviousIcon = () => <ChevronRight className="flip size-6" aria-hidden />
const NextIcon = () => <ChevronLeft className="flip size-6" aria-hidden />

/** The current time, read again whenever an occurrence starts or ends, and at least once a minute until then. */
function useStartClock(items: CalendarItem[] | undefined) {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const next = nextStartChange(items ?? [], now)
    if (next === null) return
    const timer = setTimeout(() => setNow(Date.now()), Math.min(Math.max(next - Date.now(), 0) + 50, 60_000))
    return () => clearTimeout(timer)
  }, [items, now])
  return now
}
