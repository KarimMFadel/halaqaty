import { describe, expect, it } from 'vitest'
import { destinationOf, type Notification } from './destination'
import { groupSettings, noticeOf } from './notices'
import { badgeText, unreadText } from './unreadText'
import { withChange } from './useSavePreferences'

const pathOf = (type: Notification['type'], source: Notification['source_ref']['type']) => destinationOf({ type, source_ref: { type: source, id: 'x' } })?.path

describe('where a notice leads', () => {
  it.each([
    ['circle_invitation', 'invitation', '/my-invitations'],
    ['circle_join_resolved', 'circle', '/circles'],
    ['grade_posted', 'recitation_log', '/progress/recitations/x'],
    ['excuse_requested', 'excuse_request', '/excuses/x'],
    ['excuse_decided', 'excuse_request', '/excuses/x'],
    ['ownership_transfer_requested', 'ownership_transfer', '/ownership-requests/x'],
    ['ownership_transfer_decided', 'ownership_transfer', '/account-closure'],
    ['circle_join_requested', 'circle', '/circles/x/requests'],
    ['circle_archived', 'circle', '/circles/x'],
    ['circle_takeover_available', 'circle', '/circles/x'],
    ['circle_reopened', 'circle', '/circles/x'],
    ['report_received', 'report', '/staff/reports/x'],
    ['account_warning', 'account_action', '/warnings'],
  ] as const)('%s opens its page', (type, source, path) => expect(pathOf(type, source)).toBe(path))
  it('is nowhere for a notice that only informs or names another record', () => {
    expect(pathOf('session_started', 'session')).toBeUndefined()
    expect(pathOf('private_message', 'message')).toBeUndefined()
    expect(pathOf('grade_posted', 'session')).toBeUndefined()
  })
})

it('keeps the sent text of a type this version does not know', () => {
  const sent = { type: 'new_thing' as Notification['type'], title: 'New', body: 'Thing' }
  expect(noticeOf(sent)).toMatchObject({ title: ['New', 'New'], body: ['Thing', 'Thing'] })
})

it('groups the settings, hides those of staff and keeps unknown ones', () => {
  const groups = groupSettings((['private_message', 'report_received', 'new_thing', 'session_started'] as Notification['type'][]).map((type) => ({ type })))
  expect(groups.map(({ title, settings }) => [title[1], settings.map(({ type }) => type)])).toEqual([
    ['Sessions and excuses', ['session_started']],
    ['Messages', ['private_message']],
    ['Other', ['new_thing']],
  ])
})

it('counts the unread notices', () => {
  expect([1, 99, 100].map(badgeText)).toEqual(['1', '99', '99+'])
  expect([1, 2, 5, 12, 100].map((count) => unreadText(count)[0])).toEqual([
    'إشعار واحد غير مقروء', 'إشعاران غير مقروءين', '5 إشعارات غير مقروءة', '12 إشعارًا غير مقروء', '100 إشعار غير مقروء',
  ])
})

it('changes only the setting that was touched', () => {
  const setting = { configurable: true, default_enabled: true, enabled: true }
  const before = { types: [{ type: 'session_started' as const, ...setting }, { type: 'session_ended' as const, ...setting }], quiet_hours: { enabled: false, start_local: '22:00', end_local: '07:00', timezone: 'Africa/Cairo' } }
  const after = withChange(before, { types: [{ type: 'session_ended', enabled: false }] })
  expect(after.types.map(({ enabled }) => enabled)).toEqual([true, false])
  expect(after.quiet_hours).toEqual(before.quiet_hours)
})
