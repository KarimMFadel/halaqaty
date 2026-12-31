import { describe, expect, it } from 'vitest'
import { ApiError } from '@/api/errors'
import { canCorrect, correctionText } from './corrections'
import { canEditExcuse, isValidReason, newExcusePath, reasonLength, targetInAddress, targetOf, trimReason, type ExcuseRequest } from './excuses'
import { settleConflict } from './excuseWrites'

const request = (change: Partial<ExcuseRequest> = {}): ExcuseRequest => ({
  id: 'e', circle_id: 'c', circle_name: 'النور', session_title: null, starts_at: null, is_applicable: true, attendance_status: null,
  student_id: 's', student_name: 'يوسف', target: { session_id: 'x' }, reason: 'سفر', status: 'pending', version: 1, submitted_at: '2026-12-30T10:00:00Z', decisions: [], ...change,
})

describe('the session of an excuse', () => {
  it('is named by schedule and original date before the session', () => {
    expect(targetOf({ schedule_id: 'p', original_local_date: '2027-01-03', session_id: 'x' })).toEqual({ schedule_id: 'p', original_local_date: '2027-01-03' })
    expect(targetOf({ schedule_id: null, original_local_date: null, session_id: 'x' })).toEqual({ session_id: 'x' })
    expect(targetOf({})).toBeNull()
  })
  it('survives the address', () => {
    const target = { schedule_id: 'p', original_local_date: '2027-01-03' }
    expect(targetInAddress(new URL(newExcusePath('c', target), 'http://x').searchParams)).toEqual(target)
    expect(targetInAddress(new URLSearchParams('status=pending'))).toBeNull()
  })
})

describe('a reason', () => {
  it('is counted in code points without the spaces around it', () => {
    expect(trimReason(' \u00a0سفر\n')).toBe('سفر')
    expect(reasonLength('👨‍👩‍👧')).toBe(5)
    expect(isValidReason('ا'.repeat(500))).toBe(true)
    expect(isValidReason('ا'.repeat(501))).toBe(false)
  })
  it('must show something', () => {
    expect(isValidReason('   ')).toBe(false)
    expect(isValidReason('\u3164')).toBe(false)
    expect(isValidReason('a\0')).toBe(false)
  })
  it('can change until it is accepted or its session is gone', () => {
    expect(canEditExcuse(request())).toBe(true)
    expect(canEditExcuse(request({ status: 'rejected' }))).toBe(true)
    expect(canEditExcuse(request({ status: 'approved' }))).toBe(false)
    expect(canEditExcuse(request({ is_applicable: false }))).toBe(false)
  })
})

describe('a refused write', () => {
  const refuse = () => Promise.reject(new ApiError(409, null))
  const after = (latest: ExcuseRequest) => settleConflict(refuse, { version: 1, reload: () => Promise.resolve(latest), isDone: (found) => found.reason === 'مرض' })
  it('counts as saved when the server already holds the text', () =>
    expect(after(request({ version: 2, reason: 'مرض' }))).resolves.toMatchObject({ version: 2 }))
  it('tells another change from a closed request', async () => {
    await expect(after(request({ version: 2 }))).rejects.toMatchObject({ reason: 'conflict' })
    await expect(after(request())).rejects.toMatchObject({ reason: 'closed' })
    await expect(settleConflict(refuse, { version: 1, reload: refuse })).rejects.toMatchObject({ reason: 'conflict' })
  })
})

describe('corrections', () => {
  it('are for staff of an active circle, never on their own record', () => {
    const viewer = { id: 't', isStaff: true, isArchived: false }
    expect(canCorrect(viewer, 's')).toBe(true)
    expect(canCorrect(viewer, 't')).toBe(false)
    expect(canCorrect(viewer, null)).toBe(false)
    expect(canCorrect({ ...viewer, isArchived: true }, 's')).toBe(false)
    expect(canCorrect({ ...viewer, isStaff: false }, 's')).toBe(false)
  })
  it('translate the codes of excuse decisions', () => {
    expect(correctionText('excuse_approved')[1]).toBe('Excuse accepted')
    expect(correctionText('وصل متأخرًا')[0]).toBe('تم التصحيح: وصل متأخرًا')
  })
})
