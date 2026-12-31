import { useLocale, type Language } from '@/i18n/locale'
import { arabicCounted } from '@/lib/arabicCount'
import { dayMonth, weekday } from '@/lib/dates'
import { useDateTexts } from '@/lib/useDateTexts'
import { cx } from '@/ui'
import type { CalendarItem } from './calendarItems'
import { asUtcNoon } from './localDates'
import { monthWeeks, weekOrder } from './monthWeeks'

/** Session names a day shows on a wide screen before the rest become a number. */
const shownPerDay = 2

export function sessionCount(count: number, language: Language) {
  if (language === 'en') return count === 1 ? '1 session' : `${count} sessions`
  if (count === 1) return 'جلسة واحدة'
  return count === 2 ? 'جلستان' : `${count} ${arabicCounted(count, { few: 'جلسات', many: 'جلسة', other: 'جلسة' })}`
}

interface MonthGridProps {
  month: string
  today: string
  days: Map<string, CalendarItem[]>
  selected: string | null
  onSelect: (day: string) => void
}

/** A month from Saturday to Friday. Days with sessions can be chosen; wide screens also name the sessions. */
export function MonthGrid({ month, today, days, selected, onSelect }: MonthGridProps) {
  const { language, t } = useLocale()
  const { time } = useDateTexts()
  // 3 January 2026 is a Saturday.
  const names = weekOrder.map((_, index) => {
    const day = asUtcNoon(`2026-01-0${3 + index}`)
    return { long: weekday(day, language, 'UTC'), short: language === 'ar' ? 'سحنثرخج'[index]! : weekday(day, language, 'UTC').slice(0, 2) }
  })
  const label = (day: string, count: number) =>
    [dayMonth(asUtcNoon(day), language, 'UTC'), day === today && t('اليوم', 'today'), sessionCount(count, language)].filter(Boolean).join(t('، ', ', '))
  return (
    <table className="w-full table-fixed border-separate border-spacing-1">
      <caption className="sr-only">{t('أيام الشهر', 'Days of the month')}</caption>
      <thead>
        <tr>
          {names.map(({ long, short }) => (
            <th key={long} scope="col" className="py-2 text-sm font-semibold text-muted">
              <abbr title={long} className="no-underline lg:hidden">{short}</abbr><span className="hidden lg:inline">{long}</span>
            </th>
          ))}
        </tr>
      </thead>
      <tbody>
        {monthWeeks(month).map((week, row) => (
          <tr key={row}>
            {week.map((day, column) => {
              if (!day) return <td key={column} />
              const items = days.get(day) ?? []
              return (
                <td key={column} aria-current={day === today ? 'date' : undefined} className="p-0 align-top">
                  {items.length === 0
                    ? <div className="flex min-h-12 flex-col items-center rounded-xl border border-transparent p-1 text-muted lg:min-h-24 lg:items-start lg:border-line/50 lg:p-2"><DayNumber day={day} isToday={day === today} /></div>
                    : (
                      <button
                        type="button"
                        aria-label={label(day, items.length)}
                        aria-pressed={day === selected}
                        onClick={() => onSelect(day)}
                        className={cx('flex min-h-12 w-full flex-col items-center rounded-xl border p-1 text-start lg:min-h-24 lg:items-stretch lg:gap-1 lg:p-2', day === selected ? 'border-primary bg-soft text-on-soft lg:bg-surface lg:ring-2 lg:ring-primary' : 'border-transparent hover:bg-soft lg:border-line lg:bg-surface')}
                      >
                        <DayNumber day={day} isToday={day === today} />
                        <span aria-hidden className="size-1.5 rounded-full bg-primary lg:hidden" />
                        <span aria-hidden className="hidden flex-col gap-1 text-xs lg:flex">
                          {items.slice(0, shownPerDay).map((item) => (
                            <span key={item.occurrence_key} className={cx('rounded-md border-s-3 border-primary bg-soft px-1.5 py-0.5 text-on-soft', item.state === 'cancelled' && 'line-through opacity-70', item.state === 'active' && 'border-gold bg-gold text-on-gold')}>
                              <span className="block font-semibold">{time(item.starts_at)}</span><span className="block truncate">{item.circle_name}</span>
                            </span>
                          ))}
                          {items.length > shownPerDay && <span className="text-muted">+{items.length - shownPerDay}</span>}
                        </span>
                      </button>
                    )}
                </td>
              )
            })}
          </tr>
        ))}
      </tbody>
    </table>
  )
}

function DayNumber({ day, isToday }: { day: string; isToday: boolean }) {
  return <span className={cx('grid size-8 place-items-center rounded-full text-sm font-semibold', isToday && 'border-2 border-primary text-primary')}>{Number(day.slice(8))}</span>
}
