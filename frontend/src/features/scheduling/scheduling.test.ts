import { describe, expect, it } from 'vitest'
import { utcOffset, wallClock } from '@/lib/timeZones'
import { canStart, hasExcuseEntry, isOpenOneOff, itemsByDay, nextStartChange, type CalendarItem } from './calendarItems'
import { addMonths, monthWeeks } from './monthWeeks'
import { changeDate, effectiveDate, newScheduleForm, monthsUntil, nextChanged, nextOccurrence, occurrenceChange, occurrenceProblem, occursOn, oneOffFormErrors, oneOffFormOf, oneOffPlanOf, planOf, scheduleFormError, scheduleFormOf, timesErrors, withPattern, type Plan } from './schedulePlan'

const arabic = (text: readonly [string, string]) => text[0]
const item = (change: Partial<CalendarItem> = {}): CalendarItem => ({
  occurrence_key: 'k', circle_id: 'c', circle_name: 'النور', title: 'Circle Session',
  starts_at: '2026-12-30T16:00:00Z', ends_at: '2026-12-30T17:00:00Z', planning_timezone: 'Africa/Cairo',
  state: 'scheduled', viewer_role: 'teacher', schedule_id: 's', original_local_date: '2026-12-30', ...change,
})
const at = (iso: string) => Date.parse(iso)

describe('time zones', () => {
  it('reads the wall clock on both sides of a daylight-saving change', () => {
    expect(wallClock('2026-07-01T15:00:00Z', 'Africa/Cairo')).toEqual({ date: '2026-07-01', minutes: 18 * 60 })
    expect(wallClock('2026-12-01T16:00:00Z', 'Africa/Cairo')).toEqual({ date: '2026-12-01', minutes: 18 * 60 })
    expect(wallClock('2026-12-31T22:00:00Z', 'Africa/Cairo')).toEqual({ date: '2027-01-01', minutes: 0 })
  })
  it('writes the offset of the day', () => {
    expect(utcOffset('Africa/Cairo', new Date('2026-07-01T00:00:00Z'))).toContain('UTC+3')
    expect(utcOffset('Africa/Cairo', new Date('2026-12-01T00:00:00Z'))).toContain('UTC+2')
  })
  it('puts a session on the day it starts on for the viewer', () => {
    const late = item({ starts_at: '2026-12-30T22:30:00Z' })
    expect([...itemsByDay([late], '2026-12', 'Africa/Cairo').keys()]).toEqual(['2026-12-31'])
    expect([...itemsByDay([late], '2026-12', 'America/New_York').keys()]).toEqual(['2026-12-30'])
    expect(itemsByDay([item({ starts_at: '2026-12-31T22:30:00Z' })], '2026-12', 'Africa/Cairo').size).toBe(0)
  })
})

describe('month grid', () => {
  it('starts on Saturday and holds every day once', () => {
    const weeks = monthWeeks('2026-12') // 1 December 2026 is a Tuesday.
    expect(weeks[0]).toEqual([null, null, null, '2026-12-01', '2026-12-02', '2026-12-03', '2026-12-04'])
    expect(weeks.flat().filter(Boolean)).toHaveLength(31)
    expect(weeks.every((week) => week.length === 7)).toBe(true)
  })
  it('knows leap years and crosses years', () => {
    expect(monthWeeks('2028-02').flat().filter(Boolean)).toHaveLength(29)
    expect(addMonths('2026-12', 1)).toBe('2027-01')
    expect(addMonths('2026-01', -1)).toBe('2025-12')
  })
})

