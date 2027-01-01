import { screen } from '@testing-library/react'
import { expect, it, vi } from 'vitest'
import { fromNewerServer, show } from '@/test/show'
import type { LiveView } from './liveSession'
import { PeoplePanel } from './room/PeoplePanel'
import { Waiting } from './room/RoomStates'
import { StaffTurnPanel } from './room/StaffTurnPanel'
import { StudentTurnPanel } from './room/StudentTurnPanel'
import { SessionsPage } from './SessionsPage'
import { testEntry, testQueue } from './testQueue'

vi.mock('@/auth/store', () => ({ useUser: () => ({ id: 'me', timezone: 'Africa/Cairo' }), useAuth: () => undefined, connectSession: () => {}, onSessionClosed: () => {}, privateStoragePrefix: 'private:' }))
vi.mock('@/api/client', () => ({ connectSession: () => {}, api: { GET: () => undefined }, unwrap: () => new Promise(() => {}) }))
vi.mock('@/realtime/realtime', () => ({ realtime: { subscribe: () => () => {} }, useRealtimeEvents: () => {}, useRealtimeReconnected: () => {} }))

const session = { id: 'x', circle_id: 'c', status: fromNewerServer, participant_count: 0, actual_start: null } as never

it('lists a session of an unknown status, which leads nowhere', () => {
  show(<SessionsPage />, {
    path: '/circles/:circleId', at: '/circles/c',
    data: [[['circle', 'c', 'detail'], { name: 'Noor' }], [['circle', 'c', 'members'], [{ user_id: 'me', role: 'teacher' }]], [['circle', 'c', 'sessions', 'all'], [session]]],
  })
  expect(screen.getByText('Unknown')).toBeInTheDocument()
  expect(screen.queryByRole('link')).not.toBeInTheDocument()
})

it('does not offer staff to start a session of an unknown status', () => {
  show(<Waiting circleId="c" session={session} isStaff isLoading={false} error={null} onRetry={() => {}} onEnter={() => {}} />)
  expect(screen.queryByRole('button', { name: 'Start session' })).not.toBeInTheDocument()
  expect(screen.queryByText('The session has not started')).not.toBeInTheDocument()
})

const entries = [testEntry(1, { student_id: 'me', status: fromNewerServer, grade: fromNewerServer })]
const view = {
  status: 'connected', userId: 'me', circleId: 'c', sessionId: 'x', isModerator: false, asked: new Set(), participants: [{ user_id: 'a', display_name: 'Ali', role: fromNewerServer, is_currently_present: true, hand_raised_at: null }],
  queue: { status: 'ready', queue: testQueue({ round_type: fromNewerServer, entries }), optOut: null, gradingEntryId: null },
} as unknown as LiveView

it('shows a turn of unknown values in the room', () => {
  const { unmount } = show(<StudentTurnPanel view={view} due={null} />)
  expect(screen.getByText('Student 1')).toBeInTheDocument()
  unmount()
  show(<StaffTurnPanel view={{ ...view, isModerator: true }} due={{ range: null, isLoading: false, retry: null }} />)
  expect(screen.getByText('Student 1')).toBeInTheDocument()
})

it('lists a person of an unknown role in the room', () => {
  show(<PeoplePanel view={view} />)
  expect(screen.getByText('Unknown')).toBeInTheDocument()
})
