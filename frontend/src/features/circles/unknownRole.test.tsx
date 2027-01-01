import { screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { expect, it, vi } from 'vitest'
import { fromNewerServer, show } from '@/test/show'
import { CircleForm } from './CircleForm'
import { InvitationsPage } from './InvitationsPage'
import { MembersPage } from './MembersPage'
import { MyInvitationsPage } from './MyInvitationsPage'
import type { Circle } from './useCircle'

vi.mock('@/auth/store', () => ({ useUser: () => ({ id: 'me', timezone: 'Africa/Cairo' }), useAuth: () => undefined, connectSession: () => {}, onSessionClosed: () => {}, privateStoragePrefix: 'private:' }))
vi.mock('@/api/client', () => ({ connectSession: () => {}, api: { GET: () => undefined }, unwrap: () => new Promise(() => {}) }))
vi.mock('@/realtime/realtime', () => ({ useRealtimeEvents: () => {}, useRealtimeReconnected: () => {} }))

const circle = { id: 'c', name: 'Noor', max_capacity: 10, language: 'ar', is_archived: false, gender_restriction: fromNewerServer, join_policy: fromNewerServer } as Partial<Circle> as Circle
const members = [{ user_id: 'me', display_name: 'Omar', role: 'teacher' }, { user_id: 'a', display_name: 'Ali', role: fromNewerServer }]
const invitation = { id: 'i', circle_id: 'c', recipient_user_id: 'b', role: fromNewerServer, state: 'pending', created_at: '2026-12-30T10:00:00Z' }
const inCircle = { path: '/circles/:circleId', at: '/circles/c' }

it('lists a member of an unknown role neutrally, without a change of that role', async () => {
  show(<MembersPage />, { ...inCircle, data: [[['circle', 'c', 'detail'], circle], [['circle', 'c', 'members'], members]] })
  expect(screen.getByText('Unknown')).toBeInTheDocument()
  await userEvent.click(screen.getByRole('button', { name: 'Options for Ali' }))
  expect(screen.queryByRole('menuitem', { name: 'Change role' })).not.toBeInTheDocument()
})

it('does not call an invitation to an unknown role a student invitation', () => {
  show(<InvitationsPage />, { ...inCircle, data: [[['circle', 'c', 'detail'], circle], [['circle', 'c', 'members'], members], [['circle', 'c', 'invitations'], [invitation]]] })
  expect(screen.getByText('Invitation: Unknown')).toBeInTheDocument()
})

it('does not let a person accept a role that it cannot name', () => {
  show(<MyInvitationsPage />, { data: [[['circles', 'my-invitations'], [invitation]], [['circles', 'my-ownership-requests'], []]] })
  expect(screen.getByText('Invitation: Unknown')).toBeInTheDocument()
  expect(screen.queryByRole('button', { name: 'Accept' })).not.toBeInTheDocument()
})

it('keeps the unknown audience and join policy of a circle when something else is saved', async () => {
  const save = vi.fn()
  show(<CircleForm circle={circle} submitLabel="Save" busy={false} error={null} onSubmit={save} />)
  expect(screen.getByLabelText('Audience')).toHaveDisplayValue('Unknown')
  await userEvent.click(screen.getByRole('button', { name: 'Save' }))
  expect(save).toHaveBeenCalledWith(expect.objectContaining({ gender_restriction: 'from_newer_server', join_policy: 'from_newer_server' }))
})
