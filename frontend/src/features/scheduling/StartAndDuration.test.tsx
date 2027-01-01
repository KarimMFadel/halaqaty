import { render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { useState } from 'react'
import { beforeEach, describe, expect, it } from 'vitest'
import { LocaleProvider } from '@/i18n/locale'
import { StartAndDuration } from './PlanFields'

let sent: { start: string; duration: string | null }

function Form({ isReplacement, ...initial }: { start: string; duration: string | null; isReplacement?: boolean }) {
  const [form, setForm] = useState(initial)
  sent = form
  return <StartAndDuration {...form} isReplacement={isReplacement} onStart={(start) => setForm({ ...form, start })} onDuration={(duration) => setForm({ ...form, duration })} />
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
