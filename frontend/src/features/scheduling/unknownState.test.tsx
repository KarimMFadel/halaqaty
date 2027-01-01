import { screen } from '@testing-library/react'
import { expect, it, vi } from 'vitest'
import { fromNewerServer, show } from '@/test/show'
import type { CalendarItem } from './calendarItems'
import { SchedulePage } from './SchedulePage'
import { SessionCard } from './SessionCard'

vi.mock('@/auth/store', () => ({ useUser: () => ({ id: 'me', timezone: 'Africa/Cairo' }), useAuth: () => undefined, connectSession: () => {}, onSessionClosed: () => {}, privateStoragePrefix: 'private:' }))
vi.mock('@/api/client', () => ({ connectSession: () => {}, api: { GET: () => undefined }, unwrap: () => new Promise(() => {}) }))
vi.mock('@/features/sessions/liveSession', () => ({ liveSession: {}, asksBeforeLeaving: () => false }))

const item = (change: Partial<CalendarItem>): CalendarItem => ({
  occurrence_key: 'k', circle_id: 'c', circle_name: 'Noor', title: 'Circle Session', session_id: 'x', version: 1,
  starts_at: '2026-12-30T16:00:00Z', ends_at: '2026-12-30T17:00:00Z', planning_timezone: 'Africa/Cairo', state: 'scheduled', viewer_role: 'teacher', ...change,
})
const card = (change: Partial<CalendarItem>) => show(<SessionCard item={item(change)} now={Date.parse('2026-12-30T16:30:00Z')} showDate={false} />)

it('shows a session of an unknown state with nothing to do about it', () => {
  card({ state: fromNewerServer })
  expect(screen.getByText('Unknown')).toBeInTheDocument()
  expect(screen.queryByRole('button')).not.toBeInTheDocument()
  expect(screen.getAllByRole('link')).toHaveLength(1)
})

it('leads an unknown role to what a student sees, not to the summary for staff', () => {
  card({ state: 'completed', viewer_role: fromNewerServer })
  expect(screen.getByRole('link', { name: 'Attendance' })).toBeInTheDocument()
  expect(screen.queryByRole('link', { name: 'Session summary' })).not.toBeInTheDocument()
})

it('shows a schedule that repeats in an unknown way, and does not offer to edit it', () => {
  const plan = { mode: fromNewerServer, title: 'Circle Session', anchor_local_date: '2026-12-01', local_start_time: '18:00', local_end_time: '19:00', timezone: 'Africa/Cairo' }
  show(<SchedulePage />, {
    path: '/circles/:circleId', at: '/circles/c',
    data: [[['circle', 'c', 'detail'], { name: 'Noor' }], [['circle', 'c', 'members'], [{ user_id: 'me', role: 'teacher' }]], [['circle', 'c', 'schedules'], [{ id: 's', version: 1, plan }]]],
  })
  expect(screen.getByText('Unknown')).toBeInTheDocument()
  expect(screen.queryByRole('button', { name: 'Edit schedule' })).not.toBeInTheDocument()
})
