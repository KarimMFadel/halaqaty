import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { useState } from 'react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { api } from '@/api/client'
import { LocaleProvider } from '@/i18n/locale'
import { OccurrenceDialog } from './OccurrenceDialog'
import { StartAndDuration } from './PlanFields'
import type { Schedule } from './queries'
import { ScheduleDialog } from './ScheduleDialog'

vi.mock('@/auth/store', async (original) => ({ ...(await original<object>()), useUser: () => ({ id: 'u', timezone: 'Africa/Cairo' }) }))

let sent: { start: string; duration: string | null }

function Form({ isReplacement, ...initial }: { start: string; duration: string | null; isReplacement?: boolean }) {
  const [form, setForm] = useState(initial)
  sent = form
  return <StartAndDuration {...form} isReplacement={isReplacement} attempts={0} onStart={(start) => setForm({ ...form, start })} onDuration={(duration) => setForm({ ...form, duration })} />
}
const show = (language: 'ar' | 'en', start: string, duration: string | null, isReplacement = false) => {
  localStorage.setItem('halaqaty_profile_language', language)
  return render(<LocaleProvider><Form {...{ start, duration, isReplacement }} /></LocaleProvider>)
}
const texts = () => document.body.textContent?.replaceAll('\u00A0', ' ')

describe('start and duration', () => {
  beforeEach(() => localStorage.clear())

  it('takes a ready duration and says when the plan ends', async () => {
    show('en', '23:30', '60')
    expect(texts()).toContain('Ends at 12:30 AM the next day')
    await userEvent.selectOptions(screen.getByLabelText('Duration'), '1.5 hours')
    expect(sent.duration).toBe('90')
    expect(texts()).toContain('Ends at 1:00 AM the next day')
    expect(screen.queryByLabelText('Duration in minutes')).toBeNull()
  })

  it('takes a typed duration, also in Arabic digits', async () => {
    show('ar', '18:00', '60')
    await userEvent.selectOptions(screen.getByLabelText('المدة'), 'مدة أخرى')
    expect(sent.duration).toBe('60')
    const minutes = screen.getByLabelText('المدة بالدقائق')
    await userEvent.clear(minutes)
    expect(texts()).not.toContain('تنتهي')
    await userEvent.type(minutes, '٣٠')
    // A ready number does not close the field.
    expect(screen.getByLabelText('المدة بالدقائق')).toHaveValue('30')
    expect(texts()).toContain('تنتهي الساعة 6:30 م')
  })

  it.each([['2880', 'بعد يومين'], ['4320', 'بعد 3 أيام'], ['44640', 'بعد 31 يوماً']])('opens a stored %s minutes as typed', (duration, later) => {
    show('ar', '18:00', duration)
    expect(screen.getByLabelText('المدة بالدقائق')).toHaveValue(duration)
    expect(texts()).toContain(later)
  })

  it('leaves the times of one session until they are chosen', async () => {
    show('en', '', null, true)
    const duration = screen.getByLabelText('New duration')
    expect(duration).toHaveDisplayValue('No change')
    await userEvent.selectOptions(duration, 'Other')
    expect(sent.duration).toBe('')
    await userEvent.selectOptions(duration, 'No change')
    expect(sent.duration).toBeNull()
  })
})

describe('the forms that use them', () => {
  const schedule = {
    id: 's', circle_id: 'c', version: 2, occurrence_versions: {},
    plan: { mode: 'interval', title: 'Circle Session', anchor_local_date: '2026-10-06', local_start_time: '23:00', local_end_time: '00:15', duration_minutes: 75, timezone: 'Africa/Cairo', interval_count: 1, interval_unit: 'day' },
  } as unknown as Schedule
  const patch = vi.spyOn(api, 'PATCH')
  const sentBody = () => (patch.mock.calls[0]?.[1] as unknown as { body: Record<string, unknown> }).body
  const open = (dialog: React.ReactNode) => {
    localStorage.setItem('halaqaty_profile_language', 'en')
    render(<QueryClientProvider client={new QueryClient()}><LocaleProvider>{dialog}</LocaleProvider></QueryClientProvider>)
  }
  const press = (name: string) => userEvent.click(screen.getByText(name))

  beforeEach(() => {
    HTMLDialogElement.prototype.showModal = vi.fn(function (this: HTMLDialogElement) { this.open = true })
    HTMLDialogElement.prototype.close = vi.fn()
    patch.mockReset().mockResolvedValue({ data: {}, response: new Response() } as never)
  })

  it('shows a refused duration after every try, then sends the calculated end', async () => {
    open(<ScheduleDialog circleId="c" editing={schedule} onClose={vi.fn()} />)
    const minutes = screen.getByLabelText('Duration in minutes')
    await userEvent.clear(minutes)
    for (let attempt = 0; attempt < 2; attempt++) {
      await press('Save schedule')
      expect(minutes).toHaveFocus()
      expect(minutes).toHaveAccessibleDescription(/1 minute to 31 days/)
    }
    expect(patch).not.toHaveBeenCalled()
    await userEvent.type(minutes, '150')
    await press('Save schedule')
    await waitFor(() => expect(patch).toHaveBeenCalled())
    expect(sentBody().plan).toMatchObject({ local_start_time: '23:00', local_end_time: '01:30', duration_minutes: 150 })
  })

  it('brings a missing start into view', async () => {
    open(<ScheduleDialog circleId="c" editing={schedule} onClose={vi.fn()} />)
    await userEvent.clear(screen.getByLabelText('Start'))
    await press('Save schedule')
    expect(screen.getByLabelText('Start')).toHaveFocus()
    expect(patch).not.toHaveBeenCalled()
  })

  it('cancels one session without the times chosen before', async () => {
    open(<OccurrenceDialog circleId="c" schedule={schedule} onClose={vi.fn()} />)
    await userEvent.selectOptions(screen.getByLabelText('New duration'), '1.5 hours')
    await press('Apply')
    expect(texts()).toContain('Pick both a new start and a new duration')
    expect(patch).not.toHaveBeenCalled()
    await press('Cancel this occurrence')
    await press('Apply')
    await waitFor(() => expect(patch).toHaveBeenCalled())
    expect(sentBody()).toEqual({ expected_series_version: 2, expected_occurrence_version: 0, cancelled: true, confirm_overlaps: false })
  })
})
