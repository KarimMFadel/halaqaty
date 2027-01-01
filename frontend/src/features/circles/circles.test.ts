import { describe, expect, it } from 'vitest'
import { ApiError } from '@/api/errors'
import type { Schema } from '@/api/client'
import { isAccessLost, joinErrorText, staffErrorText } from './circleErrors'
import { isWaitingRequest, readInvite, type JoinAnswer } from './invite'
import { monthAfter, nextSession, type CalendarItem } from './nextSession'
import { canChangeRole, canOpenDirectChat, canRemoveMember, circleTabs } from './roleRules'
import { fromNewerServer } from '@/test/show'
import { isStaffRole, type CircleRole } from './useCircle'

const conflict = (message: string) => new ApiError(409, { error: { code: 'ERR_CONFLICT', message } })

describe('reading an invite', () => {
  it.each([
    ['a new code in small letters', ' hlq-7x2kabcdefgh ', 'HLQ-7X2KABCDEFGH'],
    ['an old short code', 'HLQ-7X2K', 'HLQ-7X2K'],
    ['an app link', 'https://halaqaty.app/join/HLQ-7X2KABCDEFGH', 'HLQ-7X2KABCDEFGH'],
    ['a link of this site', `${location.origin}/app/join/hlq-7x2k`, 'HLQ-7X2K'],
    ['a letter codes never use', 'HLQ-7X2O', null],
    ['a code of another length', 'HLQ-7X2KAB', null],
    ['a link of another site', 'https://example.com/join/HLQ-7X2K', null],
    ['nothing', '', null],
  ])('takes %s', (_, typed, code) => expect(readInvite(typed)).toBe(code))
})

describe('the outcome of joining', () => {
  it('tells a waiting request from a membership', () => {
    expect(isWaitingRequest({ requester_user_id: 'u', circle_id: 'c' } as JoinAnswer)).toBe(true)
    expect(isWaitingRequest({ id: 'c', invite_code: 'HLQ-7X2K' } as JoinAnswer)).toBe(false)
  })

  it('explains a missing circle by the way the person came', () => {
    const missing = new ApiError(404, { error: { code: 'ERR_NOT_FOUND', message: 'circle not found' } })
    expect(joinErrorText(missing, 'link')[1]).toBe('The invite link is invalid')
    expect(joinErrorText(missing, 'public')[1]).toBe('This circle is no longer available')
  })

  it('names who has too many circles', () => {
    const limit = conflict('user has reached the maximum of 10 circles')
    expect(joinErrorText(limit, 'link')[1]).toBe('You cannot join more than 10 circles')
    expect(staffErrorText(limit)[1]).toBe('This person is already in 10 circles')
  })

  it('never shows words of the server', () => {
    expect(joinErrorText(conflict('some new refusal'), 'link')[1]).toBe('Something went wrong. Please try again.')
  })

  it('treats only a refusal or a missing circle as lost access', () => {
    expect([403, 404, 500, 0].map((status) => isAccessLost(new ApiError(status, null)))).toEqual([true, true, false, false])
  })
})

describe('roles', () => {
  const viewer = (role: CircleRole, isArchived = false) => ({ userId: 'me', role, isArchived })
  const other = (role: CircleRole) => ({ user_id: 'other', role })

  it('opens direct chat only between a student and staff', () => {
    expect(canOpenDirectChat(viewer('student'), other('teacher'))).toBe(true)
    expect(canOpenDirectChat(viewer('supervisor'), other('student'))).toBe(true)
    expect(canOpenDirectChat(viewer('student'), other('student'))).toBe(false)
    expect(canOpenDirectChat(viewer('teacher'), other('supervisor'))).toBe(false)
    expect(canOpenDirectChat(viewer('teacher', true), other('student'))).toBe(false)
  })

  it('lets staff change roles and only teachers remove, never on themselves', () => {
    expect(canChangeRole(viewer('supervisor'), other('teacher'))).toBe(true)
    expect(canChangeRole(viewer('student'), other('student'))).toBe(false)
    expect(canChangeRole(viewer('teacher'), { user_id: 'me', role: 'teacher' })).toBe(false)
    expect(canRemoveMember(viewer('teacher'), other('student'))).toBe(true)
    expect(canRemoveMember(viewer('supervisor'), other('student'))).toBe(false)
    expect(canRemoveMember(viewer('teacher', true), other('student'))).toBe(false)
  })

  it('shows each role its own pages', () => {
    const shared = ['overview', 'sessions', 'schedule', 'chat', 'members']
    expect(circleTabs('student', false)).toEqual([...shared, 'invitations'])
    expect(circleTabs('supervisor', false)).toEqual([...shared, 'progress', 'excuses', 'invitations', 'requests'])
    expect(circleTabs('teacher', false)).toEqual([...shared, 'progress', 'excuses', 'invitations', 'requests', 'manage'])
    expect(circleTabs('teacher', true)).toEqual([...shared, 'progress', 'excuses'])
    expect(circleTabs('student', true)).toEqual(shared)
  })

  it('gives a role this version does not know no more than a student has', () => {
    const unknown = viewer(fromNewerServer)
    expect(isStaffRole(fromNewerServer)).toBe(false)
    expect(circleTabs(fromNewerServer, false)).toEqual(circleTabs('student', false))
    expect(canChangeRole(unknown, other('student'))).toBe(false)
    expect(canRemoveMember(unknown, other('student'))).toBe(false)
    expect(canOpenDirectChat(unknown, other('student'))).toBe(false)
  })

  it('offers no change of a role it does not know, and no private chat with that person', () => {
    expect(canChangeRole(viewer('teacher'), other(fromNewerServer))).toBe(false)
    for (const role of ['teacher', 'student'] as const) expect(canOpenDirectChat(viewer(role), other(fromNewerServer))).toBe(false)
  })
})

describe('the next session', () => {
  const item = (starts_at: string, state: Schema<'CalendarItem'>['state'] = 'scheduled') => ({ starts_at, state }) as CalendarItem
  const now = new Date('2026-12-30T10:00:00Z')

  it('is the earliest planned one that has not started', () => {
    const items = [item('2026-12-31T10:00:00Z'), item('2026-12-30T12:00:00Z', 'cancelled'), item('2026-12-30T18:00:00Z'), item('2026-12-30T09:00:00Z')]
    expect(nextSession(items, now)?.starts_at).toBe('2026-12-30T18:00:00Z')
    expect(nextSession([item('2026-12-30T10:00:00Z')], now)).toBeNull()
  })

  it('looks into the next year after December', () => {
    expect([monthAfter('2026-12'), monthAfter('2026-09')]).toEqual(['2027-01', '2026-10'])
  })
})
