import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { CalendarClock, CalendarPlus, CalendarRange, CircleStop, Pencil, Plus, Repeat } from 'lucide-react'
import { useState } from 'react'
import { api, unwrap } from '@/api/client'
import { useCircle, useCircleRole } from '@/features/circles/useCircle'
import { unknownText, useLocale, type Language } from '@/i18n/locale'
import { arabicCounted } from '@/lib/arabicCount'
import { clockTime, dayMonth, fullDate, weekday } from '@/lib/dates'
import { sessionTitle } from '@/lib/sessionTitle'
import { timeZoneCity } from '@/lib/timeZones'
import { useRetryKey } from '@/lib/useRetryKey'
import { Badge, Button, Card, ConfirmDialog, EmptyState, IconButton, LinkButton, Loading, LoadError, SectionTitle } from '@/ui'
import { asUtcNoon } from './localDates'
import { weekOrder } from './monthWeeks'
import { OccurrenceDialog } from './OccurrenceDialog'
import { OneOffDialog } from './OneOffDialog'
import { scheduleErrorText } from './planErrors'
import { reloadPlans, schedulesQuery, useNextMeeting, type Schedule } from './queries'
import { ScheduleDialog } from './ScheduleDialog'
import { effectiveDate, repeatsInAKnownWay, todayIn } from './schedulePlan'
import { weekdayName } from './weekdays'

type ScheduleAction = 'edit' | 'occurrence' | 'stop'
type Open = { form: 'new' | 'oneOff' } | { form: ScheduleAction; schedule: Schedule }

/** The recurring times of a circle. Staff of an active circle change them; everyone else reads them. */
export function SchedulePage() {
  const { t } = useLocale()
  const circle = useCircle()
  const { isStaff } = useCircleRole()
  const query = useQuery(schedulesQuery(circle.id))
  const [open, setOpen] = useState<Open | null>(null)
  const canManage = isStaff && !circle.is_archived
  const close = () => setOpen(null)
  return (
    <>
      <SectionTitle action={<LinkButton to="/calendar" variant="text" icon={CalendarRange}>{t('التقويم', 'Calendar')}</LinkButton>}>{t('مواعيد الحلقة', 'Circle schedule')}</SectionTitle>
      {canManage && (
        <div className="mb-4 flex flex-wrap gap-2">
          <Button icon={Plus} onClick={() => setOpen({ form: 'new' })} disabled={!query.isSuccess}>{t('إضافة موعد', 'Add schedule')}</Button>
          <Button variant="outlined" icon={CalendarPlus} onClick={() => setOpen({ form: 'oneOff' })}>{t('جلسة لمرة واحدة', 'One-off session')}</Button>
        </div>
      )}
      {query.isPending && <Loading label={t('جارٍ تحميل مواعيد الحلقة...', 'Loading the circle schedule...')} />}
      {query.isError && (
        <LoadError
          error={query.error}
          title={query.data ? t('تعذر التحديث — يتم عرض آخر مواعيد محمّلة', 'Could not refresh — showing the last loaded schedule') : t('تعذر تحميل المواعيد', 'Could not load the schedule')}
          onRetry={() => void query.refetch()}
        />
      )}
      {query.data?.length === 0 && (
        <EmptyState
          icon={CalendarClock}
          title={t('لا توجد مواعيد بعد', 'No schedule entries yet')}
          hint={canManage ? t('أضف أول موعد متكرر لهذه الحلقة', 'Add the first recurring time for this circle') : t('لم يُنشر مواعيد بعد', 'The teachers have not published times yet')}
        />
      )}
      {query.data && query.data.length > 0 && (
        <ul className="grid gap-4 md:grid-cols-2">
          {query.data.map((schedule) => (
            <li key={schedule.id}>
              <ScheduleCard schedule={schedule} canManage={canManage && query.isSuccess} onOpen={(form) => setOpen({ form, schedule })} />
            </li>
          ))}
        </ul>
      )}
      {open?.form === 'oneOff' && <OneOffDialog circleId={circle.id} circleName={circle.name ?? ''} onClose={close} />}
      {open?.form === 'new' && <ScheduleDialog circleId={circle.id} onClose={close} />}
      {open?.form === 'edit' && <ScheduleDialog circleId={circle.id} editing={open.schedule} onClose={close} />}
      {open?.form === 'occurrence' && <OccurrenceDialog circleId={circle.id} schedule={open.schedule} onClose={close} />}
      {open?.form === 'stop' && <StopDialog circleId={circle.id} schedule={open.schedule} onClose={close} />}
    </>
  )
}

