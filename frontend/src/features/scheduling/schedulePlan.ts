import type { Schema } from '@/api/client'
import type { Text } from '@/i18n/locale'
import { defaultSessionTitle, sessionTitle, storedSessionTitle } from '@/lib/sessionTitle'
import { wallClock } from '@/lib/timeZones'
import { addDays, clockMinutes, clockOf, daysBetween, minutesBetween, weekdayOf } from './localDates'

/** The parts of a plan the server stores, without the confirmation of overlaps. */
export type Plan = Omit<Schema<'PlanInput'>, 'confirm_overlaps' | 'confirmed_warning_ids'>
export type RecurringMode = Exclude<Plan['mode'], 'one_off'>

/** The clock fields shared by the recurring and the one-off form, as typed. */
export interface TimesForm {
  start: string
  end: string
  duration: string
  timezone: string
}

export interface ScheduleForm extends TimesForm {
  title: string
  mode: RecurringMode
  firstDate: string
  endDate: string
  weekCadence: 1 | 2
  weekdays: number[]
  intervalCount: string
  intervalUnit: 'day' | 'week'
  selectedDates: string[]
}

const maxDuration = 44_640 // 31 days
const maxSelectedDates = 366

/** Changing a clock time sets the duration that belongs to it. */
export function withClock<Form extends TimesForm>(form: Form, change: Partial<Pick<TimesForm, 'start' | 'end'>>): Form {
  const next = { ...form, ...change }
  const start = clockMinutes(next.start)
  const end = clockMinutes(next.end)
  return start === null || end === null ? next : { ...next, duration: String(minutesBetween(start, end)) }
}

export const todayIn = (timeZone: string, now = new Date()) => wallClock(now, timeZone).date

/** The first selected weekday on or after a date. */
function firstOn(weekdays: number[], from: string): string {
  let date = from
  while (!weekdays.includes(weekdayOf(date))) date = addDays(date, 1)
  return date
}

/**
 * Another choice of mode or days moves the first date to the first chosen day after today.
 * For a stored plan it counts from that plan's own first date: a later one would drop the sessions before it.
 */
export function withPattern(form: ScheduleForm, change: Partial<Pick<ScheduleForm, 'mode' | 'weekdays'>>, stored: Plan | null = null, now = new Date()): ScheduleForm {
  const next = { ...form, ...change }
  if (next.mode !== 'weekday_pattern' || next.weekdays.length === 0) return next
  if (!stored) return { ...next, firstDate: firstOn(next.weekdays, addDays(todayIn(next.timezone, now), 1)) }
  // The weeks still count from the stored first date, or a two-week schedule would move to its weeks off.
  const from = stored.anchor_local_date
  const pattern: Plan = { ...planOf(next), anchor_local_date: from, end_local_date: undefined }
  let firstDate = from
  while (!occursOn(pattern, firstDate)) firstDate = addDays(firstDate, 1)
  return { ...next, firstDate }
}

export const newScheduleForm = (timezone: string, now = new Date()): ScheduleForm => ({
  title: '', mode: 'weekday_pattern', start: '18:00', end: '19:00', duration: '60', timezone,
  firstDate: addDays(todayIn(timezone, now), 1), endDate: '',
  weekCadence: 1, weekdays: [], intervalCount: '1', intervalUnit: 'day', selectedDates: [],
})

/** A stored plan as the form shows it. The default title appears in the language of the screen. */
export const scheduleFormOf = (plan: Plan, pick: (text: Text) => string): ScheduleForm => ({
  title: pick(sessionTitle(plan.title)),
  mode: plan.mode === 'one_off' ? 'weekday_pattern' : plan.mode,
  start: plan.local_start_time.slice(0, 5),
  end: plan.local_end_time.slice(0, 5),
  duration: String(plan.duration_minutes),
  timezone: plan.timezone,
  firstDate: plan.anchor_local_date,
  endDate: plan.end_local_date ?? '',
  weekCadence: plan.week_cadence ?? 1,
  weekdays: plan.weekdays ?? [],
  intervalCount: String(plan.interval_count ?? 1),
  intervalUnit: plan.interval_unit ?? 'day',
  selectedDates: plan.selected_dates ?? [],
})

