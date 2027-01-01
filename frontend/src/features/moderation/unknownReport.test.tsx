import { screen } from '@testing-library/react'
import { expect, it, vi } from 'vitest'
import { fromNewerServer, show } from '@/test/show'
import { ReportPage } from './ReportPage'
import { ReportsPage } from './ReportsPage'
import type { StaffReport } from './rules'
import { WarningsPage } from './WarningsPage'

vi.mock('@/auth/store', () => ({ useUser: () => ({ id: 'me', timezone: 'Africa/Cairo' }), useAuth: () => undefined, connectSession: () => {}, onSessionClosed: () => {}, privateStoragePrefix: 'private:' }))
vi.mock('@/api/client', () => ({ connectSession: () => {}, api: { GET: () => undefined }, unwrap: () => new Promise(() => {}) }))
vi.mock('./StaffOnly', () => ({ StaffOnly: ({ children }: { children: React.ReactNode }) => children }))

const report = {
  id: 'r', created_at: '2026-12-30T10:00:00Z', reason: fromNewerServer, target: fromNewerServer, reporter_role: fromNewerServer, outcome: fromNewerServer,
  reported: { display_name: 'Ali' }, reporter: null, note: null, can_warn: true, can_close_for_repeat: false, other_reports: 0, owned_circles: 0,
  message: { id: 'm', type: fromNewerServer, content: null, sent_at: '2026-12-30T09:00:00Z', deleted: false, media_url: 'https://files/x', file_name: null, mime_type: null },
  history: [{ id: 'a', kind: fromNewerServer, reason: fromNewerServer, explanation: 'Why', created_at: '2026-12-30T09:00:00Z', counts: true, reversed_at: null, expires_at: null, from_this_report: false }],
} as unknown as StaffReport

it('lists a report made of unknown values', () => {
  show(<ReportsPage />, { data: [[['staff-reports', 'list', 'open'], { pages: [{ data: [report], next_cursor: null }], pageParams: [undefined] }]] })
  expect(screen.getByText('Ali')).toBeInTheDocument()
  expect(screen.getAllByText('Unknown')).toHaveLength(3)
})

it('opens a report made of unknown values, and reverses no decision it cannot name', () => {
  show(<ReportPage />, { path: '/:reportId', at: '/r', data: [[['staff-reports', 'report', 'r'], report]] })
  expect(screen.getByText('Why')).toBeInTheDocument()
  expect(screen.getByText(/This version cannot show this message/)).toBeInTheDocument()
  expect(screen.queryByRole('button', { name: /Reopen account|Withdraw warning/ })).not.toBeInTheDocument()
  expect(screen.queryByRole('link', { name: 'Download file' })).not.toBeInTheDocument()
})

it('shows a warning for an unknown reason', () => {
  const warning = { id: 'w', reason: fromNewerServer, explanation: 'Why', created_at: '2026-12-30T09:00:00Z', expires_at: '2027-12-30T09:00:00Z', owned_circles: 0, acknowledged_at: null }
  show(<WarningsPage />, { data: [[['account', 'warnings'], [warning]]] })
  expect(screen.getByText('Unknown')).toBeInTheDocument()
})
