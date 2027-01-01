import { screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { expect, it, vi } from 'vitest'
import { show } from '@/test/show'
import type { CalendarItem } from './calendarItems'
import { SessionCard } from './SessionCard'

const post = vi.hoisted(() => vi.fn())
vi.mock('@/auth/store', () => ({ useUser: () => ({ id: 'me', timezone: 'Africa/Cairo' }), useAuth: () => undefined, connectSession: () => {}, onSessionClosed: () => {}, privateStoragePrefix: 'private:' }))
vi.mock('@/api/client', () => ({ connectSession: () => {}, api: { POST: post }, unwrap: (answer: unknown) => answer, ApiError: class extends Error {} }))
vi.mock('@/features/sessions/liveSession', () => ({ liveSession: { read: () => undefined }, asksBeforeLeaving: () => false }))

const oneOff = {
  occurrence_key: 'one', circle_id: 'c', circle_name: 'Noor', title: 'Circle Session', session_id: 'one', version: 1,
  starts_at: '2026-12-30T16:00:00Z', ends_at: '2026-12-30T17:00:00Z', planning_timezone: 'Africa/Cairo', state: 'scheduled', viewer_role: 'teacher',
} as CalendarItem

it('starts a one-off session from its card, beside edit and cancel', async () => {
  post.mockResolvedValue({})
  show(<SessionCard item={oneOff} now={Date.parse('2026-12-30T16:00:00Z')} showDate={false} />)
  expect(screen.getByRole('button', { name: 'Edit' })).toBeInTheDocument()
  await userEvent.click(screen.getByRole('button', { name: 'Start session' }))
  await waitFor(() => expect(post).toHaveBeenCalledExactlyOnceWith('/sessions/{sessionId}/start', { params: { path: { sessionId: 'one' } } }))
})