const pastDate: Text = ['لا يمكن جدولة تواريخ سابقة', 'Past dates cannot be scheduled']

/** The first problem of a schedule form. `stored` is the plan being changed: its own past dates may stay. */
export function scheduleFormError(form: ScheduleForm, stored: Plan | null, now = new Date()): Text | null {
  const start = clockMinutes(form.start)
  const end = clockMinutes(form.end)
  if (start === null || end === null) return ['أدخل وقتاً صالحاً', 'Enter a valid time']
  const duration = Number(form.duration)
  if (!isDuration(form.duration)) return ['أدخل مدة بين 1 و44640 دقيقة', 'Enter a duration between 1 and 44640 minutes']
  if ((end - start + 1440) % 1440 !== duration % 1440) {
    return ['وقت النهاية يجب أن يطابق وقت البداية مضافًا إليه المدة', 'End time must match start time plus duration']
  }
  const modeError = patternError(form)
  if (modeError) return modeError
  const dates = form.mode === 'selected_dates' ? form.selectedDates : [form.firstDate]
  const lastNeeded = form.mode === 'selected_dates' ? dates.at(-1)! : form.firstDate
  if (form.endDate && form.endDate < lastNeeded) {
    return ['تاريخ الانتهاء يجب أن يكون في أو بعد أول تاريخ', 'The end date must be on or after the first date']
  }
  const today = todayIn(form.timezone, now)
  const isKept = (date: string) => stored !== null && (form.mode === 'selected_dates' ? stored.selected_dates?.includes(date) : date >= stored.anchor_local_date)
  return dates.some((date) => date < today && !isKept(date)) ? pastDate : null
}

function patternError(form: ScheduleForm): Text | null {
  if (form.mode === 'selected_dates') {
    if (form.selectedDates.length === 0) return ['أضف تاريخًا واحدًا على الأقل', 'Add at least one date']
    return form.selectedDates.length > maxSelectedDates ? ['يمكن اختيار 366 تاريخًا على الأكثر', 'You can choose at most 366 dates'] : null
  }
  if (!form.firstDate) return ['أدخل تاريخاً صالحاً', 'Enter a valid date']
  if (form.mode === 'interval') {
    return /^[1-9]\d{0,5}$/.test(form.intervalCount) ? null : ['أدخل رقمًا صحيحًا موجبًا', 'Enter a positive whole number']
  }
  if (form.weekdays.length === 0) return ['اختر يومًا واحدًا على الأقل', 'Select at least one day']
  return form.weekdays.includes(weekdayOf(form.firstDate)) ? null : ['يجب تحديد يوم التاريخ الأول', "The first date's weekday must be selected"]
}

const isDuration = (text: string) => /^\d+$/.test(text) && Number(text) >= 1 && Number(text) <= maxDuration

/** The plan of a form that `scheduleFormError` accepted. */
export function planOf(form: ScheduleForm): Plan {
  return {
    mode: form.mode,
    title: storedSessionTitle(form.title),
    anchor_local_date: form.mode === 'selected_dates' ? form.selectedDates[0]! : form.firstDate,
    local_start_time: form.start,
    local_end_time: form.end,
    duration_minutes: Number(form.duration),
    timezone: form.timezone,
    ...(form.endDate && { end_local_date: form.endDate }),
    ...(form.mode === 'weekday_pattern' && { week_cadence: form.weekCadence, weekdays: [...form.weekdays].sort() }),
    ...(form.mode === 'interval' && { interval_count: Number(form.intervalCount), interval_unit: form.intervalUnit }),
    ...(form.mode === 'selected_dates' && { selected_dates: form.selectedDates }),
  }
}

