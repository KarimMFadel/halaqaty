import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router'
import { beforeEach, expect, it, vi } from 'vitest'
import { CreateCirclePage } from '@/features/circles/CreateCirclePage'
import { SessionsPage } from '@/features/sessions/SessionsPage'
import { LocaleProvider } from '@/i18n/locale'

const { post } = vi.hoisted(() => ({ post: vi.fn() }))
vi.mock('@/api/client', () => ({
  connectSession: () => {},
  api: { POST: post, GET: () => Promise.resolve({ data: [] }) },
  unwrap: async (call: Promise<{ data: unknown }>) => (await call).data,
}))
vi.mock('@/features/circles/PersonSearch', () => ({ PersonSearch: () => null }))
vi.mock('@/realtime/realtime', () => ({ realtime: { subscribe: () => () => {} }, useRealtimeEvents: () => {}, useRealtimeReconnected: () => {} }))
vi.mock('@/features/circles/useCircle', () => ({ useCircle: () => ({ id: 'c1', is_archived: false }), useCircleRole: () => ({ isStaff: true }) }))

const keys = () => post.mock.calls.map(([, options]) => (options as { params: { header: Record<string, string> } }).params.header['Idempotency-Key'])

beforeEach(() => {
  post.mockReset().mockRejectedValue(new Error('the answer was lost'))
})

function show(page: React.ReactNode) {
  render(<QueryClientProvider client={new QueryClient()}><LocaleProvider><MemoryRouter>{page}</MemoryRouter></LocaleProvider></QueryClientProvider>)
}

async function pressTwice(name: RegExp) {
  for (const calls of [1, 2]) {
    await userEvent.click(await screen.findByRole('button', { name }))
    await waitFor(() => expect(post).toHaveBeenCalledTimes(calls))
  }
}

it('sends one key for a circle whose answer was lost', async () => {
  show(<CreateCirclePage />)
  await userEvent.type(screen.getByLabelText(/اسم الحلقة|Circle name/), 'Fajr')
  await pressTwice(/إنشاء الحلقة|Create circle/)
  expect(keys()[0]).toBeTruthy()
  expect(new Set(keys()).size).toBe(1)
})

it('sends one key for a session whose answer was lost', async () => {
  show(<SessionsPage />)
  await pressTwice(/إنشاء جلسة|Create session/)
  expect(keys()[0]).toBeTruthy()
  expect(new Set(keys()).size).toBe(1)
})
