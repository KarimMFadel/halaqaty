import { useId } from 'react'
import { useLocale } from '@/i18n/locale'
import { Button, SelectField } from '@/ui'
import { dayCount, firstBirthYear, isEmptyDate, withMonthOrYear, type BirthDateParts } from './birthDate'

const countTo = (count: number) => Array.from({ length: count }, (_, index) => index + 1)

interface BirthDateFieldProps {
  parts: BirthDateParts
  onChange: (parts: BirthDateParts) => void
  /** The year already stored; missing until the first completion, when the date is required. */
  savedYear?: number | null
  error?: string | null
}

/**
 * The date of birth as three lists (OQ-069). The server keeps only the year,
 * so a saved account sees its year and may leave the date empty. Years under
 * 13 are offered like any other, so nobody learns to give a false one.
 */
export function BirthDateField({ parts, onChange, savedYear, error }: BirthDateFieldProps) {
  const { t, language } = useLocale()
  const id = useId()
  const monthName = (month: number) => new Intl.DateTimeFormat(language === 'ar' ? 'ar-EG' : 'en-US', { month: 'long', timeZone: 'UTC' }).format(Date.UTC(2000, month - 1))
  const { day, month, year, lostDay } = parts
  const thisYear = new Date().getUTCFullYear()

  let message = error
  if (lostDay && month) {
    // Only February changes with the year.
    const when = month === 2 && year ? `${monthName(month)} ${year}` : monthName(month)
    message = t(`لا يوجد يوم ${lostDay} في ${when}. اختر اليوم من جديد.`, `${when} has no day ${lostDay}. Choose the day again.`)
  }
  // A complete date can only be wrong as a whole.
  const isWrong = (part?: number) => Boolean(message) && (!part || Boolean(day && month && year))
  const chosen = (value: string) => (value ? Number(value) : undefined)
  const part = (value?: number) => ({ value: value ?? '', 'aria-invalid': isWrong(value) || undefined, 'aria-describedby': message ? `${id}-error` : undefined })
  return (
    <fieldset className="min-w-0">
      <legend className="mb-1.5 text-sm font-semibold">{t('تاريخ الميلاد', 'Date of birth')}</legend>
      <div className="grid grid-cols-[4fr_6fr_5fr] gap-2">
        <SelectField label={t('اليوم', 'Day')} {...part(day)} onChange={(event) => onChange({ day: chosen(event.target.value), month, year })}>
          <option value="">—</option>
          {countTo(dayCount(parts)).map((number) => <option key={number}>{number}</option>)}
        </SelectField>
        <SelectField label={t('الشهر', 'Month')} {...part(month)} onChange={(event) => onChange(withMonthOrYear(parts, { month: chosen(event.target.value) }))}>
          <option value="">—</option>
          {countTo(12).map((number) => <option key={number} value={number}>{monthName(number)}</option>)}
        </SelectField>
        <SelectField label={t('السنة', 'Year')} {...part(year)} onChange={(event) => onChange(withMonthOrYear(parts, { year: chosen(event.target.value) }))}>
          <option value="">—</option>
          {countTo(thisYear - firstBirthYear + 1).map((back) => <option key={back}>{thisYear + 1 - back}</option>)}
        </SelectField>
      </div>
      {message
        ? <p id={`${id}-error`} role="alert" className="mt-1.5 text-sm text-danger">{message}</p>
        : savedYear && (
          <p className="mt-1.5 text-sm text-muted">
            {t(`سنة الميلاد المحفوظة ${savedYear}. اترك التاريخ فارغًا لتبقى كما هي.`, `Saved year of birth: ${savedYear}. Leave the date empty to keep it.`)}
          </p>
        )}
      {savedYear && !isEmptyDate(parts) && <Button variant="text" onClick={() => onChange({})}>{t('مسح التاريخ', 'Clear the date')}</Button>}
    </fieldset>
  )
}