const modes: readonly Plan['mode'][] = ['weekday_pattern', 'interval', 'selected_dates', 'one_off']
/** False for a mode or unit of a newer server: the form would show it as something else. */
export const repeatsInAKnownWay = ({ mode, interval_unit: unit }: Plan) =>
  modes.includes(mode) && (mode !== 'interval' || unit == null || unit === 'day' || unit === 'week')

/** Whether a plan has an occurrence on a local date, as the server counts them (weeks from Sunday). */
export function occursOn(plan: Plan, date: string): boolean {
  if (date < plan.anchor_local_date || (plan.end_local_date && date > plan.end_local_date)) return false
  const days = daysBetween(plan.anchor_local_date, date)
  switch (plan.mode) {
    case 'weekday_pattern': {
      const weeks = Math.floor((days + weekdayOf(plan.anchor_local_date)) / 7)
      return (plan.weekdays ?? []).includes(weekdayOf(date)) && weeks % (plan.week_cadence ?? 1) === 0
    }
    case 'interval':
      return repeatsInAKnownWay(plan) && days % ((plan.interval_count ?? 1) * (plan.interval_unit === 'week' ? 7 : 1)) === 0
    case 'selected_dates':
      return (plan.selected_dates ?? []).includes(date)
    case 'one_off':
      return date === plan.anchor_local_date
    default:
      return false
  }
}

const hasStartedToday = (plan: Plan, now: Date) => {
  const { date, minutes } = wallClock(now, plan.timezone)
  return occursOn(plan, date) && minutes >= (clockMinutes(plan.local_start_time.slice(0, 5)) ?? 0)
}

/**
 * The day from which a change or a stop applies: today in the plan's zone.
 * The server refuses today once today's session has begun, so then it is tomorrow.
 */
export function effectiveDate(plan: Plan, now = new Date()): string {
  const today = todayIn(plan.timezone, now)
  return hasStartedToday(plan, now) ? addDays(today, 1) : today
}

/**
 * The day from which `next` replaces `stored`. The server refuses a day on which
 * the new start time has already passed, even when that day has no session.
 */
export function changeDate(stored: Plan, next: Plan, now = new Date()): string {
  const { date: today, minutes } = wallClock(now, next.timezone)
  const isPast = minutes >= (clockMinutes(next.local_start_time) ?? 0)
  const earliest = isPast ? addDays(today, 1) : today
  const date = effectiveDate(stored, now)
  return date < earliest ? earliest : date
}

/** The next occurrence that has not begun, within a year. `skipped` holds original days that no longer count. */
export function nextOccurrence(plan: Plan, now = new Date(), skipped: ReadonlySet<string> = new Set()): string | null {
  const from = effectiveDate(plan, now)
  for (let day = 0; day < 366; day++) {
    const date = addDays(from, day)
    if (!skipped.has(date) && occursOn(plan, date)) return date
  }
  return null
}

const furthestMonths = 12

/** The months from today to `last`, as `YYYY-MM`. */
export function monthsUntil(last: string, plan: Plan, now = new Date()): string[] {
  const months: string[] = []
  for (let day = `${todayIn(plan.timezone, now).slice(0, 7)}-01`; day <= last && months.length < furthestMonths; day = `${addDays(day, 31).slice(0, 7)}-01`) months.push(day.slice(0, 7))
  return months
}

/** The first of a schedule's changed occurrences that is still to come, by the day it now has. */
export function nextChanged(items: Schema<'CalendarItem'>[], scheduleId: string, changed: ReadonlySet<string>, plan: Plan, now = new Date()): string | null {
  const [first] = items
    .filter((item) => item.schedule_id === scheduleId && item.state === 'scheduled' && changed.has(item.original_local_date ?? '') && Date.parse(item.starts_at) > now.getTime())
    .map((item) => wallClock(item.starts_at, plan.timezone).date)
    .sort()
  return first ?? null
}

export interface OneOffForm extends TimesForm {
  date: string
  title: string
}