describe('what a calendar card offers', () => {
  it('lets staff start only between the start and the end', () => {
    expect(canStart(item(), at('2026-12-30T15:59:59Z'))).toBe(false)
    expect(canStart(item(), at('2026-12-30T16:00:00Z'))).toBe(true)
    expect(canStart(item(), at('2026-12-30T17:00:00Z'))).toBe(false)
    expect(canStart(item({ viewer_role: 'student' }), at('2026-12-30T16:10:00Z'))).toBe(false)
    expect(canStart(item({ state: 'cancelled' }), at('2026-12-30T16:10:00Z'))).toBe(false)
    expect(canStart(item({ schedule_id: null, session_id: null }), at('2026-12-30T16:10:00Z'))).toBe(false)
    expect(canStart(item({ schedule_id: null, session_id: 'one' }), at('2026-12-30T16:10:00Z'))).toBe(true)
    expect(canStart(item({ schedule_id: null, session_id: 'one' }), at('2026-12-30T15:59:59Z'))).toBe(false)
  })
  it('knows when that changes next', () => {
    expect(nextStartChange([item()], at('2026-12-30T15:00:00Z'))).toBe(at('2026-12-30T16:00:00Z'))
    expect(nextStartChange([item()], at('2026-12-30T16:00:00Z'))).toBe(at('2026-12-30T17:00:00Z'))
    expect(nextStartChange([item({ viewer_role: 'student' })], 0)).toBeNull()
  })
  it('lets only staff change an unstarted one-off session', () => {
    const oneOff = item({ schedule_id: null, original_local_date: null, session_id: 'x', version: 1 })
    expect(isOpenOneOff(oneOff)).toBe(true)
    expect(isOpenOneOff({ ...oneOff, viewer_role: 'student' })).toBe(false)
    expect(isOpenOneOff({ ...oneOff, state: 'active' })).toBe(false)
    expect(isOpenOneOff(item({ session_id: 'x', version: 1 }))).toBe(false)
  })
  it('offers an excuse to students only', () => {
    expect(hasExcuseEntry(item({ viewer_role: 'student' }))).toBe(true)
    expect(hasExcuseEntry(item())).toBe(false)
    expect(hasExcuseEntry(item({ viewer_role: 'student', state: 'completed' }))).toBe(false)
    expect(hasExcuseEntry(item({ viewer_role: 'student', state: 'completed', excuse_request: { id: 'e', status: 'pending' } }))).toBe(true)
  })
})

