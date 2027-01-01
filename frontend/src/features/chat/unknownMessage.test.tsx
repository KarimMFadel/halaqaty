import { screen } from '@testing-library/react'
import { expect, it, vi } from 'vitest'
import { fromNewerServer, show } from '@/test/show'
import type { Message } from './history'
import { MessageBubble } from './MessageBubble'
import { previewOf } from './words'

vi.mock('@/auth/store', () => ({ useUser: () => ({ id: 'me', timezone: 'Africa/Cairo' }), useAuth: () => undefined, connectSession: () => {}, onSessionClosed: () => {}, privateStoragePrefix: 'private:' }))

const message = (change: Partial<Message>): Message => ({
  id: 'm', sender_id: 'me', sender_name: null, circle_id: 'c', message_type: 'text', content: 'Salam', sent_at: '2026-12-30T10:00:00Z', delivery_status: 'delivered', ...change,
})
const cannotShow = 'This version cannot show this message. Reload the page.'

it('says that it cannot show a message of an unknown type, and offers no file', () => {
  show(<MessageBubble message={message({ message_type: fromNewerServer })} isOwn actions={[]} opensUp={false} />)
  expect(screen.getByText(cannotShow)).toBeInTheDocument()
  expect(screen.queryByRole('button')).not.toBeInTheDocument()
  expect(previewOf(message({ message_type: fromNewerServer }))[1]).toBe(cannotShow)
})

it('shows a message of an unknown delivery status without a mark', () => {
  show(<MessageBubble message={message({ delivery_status: fromNewerServer })} isOwn actions={[]} opensUp={false} />)
  expect(screen.getByText('Salam')).toBeInTheDocument()
  expect(screen.queryByText(/Sent|Delivered|Read|Unknown/)).not.toBeInTheDocument()
})