export const newOneOffForm = (timezone: string, pick: (text: Text) => string, now = new Date()): OneOffForm => ({
  date: todayIn(timezone, now), title: pick(sessionTitle(defaultSessionTitle)), start: '18:00', end: '19:00', duration: '60', timezone,
})

/** A one-off session as it was entered, in its planning time zone. */
export function oneOffFormOf(item: Pick<Schema<'CalendarItem'>, 'title' | 'starts_at' | 'ends_at' | 'planning_timezone'>, pick: (text: Text) => string): OneOffForm {
  const { date, minutes } = wallClock(item.starts_at, item.planning_timezone)
  const duration = Math.round((Date.parse(item.ends_at) - Date.parse(item.starts_at)) / 60_000)
  return { date, title: pick(sessionTitle(item.title)), start: clockOf(minutes), end: clockOf(minutes + duration), duration: String(duration), timezone: item.planning_timezone }
}

/** The problems of a one-off form by field. "Now" is read in the planning time zone. */
export function oneOffFormErrors(form: OneOffForm, now = new Date()): Partial<Record<keyof OneOffForm, Text>> {
  const errors: Partial<Record<keyof OneOffForm, Text>> = {}
  const here = wallClock(now, form.timezone)
  const start = clockMinutes(form.start)
  const end = clockMinutes(form.end)
  if (!form.date) errors.date = ['أدخل تاريخاً صالحاً', 'Enter a valid date']
  else if (form.date < here.date) errors.date = ['تاريخ البدء يجب أن يكون اليوم أو بعده', 'Start date must be today or later']
  if (start === null) errors.start = ['أدخل وقتاً صالحاً', 'Enter a valid time']
  else if (form.date === here.date && (start < here.minutes || (start === here.minutes && now.getTime() % 60_000 > 0))) {
    errors.start = ['وقت البدء يجب أن يكون الآن أو بعده', 'Start time must be now or later']
  }
  if (!isDuration(form.duration)) errors.duration = ['أدخل مدة من دقيقة إلى 31 يوماً', 'Enter a duration from 1 minute to 31 days']
  if (end === null) errors.end = ['أدخل وقتاً صالحاً', 'Enter a valid time']
  else if (start !== null && !errors.duration && (start + Number(form.duration)) % 1440 !== end) {
    errors.end = ['وقت الانتهاء لا يطابق المدة', 'End time must match the duration']
  }
  return errors
}

export const oneOffPlanOf = (form: OneOffForm): Plan => ({
  mode: 'one_off',
  title: storedSessionTitle(form.title),
  anchor_local_date: form.date,
  local_start_time: form.start,
  local_end_time: form.end,
  duration_minutes: Number(form.duration),
  timezone: form.timezone,
})

/** The change of one occurrence as typed. Empty fields stay as the series has them. */
export interface OccurrenceForm {
  original: string
  isCancelled: boolean
  date: string
  start: string
  end: string
}

/** Why a change of one occurrence cannot be sent, or null. */
export function occurrenceProblem({ original, isCancelled, date, start, end }: OccurrenceForm): Text | null {
  if (!original) return ['أدخل تاريخاً صالحاً', 'Enter a valid date']
  if (isCancelled) return null
  if (!date && !start && !end) return ['اختر تغييرًا أو ألغِ الجلسة', 'Pick a new date or time, or cancel the occurrence']
  // The server takes new clock times only as a start, an end and a duration.
  return Boolean(start) === Boolean(end) ? null : ['حدد وقتي البداية والنهاية معًا', 'Pick both a new start and a new end']
}

/** The fields to send for a form that `occurrenceProblem` accepted. */
export function occurrenceChange({ isCancelled, date, start, end }: OccurrenceForm) {
  if (isCancelled) return { cancelled: true }
  const from = clockMinutes(start)
  const to = clockMinutes(end)
  return {
    ...(date && { replacement_local_date: date }),
    ...(from !== null && to !== null && { replacement_local_time: start, replacement_end_local_time: end, duration_minutes: minutesBetween(from, to) }),
  }
}