describe('schedule form', () => {
  const now = new Date('2026-12-30T12:00:00Z') // Wednesday
  const form = withPattern(newScheduleForm('Africa/Cairo', now), { weekdays: [3, 6] }, null, now)

  it('moves the first date to the next chosen day', () => {
    expect(form.firstDate).toBe('2027-01-02')
    expect(scheduleFormError(form, null, now)).toBeNull()
    expect(planOf(form)).toMatchObject({ mode: 'weekday_pattern', title: 'Circle Session', weekdays: [3, 6], week_cadence: 1, anchor_local_date: '2027-01-02' })
  })
  it('sets the end from the start and the duration, over midnight too', () => {
    const endOf = (start: string, duration: string) => planOf({ ...form, start, duration }).local_end_time
    expect([endOf('18:00', '60'), endOf('23:00', '150'), endOf('23:30', '30'), endOf('18:00', '1440'), endOf('18:00', '44640')])
      .toEqual(['19:00', '01:30', '00:00', '18:00', '18:00'])
  })
  it('refuses a missing start and a duration outside 1 to 44640 minutes', () => {
    expect(timesErrors(form)).toEqual({})
    expect(timesErrors({ ...form, start: '' })).toHaveProperty('start')
    for (const duration of ['', '0', '1.5', '44641']) expect(timesErrors({ ...form, duration })).toHaveProperty('duration')
    for (const duration of ['1', '44640']) expect(timesErrors({ ...form, duration })).toEqual({})
  })
  it('refuses what the server refuses', () => {
    expect(scheduleFormError({ ...form, weekdays: [3] }, null, now)?.[1]).toMatch(/first date's weekday/)
    expect(scheduleFormError({ ...form, endDate: '2027-01-01' }, null, now)?.[1]).toMatch(/end date/)
    expect(scheduleFormError({ ...form, mode: 'interval', intervalCount: '0' }, null, now)?.[1]).toMatch(/positive/)
    expect(scheduleFormError({ ...form, mode: 'selected_dates' }, null, now)?.[1]).toMatch(/at least one date/)
  })
  it('keeps the past first date of a stored plan, but takes no new one', () => {
    const past = { ...form, mode: 'interval' as const, firstDate: '2026-12-01' }
    expect(scheduleFormError(past, null, now)?.[1]).toMatch(/Past dates/)
    expect(scheduleFormError(past, planOf(past), now)).toBeNull()
  })
})

describe('changing a stored schedule', () => {
  const stored: Plan = {
    mode: 'weekday_pattern', title: 'Circle Session', anchor_local_date: '2026-12-02', local_start_time: '23:00', local_end_time: '23:30',
    duration_minutes: 30, timezone: 'Africa/Cairo', week_cadence: 1, weekdays: [3],
  }
  const now = new Date('2026-12-30T18:00:00Z') // Wednesday, 20:00 in Cairo
  const form = scheduleFormOf(stored, arabic)

  it("keeps today's session when another day is added, or its first day is removed", () => {
    const added = planOf(withPattern(form, { weekdays: [3, 6] }, stored, now))
    expect(changeDate(stored, added, now)).toBe('2026-12-30')
    expect(occursOn(added, '2026-12-30')).toBe(true)

    const both: Plan = { ...stored, anchor_local_date: '2026-11-28', weekdays: [3, 6] }
    const removed = withPattern(scheduleFormOf(both, arabic), { weekdays: [3] }, both, now)
    expect(scheduleFormError(removed, both, now)).toBeNull()
    expect(occursOn(planOf(removed), '2026-12-30')).toBe(true)
  })
  it('keeps a two-week schedule in its weeks when its first day is removed', () => {
    const biweekly: Plan = { ...stored, anchor_local_date: '2027-01-02', week_cadence: 2, weekdays: [1, 6] }
    const mondays = (plan: Plan) => ['2027-01-04', '2027-01-11', '2027-01-18', '2027-01-25'].filter((date) => occursOn(plan, date))
    expect(mondays(biweekly)).toEqual(['2027-01-11', '2027-01-25'])
    expect(mondays(planOf(withPattern(scheduleFormOf(biweekly, arabic), { weekdays: [1] }, biweekly, now)))).toEqual(['2027-01-11', '2027-01-25'])
  })
  it('keeps the clock times and the length of a stored plan', () => {
    for (const [start, end, minutes] of [['18:00', '18:50', 50], ['23:00', '01:30', 150], ['20:00', '20:00', 1440], ['20:00', '21:00', 2940]] as const) {
      const plan: Plan = { ...stored, local_start_time: start, local_end_time: end, duration_minutes: minutes }
      expect(planOf(scheduleFormOf(plan, arabic))).toEqual(plan)
    }
  })
  it('starts tomorrow when the new start time has passed today', () => {
    const morning = { ...stored, local_start_time: '10:00', local_end_time: '10:30' }
    expect(changeDate(stored, morning, now)).toBe('2026-12-31')
    expect(changeDate({ ...morning, weekdays: [4] }, { ...morning, weekdays: [4] }, now)).toBe('2026-12-31')
    expect(changeDate(stored, { ...stored, title: 'New' }, now)).toBe('2026-12-30')
  })
})

describe('occurrences', () => {
  const plan: Plan = {
    mode: 'weekday_pattern', title: 'Circle Session', anchor_local_date: '2026-12-30', local_start_time: '18:00', local_end_time: '19:00',
    duration_minutes: 60, timezone: 'Africa/Cairo', week_cadence: 2, weekdays: [0, 3],
  }
  it('counts two-week patterns from the Sunday of the first week', () => {
    expect(['2026-12-27', '2026-12-30', '2027-01-03', '2027-01-06', '2027-01-10', '2027-01-13'].map((date) => occursOn(plan, date)))
      .toEqual([false, true, false, false, true, true])
  })
  it('counts intervals and end dates', () => {
    const every: Plan = { ...plan, mode: 'interval', interval_count: 3, interval_unit: 'day', end_local_date: '2027-01-05' }
    expect(occursOn(every, '2027-01-02')).toBe(true)
    expect(occursOn(every, '2027-01-03')).toBe(false)
    expect(occursOn(every, '2027-01-08')).toBe(false)
  })
  it("leaves today alone once today's session has begun", () => {
    expect(effectiveDate(plan, new Date('2026-12-30T15:00:00Z'))).toBe('2026-12-30')
    expect(effectiveDate(plan, new Date('2026-12-30T16:00:00Z'))).toBe('2026-12-31')
    expect(nextOccurrence(plan, new Date('2026-12-30T16:00:00Z'))).toBe('2027-01-10')
  })
  it('names the next day the circle really meets', () => {
    const now = new Date('2026-12-30T16:00:00Z')
    const changed = new Set(['2027-01-10', '2027-01-13'])
    const item = (original: string, start: string, state = 'scheduled') => ({ schedule_id: 's', original_local_date: original, starts_at: start, state }) as never
    expect(nextOccurrence(plan, now, changed)).toBe('2027-01-24')
    expect(nextChanged([item('2027-01-10', '2027-01-10T15:00:00Z', 'cancelled'), item('2027-01-13', '2026-12-31T15:00:00Z')], 's', changed, plan, now)).toBe('2026-12-31')
    expect(nextChanged([item('2027-01-10', '2026-12-30T15:00:00Z')], 's', changed, plan, now)).toBeNull()
    expect(monthsUntil('2027-02-24', plan, now)).toEqual(['2026-12', '2027-01', '2027-02'])
  })
})

describe('one-off form', () => {
  it('shows a stored session in its planning zone and refuses the past there', () => {
    const form = oneOffFormOf(item({ starts_at: '2026-07-01T20:30:00Z', ends_at: '2026-07-01T22:00:00Z' }), arabic)
    expect(form).toMatchObject({ date: '2026-07-01', start: '23:30', duration: '90', title: 'جلسة الحلقة' })
    expect(oneOffFormErrors(form, new Date('2026-07-01T20:00:00Z'))).toEqual({})
    expect(oneOffFormErrors(form, new Date('2026-07-01T20:31:00Z'))).toHaveProperty('start')
    expect(oneOffFormErrors(form, new Date('2026-07-01T21:30:00Z'))).toHaveProperty('date')
  })
  it('keeps the length of a session over a clock change', () => {
    // Cairo moves its clocks forward at midnight, so these two hours end at 02:00 there. The server asks for the plain sum.
    const form = oneOffFormOf(item({ starts_at: '2027-04-29T21:00:00Z', ends_at: '2027-04-29T23:00:00Z' }), arabic)
    expect(oneOffPlanOf(form)).toMatchObject({ anchor_local_date: '2027-04-29', local_start_time: '23:00', local_end_time: '01:00', duration_minutes: 120 })
  })
})

describe('changing one occurrence', () => {
  const form = { original: '2026-12-30', isCancelled: false, date: '', start: '', duration: null }
  it('needs a change, and a start with a duration', () => {
    expect(occurrenceProblem(form)).not.toBeNull()
    expect(occurrenceProblem({ ...form, start: '20:00' })).not.toBeNull()
    expect(occurrenceProblem({ ...form, duration: '60' })).not.toBeNull()
    expect(occurrenceProblem({ ...form, start: '20:00', duration: '60' })).toBeNull()
    expect(occurrenceProblem({ ...form, date: '2027-01-01' })).toBeNull()
    expect(occurrenceProblem({ ...form, isCancelled: true })).toBeNull()
  })
  it('sends only what changed', () => {
    expect(occurrenceChange({ ...form, isCancelled: true, date: '2027-01-01' })).toEqual({ cancelled: true })
    expect(occurrenceChange({ ...form, date: '2027-01-01' })).toEqual({ replacement_local_date: '2027-01-01' })
    expect(occurrenceChange({ ...form, start: '23:30', duration: '60' })).toEqual({ replacement_local_time: '23:30', replacement_end_local_time: '00:30', duration_minutes: 60 })
  })
})
