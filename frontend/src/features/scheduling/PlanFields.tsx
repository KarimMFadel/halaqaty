import type { ReactNode } from 'react'
import { useLocale, type Text } from '@/i18n/locale'
import { TextField } from '@/ui'
import { TimeZoneField } from '@/ui/TimeZoneField'
import { withClock, type TimesForm } from './schedulePlan'

interface PlanTimesProps<Form extends TimesForm> {
  form: Form
  onChange: (form: Form) => void
  errors?: Partial<Record<keyof TimesForm, Text>>
}

/** Start, end, duration and planning time zone: the same in both plan forms. */
export function PlanTimes<Form extends TimesForm>({ form, onChange, errors = {} }: PlanTimesProps<Form>) {
  const { t, pick } = useLocale()
  const errorOf = (field: keyof TimesForm) => errors[field] && pick(errors[field])
  return (
    <>
      <div className="grid grid-cols-2 gap-3">
        <TextField type="time" label={t('البداية', 'Start')} value={form.start} onChange={(event) => onChange(withClock(form, { start: event.target.value }))} error={errorOf('start')} />
        <TextField type="time" label={t('النهاية', 'End')} value={form.end} onChange={(event) => onChange(withClock(form, { end: event.target.value }))} error={errorOf('end')} />
      </div>
      <TextField inputMode="numeric" label={t('المدة (بالدقائق)', 'Duration (minutes)')} value={form.duration} onChange={(event) => onChange({ ...form, duration: event.target.value.trim() })} error={errorOf('duration')} />
      <TimeZoneField value={form.timezone} onChange={(timezone) => onChange({ ...form, timezone })} />
    </>
  )
}

export function FormError({ children }: { children: ReactNode }) {
  return <p role="alert" className="text-danger">{children}</p>
}
