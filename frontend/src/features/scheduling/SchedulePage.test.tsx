import { screen } from '@testing-library/react'
import { expect, it, vi } from 'vitest'
import { show } from '@/test/show'
import { SchedulePage } from './SchedulePage'

vi.mock('@/auth/store', () => ({ useUser: () => ({ id: 'me', timezone: 'Africa/Cairo' }), useAuth: () => undefined, connectSession: () => {}, onSessionClosed: () => {}, privateStoragePrefix: 'private:' }))
vi.mock('@/api/client', () => ({ connectSession: () => {}, api: { GET: () => undefined }, unwrap: () => new Promise(() => {}) }))

const sevenDates = Array.from({ length: 7 }, (_, index) => `2026-10-${11 + index}`)

it.each([
  [{ mode: 'weekday_pattern', week_cadence: 1, weekdays: [1, 0, 6] }, 'Weekly: Saturday, Sunday, Monday'],
  [{ mode: 'weekday_pattern', week_cadence: 2, weekdays: [5] }, 'Every two weeks: Friday'],
  [{ mode: 'interval', interval_count: 3, interval_unit: 'day' }, 'Every 3 days'],
  [{ mode: 'interval', interval_count: 2, interval_unit: 'week' }, 'Every 2 weeks: Monday'],
  [{ mode: 'selected_dates', selected_dates: ['2026-10-12', '2026-10-05'] }, 'Selected dates: October 5, October 12'],
  [{ mode: 'selected_dates', selected_dates: sevenDates }, 'Selected dates: 7'],
])('a card says on which days the plan repeats: %j', (repeat, text) => {
  // 2026-10-05 is a Monday.
  const plan = { title: 'Circle Session', anchor_local_date: '2026-10-05', local_start_time: '18:00', local_end_time: '19:00', duration_minutes: 60, timezone: 'Africa/Cairo', ...repeat }
  show(<SchedulePage />, {
    path: '/circles/:circleId', at: '/circles/c',
    data: [[['circle', 'c', 'detail'], { name: 'Noor' }], [['circle', 'c', 'members'], [{ user_id: 'me', role: 'teacher' }]], [['circle', 'c', 'schedules'], [{ id: 's', version: 1, plan }]]],
  })
  expect(screen.getByText(text)).toBeInTheDocument()
})