function ScheduleCard({ schedule, canManage, onOpen }: { schedule: Schedule; canManage: boolean; onOpen: (form: ScheduleAction) => void }) {
  const { t, pick, language } = useLocale()
  const { plan, stopped_from_local_date: stopped } = schedule
  const clock = (time: string) => clockTime(`2026-01-01T${time.slice(0, 5)}:00Z`, language, 'UTC')
  const date = (day: string) => fullDate(asUtcNoon(day), language, 'UTC')
  const next = useNextMeeting(schedule)
  return (
    <Card className="flex h-full flex-col gap-2">
      <div className="flex items-start gap-3">
        <span className="grid size-11 shrink-0 place-items-center rounded-xl bg-soft text-on-soft"><Repeat className="size-5" aria-hidden /></span>
        <div className="min-w-0 flex-1">
          <h3 className="font-semibold">{pick(sessionTitle(plan.title))}</h3>
          <p className="text-sm text-muted">{patternText(plan, language)}</p>
        </div>
      </div>
      {stopped && <div><Badge tone="warning">{t(`متوقف منذ ${date(stopped)}`, `Stopped from ${date(stopped)}`)}</Badge></div>}
      <p className="text-lg font-semibold">{clock(plan.local_start_time)}{'\u2060–\u2060'}{clock(plan.local_end_time)}</p>
      <p className="text-sm text-muted">{t(`بتوقيت ${timeZoneCity(plan.timezone, 'ar')}`, `${timeZoneCity(plan.timezone, 'en')} time`)}</p>
      {next && <p className="text-sm">{t('الموعد القادم', 'Next date')}: <span className="font-semibold">{weekday(asUtcNoon(next), language, 'UTC')}{t(' ', ', ')}{date(next)}</span></p>}
      {plan.end_local_date && <p className="text-sm text-muted">{t('تاريخ الانتهاء', 'End date')}: {date(plan.end_local_date)}</p>}
      {/* The server refuses every change to a stopped schedule. */}
      {canManage && !stopped && (
        <div className="mt-auto flex justify-end gap-1 border-t border-line pt-2">
          <Button variant="text" icon={CalendarClock} onClick={() => onOpen('occurrence')} className="me-auto">{t('تعديل جلسة واحدة', 'Edit one occurrence')}</Button>
          {repeatsInAKnownWay(plan) && <IconButton icon={Pencil} label={t('تعديل الموعد', 'Edit schedule')} onClick={() => onOpen('edit')} />}
          <IconButton icon={CircleStop} label={t('إيقاف الموعد', 'Stop schedule')} onClick={() => onOpen('stop')} />
        </div>
      )}
    </Card>
  )
}

/** More dates than this are counted, not listed, to keep the card short. */
const maxListedDates = 6

/** The days on which a plan repeats, in words. */
function patternText(plan: Schedule['plan'], language: Language): string {
  const t = (arabic: string, english: string) => (language === 'ar' ? arabic : english)
  if (!repeatsInAKnownWay(plan)) return t(...unknownText)
  if (plan.mode === 'weekday_pattern') {
    const names = weekOrder.filter((day) => plan.weekdays?.includes(day)).map((day) => weekdayName(day, language))
    return `${plan.week_cadence === 2 ? t('كل أسبوعين', 'Every two weeks') : t('أسبوعي', 'Weekly')}: ${names.join(t('، ', ', '))}`
  }
  if (plan.mode === 'interval') {
    const every = intervalText(plan.interval_count ?? 1, plan.interval_unit ?? 'day', language)
    return plan.interval_unit === 'week' ? `${every}: ${weekday(asUtcNoon(plan.anchor_local_date), language, 'UTC')}` : every
  }
  const dates = [...(plan.selected_dates ?? [])].sort()
  const shown = dates.length > maxListedDates ? dates.length : dates.map((date) => dayMonth(asUtcNoon(date), language, 'UTC')).join(t('، ', ', '))
  return `${t('تواريخ محددة', 'Selected dates')}: ${shown}`
}

function intervalText(count: number, unit: 'day' | 'week', language: Language): string {
  if (language === 'en') return count === 1 ? `Every ${unit}` : `Every ${count} ${unit}s`
  const isDay = unit === 'day'
  if (count === 1) return isDay ? 'كل يوم' : 'كل أسبوع'
  if (count === 2) return isDay ? 'كل يومين' : 'كل أسبوعين'
  const forms = isDay ? { few: 'أيام', many: 'يومًا', other: 'يوم' } : { few: 'أسابيع', many: 'أسبوعًا', other: 'أسبوع' }
  return `كل ${count} ${arabicCounted(count, forms)}`
}

function StopDialog({ circleId, schedule, onClose }: { circleId: string; schedule: Schedule; onClose: () => void }) {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const keyFor = useRetryKey()
  const [stopsFrom] = useState(() => effectiveDate(schedule.plan))
  const isFromToday = stopsFrom === todayIn(schedule.plan.timezone)
  const stop = useMutation({
    mutationFn: () => {
      const body = { expected_version: schedule.version, effective_local_date: stopsFrom, plan: { ...schedule.plan, confirm_overlaps: false }, stop: true, confirm_overlaps: false }
      return unwrap(api.PATCH('/circles/{circleId}/schedules/{scheduleId}', { params: { path: { circleId, scheduleId: schedule.id }, header: { 'Idempotency-Key': keyFor(body) } }, body }))
    },
    onSuccess: () => {
      onClose()
      void reloadPlans(client, circleId)
    },
  })
  return (
    <ConfirmDialog
      title={t('إيقاف هذا الموعد؟', 'Stop this schedule?')}
      confirm={t('إيقاف الموعد', 'Stop schedule')}
      danger
      busy={stop.isPending}
      error={stop.error && pick(scheduleErrorText(stop.error))}
      onConfirm={() => stop.mutate()}
      onClose={onClose}
    >
      <p>
        {isFromToday
          ? t('تتوقف الجلسات القادمة اعتباراً من اليوم، وتبقى الجلسات السابقة محفوظة.', 'Future occurrences stop from today; past sessions are kept.')
          : t('بدأ موعد اليوم، لذلك تتوقف الجلسات القادمة اعتباراً من الغد، وتبقى الجلسات السابقة محفوظة.', 'Today’s session time has begun, so future occurrences stop from tomorrow; past sessions are kept.')}
      </p>
    </ConfirmDialog>
  )
}
