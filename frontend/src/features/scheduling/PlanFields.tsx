import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useLocale, type Text } from '@/i18n/locale'
import { arabicCounted } from '@/lib/arabicCount'
import { clockTime } from '@/lib/dates'
import { SelectField, TextField } from '@/ui'
import { TimeZoneField } from '@/ui/TimeZoneField'
import { clockMinutes } from './localDates'
import { isDuration, type TimesForm } from './schedulePlan'

interface PlanTimesProps<Form extends TimesForm> {
  form: Form
  onChange: (form: Form) => void
  errors?: Partial<Record<keyof TimesForm, Text>>
}

/** Start, duration and planning time zone: the same in both plan forms. */
export function PlanTimes<Form extends TimesForm>({ form, onChange, errors }: PlanTimesProps<Form>) {
  return (
    <>
      <StartAndDuration start={form.start} duration={form.duration} onStart={(start) => onChange({ ...form, start })} onDuration={(duration) => onChange({ ...form, duration: duration ?? '' })} errors={errors} />
      <TimeZoneField value={form.timezone} onChange={(timezone) => onChange({ ...form, timezone })} />
    </>
  )
}

/** The ready durations in minutes, as in the mobile app. Any other length is typed. */
const readyDurations: [minutes: string, name: Text][] = [
  ['30', ['30 دقيقة', '30 minutes']],
  ['45', ['45 دقيقة', '45 minutes']],
  ['60', ['ساعة', '1 hour']],
  ['90', ['ساعة ونصف', '1.5 hours']],
  ['120', ['ساعتان', '2 hours']],
  ['180', ['3 ساعات', '3 hours']],
]
const typed = 'typed'

interface StartAndDurationProps {
  start: string
  /** Minutes as typed, or null while a replacement keeps the length it has. */
  duration: string | null
  onStart: (start: string) => void
  onDuration: (duration: string | null) => void
  /** The fields replace the times of one planned session, and may stay as they are. */
  isReplacement?: boolean
  errors?: Partial<Record<'start' | 'duration', Text>>
}

/** The start time and the duration of a plan in one row, with the end time they give below it. */
export function StartAndDuration({ start, duration, onStart, onDuration, isReplacement, errors = {} }: StartAndDurationProps) {
  const { t, pick, language } = useLocale()
  // Stays on while a ready number such as 60 is typed.
  const [isTyped, setTyped] = useState(() => duration !== null && !readyDurations.some(([minutes]) => minutes === duration))
  const minutesField = useRef<HTMLDivElement>(null)
  const durationError = errors.duration && pick(errors.duration)
  // Brings the refused number back into view.
  useEffect(() => {
    if (durationError) minutesField.current?.querySelector('input')?.focus()
  }, [durationError])

  const choose = (value: string) => {
    setTyped(value === typed)
    onDuration(value === typed ? (duration ?? '') : value || null)
  }
  const from = clockMinutes(start)
  return (
    <div className="flex flex-col gap-3">
      {/* Large text or a very narrow screen puts one under the other. */}
      <div className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,8rem),1fr))] gap-3">
        <TextField type="time" label={isReplacement ? t('بداية جديدة', 'New start') : t('البداية', 'Start')} value={start} onChange={(event) => onStart(event.target.value)} error={errors.start && pick(errors.start)} />
        <SelectField label={isReplacement ? t('مدة جديدة', 'New duration') : t('المدة', 'Duration')} value={isTyped ? typed : (duration ?? '')} onChange={(event) => choose(event.target.value)}>
          {isReplacement && <option value="">{t('بدون تغيير', 'No change')}</option>}
          {readyDurations.map(([minutes, name]) => <option key={minutes} value={minutes}>{pick(name)}</option>)}
          <option value={typed}>{t('مدة أخرى', 'Other')}</option>
        </SelectField>
      </div>
      {isTyped && (
        <div ref={minutesField}>
          <TextField inputMode="numeric" autoComplete="off" label={t('المدة بالدقائق', 'Duration in minutes')} value={duration ?? ''} onChange={(event) => onDuration(asciiDigits(event.target.value).trim())} error={durationError} />
        </div>
      )}
      {/* Silent while the number is typed. */}
      <p aria-live={isTyped ? 'off' : 'polite'} className="text-sm text-muted empty:hidden">
        {from !== null && duration !== null && isDuration(duration) && pick(endText(from + Number(duration), language))}
      </p>
    </div>
  )
}

/** Arabic keyboards type Arabic digits. */
const asciiDigits = (text: string) => text.replace(/[٠-٩۰-۹]/g, (digit) => String(digit.charCodeAt(0) & 0xf))

/** When a plan ends by the clock, counted in minutes from the midnight before it starts. */
function endText(minutes: number, language: 'ar' | 'en'): Text {
  const clock = clockTime(new Date(minutes * 60_000), language, 'UTC')
  const days = Math.floor(minutes / 1440)
  const arabic = `تنتهي الساعة ${clock}`
  const english = `Ends at ${clock}`
  if (days === 0) return [arabic, english]
  if (days === 1) return [`${arabic} في اليوم التالي`, `${english} the next day`]
  const counted = days === 2 ? 'يومين' : `${days} ${arabicCounted(days, { few: 'أيام', many: 'يوماً', other: 'يوم' })}`
  return [`${arabic} بعد ${counted}`, `${english}, ${days} days later`]
}

export function FormError({ children }: { children: ReactNode }) {
  return <p role="alert" className="text-danger">{children}</p>
}
