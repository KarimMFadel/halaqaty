import { expect, it } from 'vitest'
import type { CircleMember } from '@/features/circles/useCircle'
import type { Message } from './history'
import { canDelete, canPin, canReply, isSendable } from './rules'
import { directPeople } from './useDirectPeople'

const sentAt = Date.parse('2026-01-01T10:00:00Z')
const minutes = (count: number) => sentAt + count * 60_000
const message = (sender_id: string, more: Partial<Message> = {}): Message => ({
  id: 'm', sender_id, sender_name: null, circle_id: 'c', message_type: 'text', content: 'x', sent_at: '2026-01-01T10:00:00Z', delivery_status: 'delivered', ...more,
})

it('lets a person delete their own message for ten minutes only', () => {
  const student = { myId: 'me', role: 'student', readOnly: false } as const
  expect(canDelete(message('me'), student, minutes(10))).toBe(true)
  expect(canDelete(message('me'), student, minutes(11))).toBe(false)
  expect(canDelete(message('other'), student, minutes(1))).toBe(false)
})

it('lets the teacher delete any message, a supervisor only their own', () => {
  expect(canDelete(message('other'), { myId: 'me', role: 'teacher', readOnly: false }, minutes(99))).toBe(true)
  expect(canDelete(message('other'), { myId: 'me', role: 'supervisor', readOnly: false }, minutes(1))).toBe(false)
})

it('offers pinning to staff only', () => {
  expect((['teacher', 'supervisor', 'student'] as const).map((role) => canPin(message('x'), { myId: 'me', role, readOnly: false }))).toEqual([true, true, false])
})

it('allows nothing in an archived circle or on a deleted message', () => {
  const archived = { myId: 'me', role: 'teacher', readOnly: true } as const
  const teacher = { ...archived, readOnly: false }
  const gone = message('me', { deleted_at: '2026-01-01T10:01:00Z' })
  for (const allows of [canDelete, canPin, canReply]) {
    expect(allows(message('me'), archived)).toBe(false)
    expect(allows(gone, teacher)).toBe(false)
  }
})

it('counts characters as the server does', () => {
  expect(isSendable('  ')).toBe(false)
  expect(isSendable('😀'.repeat(4000))).toBe(true)
  expect(isSendable('a'.repeat(4001))).toBe(false)
})

it('lists each person I may write to once, never a student for a student', () => {
  const member = (user_id: string, role: CircleMember['role']) => ({ user_id, display_name: user_id, role }) as CircleMember
  const asStudent = [member('me', 'student'), member('t', 'teacher'), member('s', 'student'), member('v', 'supervisor')]
  const asTeacher = [member('me', 'teacher'), member('s', 'student'), member('v', 'supervisor')]
  expect(directPeople([asStudent], 'me').map(({ userId }) => userId)).toEqual(['t', 'v'])
  expect(directPeople([asStudent, asStudent, asTeacher], 'me').map(({ userId }) => userId)).toEqual(['s', 't', 'v'])
})
