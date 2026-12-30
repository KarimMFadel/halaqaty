import { describe, expect, it } from 'vitest'
import { ApiError } from '@/api/errors'
import { canCloseFor, decisionsFor, explanationLength, fits, isReportOutdated, type StaffReport } from './rules'

const message = (deleted: boolean): StaffReport['message'] => ({ id: 'm', type: 'text', content: 'x', sent_at: '2026-12-30T10:00:00Z', deleted, media_url: null, file_name: null, mime_type: null })

describe('closing an account', () => {
  it('needs a serious reason or a repeat after a warning', () => {
    const first = { can_warn: true, can_close_for_repeat: false }
    expect(canCloseFor(first, 'spam')).toBe(false)
    expect(canCloseFor(first, 'threats')).toBe(true)
    expect(canCloseFor(first, null)).toBe(false)
    expect(canCloseFor({ ...first, can_close_for_repeat: true }, 'spam')).toBe(true)
  })
  it('is never offered for app staff or a closed account', () =>
    expect(canCloseFor({ can_warn: false, can_close_for_repeat: true }, 'child_safety')).toBe(false))
})

describe('the decisions of a report', () => {
  it('leave removing the message to the breach form while a breach can be confirmed', () =>
    expect(decisionsFor({ outcome: null, can_warn: true, message: message(false) })).toEqual({ breach: true, dismiss: true, remove: false }))
  it('offer removing the message when the person cannot be warned, or after the decision', () => {
    expect(decisionsFor({ outcome: null, can_warn: false, message: message(false) })).toEqual({ breach: false, dismiss: true, remove: true })
    expect(decisionsFor({ outcome: 'warned', can_warn: true, message: message(false) })).toEqual({ breach: false, dismiss: false, remove: true })
  })
  it('end once the message is gone', () =>
    expect(decisionsFor({ outcome: 'removed', can_warn: true, message: message(true) })).toEqual({ breach: false, dismiss: false, remove: false }))
})

it('counts written text in code points without the spaces around it', () => {
  expect(fits('  123456789 ', explanationLength)).toBe(false)
  expect(fits('😀'.repeat(500), explanationLength)).toBe(true)
  expect(fits('a'.repeat(501), explanationLength)).toBe(false)
})

it('reads the report again only when it changed', () => {
  expect(isReportOutdated(new ApiError(409, { error: { code: 'ERR_REPORT_REVIEWED' } }))).toBe(true)
  expect(isReportOutdated(new ApiError(404, null))).toBe(true)
  expect(isReportOutdated(new ApiError(422, null))).toBe(false)
  expect(isReportOutdated(new ApiError(0, null))).toBe(false)
})
