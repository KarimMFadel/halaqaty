import { screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { expect, it, vi } from 'vitest'
import { excuseLabel } from '@/features/progress/labels'
import { fromNewerServer, show } from '@/test/show'
import { AttendancePage } from './AttendancePage'
import { ExcusePage } from './ExcusePage'
import type { ExcuseRequest } from './excuses'
import { staffEffect, studentEffect } from './excuseTexts'
import { excuseQuery } from './queries'

vi.mock('@/auth/store', () => ({ useUser: () => ({ id: 'me', timezone: 'Africa/Cairo' }), useAuth: () => undefined, connectSession: () => {}, onSessionClosed: () => {}, privateStoragePrefix: 'private:' }))
vi.mock('@/api/client', () => ({ connectSession: () => {}, api: { GET: () => undefined }, unwrap: () => new Promise(() => {}) }))
vi.mock('@/realtime/realtime', () => ({ useRealtimeEvents: () => {}, useRealtimeReconnected: () => {} }))
vi.mock('@/features/circles/useCircle', () => ({
  circleQuery: () => ({ queryKey: ['circle', 'c', 'detail'] }), useCircle: () => ({ id: 'c' }), useCircleRole: () => ({ isStaff: true }),
}))

// jsdom has no modal dialogs.
HTMLDialogElement.prototype.showModal = function () { this.open = true }
HTMLDialogElement.prototype.close = function () { this.open = false }

const request = (change: Partial<ExcuseRequest>): ExcuseRequest => ({
  id: 'e', circle_id: 'c', circle_name: 'Noor', session_title: null, starts_at: null, is_applicable: true, attendance_status: null,
  student_id: 's', student_name: 'Yusuf', target: { session_id: 'x' }, reason: 'Travel', status: fromNewerServer, version: 1, submitted_at: '2026-12-30T10:00:00Z',
  decisions: [{ decision: fromNewerServer, decided_by_name: 'Omar', decided_at: '2026-12-30T11:00:00Z' } as ExcuseRequest['decisions'][number]], ...change,
})
const open = (excuse: ExcuseRequest) =>
  show(<ExcusePage />, { path: '/excuses/:requestId', at: '/excuses/e', data: [[excuseQuery('e').queryKey, excuse], [['circle', 'c', 'detail'], { is_archived: false }]] })

it('shows staff an unknown excuse status and decision, with nothing to decide', () => {
  open(request({}))
  expect(screen.getAllByText('Unknown')).not.toHaveLength(0)
  expect(screen.queryByRole('button')).not.toBeInTheDocument()
})

it('lets a student only read an excuse of an unknown status', () => {
  open(request({ student_id: 'me' }))
  expect(screen.getByText('Travel')).toBeInTheDocument()
  expect(screen.queryByRole('button')).not.toBeInTheDocument()
})

it('claims no effect and no refusal for an unknown excuse status', () => {
  const known = [studentEffect(request({ status: 'approved' })), staffEffect(request({ status: 'rejected' }))]
  expect(known).not.toContainEqual(studentEffect(request({})))
  expect(known).not.toContainEqual(staffEffect(request({})))
  expect(excuseLabel(request({})).text[1]).toBe('Excuse: Unknown')
})

it('asks for a status before it corrects an unknown attendance', async () => {
  const record = { session_id: 'x', user_id: 's', display_name: 'Yusuf', status: fromNewerServer }
  show(<AttendancePage />, { path: '/:sessionId', at: '/x', data: [[['session', 'x', 'attendance-records'], [record]], [['progress', 'circle', 'c', 'ended-sessions'], []]] })
  await userEvent.click(await screen.findByRole('button', { name: 'Correct attendance for Yusuf' }))
  await userEvent.type(screen.getByLabelText('Reason for correction'), 'Was here')
  expect(screen.getByRole('button', { name: 'Save' })).toBeDisabled()
  await userEvent.selectOptions(screen.getByLabelText('Attendance'), 'Present')
  expect(screen.getByRole('button', { name: 'Save' })).toBeEnabled()
})
