import { useState, type FormEvent, type ReactNode } from 'react'
import type { Schema } from '@/api/client'
import { ApiError, errorText, fieldErrorText } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { Button, Checkbox, SelectField, TextArea, TextField } from '@/ui'
import { approvalHint, approvalTitle, audienceText, languageText, needsApproval, type Audience } from './labels'
import type { Circle } from './useCircle'

type Settings = Required<Pick<Schema<'UpdateCircleRequest'>, 'name' | 'description' | 'rules' | 'max_capacity' | 'is_private' | 'gender_restriction' | 'language' | 'join_policy'>>

const smallestCapacity = 2
const largestCapacity = 30

const fieldsOf = (circle?: Circle) => ({
  name: circle?.name ?? '',
  description: circle?.description ?? '',
  rules: circle?.rules ?? '',
  capacity: String(Math.min(Math.max(circle?.max_capacity ?? largestCapacity, smallestCapacity), largestCapacity)),
  isPrivate: circle?.is_private ?? false,
  audience: (circle?.gender_restriction ?? 'unspecified') as Audience,
  language: circle?.language ?? 'ar',
  asksFirst: circle ? needsApproval(circle) : false,
})

interface CircleFormProps {
  circle?: Circle
  submitLabel: string
  busy: boolean
  error: unknown
  /** More fields, shown after the shared ones. */
  children?: ReactNode
  onSubmit: (settings: Settings) => void
}

/** The settings of a circle, new or existing. */
export function CircleForm({ circle, submitLabel, busy, error, children, onSubmit }: CircleFormProps) {
  const { t, pick } = useLocale()
  const [fields, setFields] = useState(() => fieldsOf(circle))
  const [isChecked, setChecked] = useState(false)
  const set = (change: Partial<typeof fields>) => setFields({ ...fields, ...change })

  const name = fields.name.trim()
  const capacity = Number(fields.capacity)
  const isNameWrong = [...name].length < 2
  const isCapacityWrong = !Number.isInteger(capacity) || capacity < smallestCapacity || capacity > largestCapacity
  const refused = (field: string) => {
    const text = fieldErrorText(error, field)
    return text && pick(text)
  }
  const nameError = name ? t('اسم الحلقة حرفان على الأقل', 'Use at least 2 characters') : t('اسم الحلقة مطلوب', 'Circle name is required')
  const hasFieldErrors = error instanceof ApiError && Object.keys(error.fields).length > 0

  const submit = (event: FormEvent) => {
    event.preventDefault()
    setChecked(true)
    if (isNameWrong || isCapacityWrong) return
    onSubmit({
      name,
      description: fields.description.trim() || null,
      rules: fields.rules.trim() || null,
      max_capacity: capacity,
      is_private: fields.isPrivate,
      gender_restriction: fields.audience,
      language: fields.language,
      // Unchanged, it is sent back as it came, also when this version does not know it.
      join_policy: circle?.join_policy && fields.asksFirst === needsApproval(circle) ? circle.join_policy : fields.asksFirst ? 'approval' : 'open',
    })
  }
  return (
    <form noValidate onSubmit={submit} className="flex flex-col gap-5">
      <TextField label={t('اسم الحلقة', 'Circle name')} required maxLength={100} value={fields.name} onChange={(event) => set({ name: event.target.value })} error={isChecked && isNameWrong ? nameError : refused('name')} />
      <TextArea label={t('الوصف', 'Description')} maxLength={500} value={fields.description} onChange={(event) => set({ description: event.target.value })} error={refused('description')} />
      <TextArea label={t('قواعد الحلقة', 'Circle rules')} maxLength={1000} rows={4} value={fields.rules} onChange={(event) => set({ rules: event.target.value })} error={refused('rules')} />
      <div className="grid gap-5 sm:grid-cols-3">
        <TextField label={t('السعة القصوى (2–30)', 'Maximum capacity (2–30)')} type="number" min={smallestCapacity} max={largestCapacity} value={fields.capacity} onChange={(event) => set({ capacity: event.target.value })} error={isChecked && isCapacityWrong ? t('السعة بين 2 و30', 'Capacity must be 2–30') : refused('max_capacity')} />
        <SelectField label={t('الفئة المستهدفة', 'Audience')} value={fields.audience} onChange={(event) => set({ audience: event.target.value as Audience })} error={refused('gender_restriction')}>
          {[...new Set([...Object.keys(audienceText) as Audience[], fields.audience])].map((value) => <option key={value} value={value}>{pick(audienceText[value])}</option>)}
        </SelectField>
        <SelectField label={t('لغة الحلقة', 'Circle language')} value={fields.language} onChange={(event) => set({ language: event.target.value })} error={refused('language')}>
          {[...new Set(['ar', 'en', fields.language])].map((code) => <option key={code} value={code}>{pick(languageText(code))}</option>)}
        </SelectField>
      </div>
      <div>
        <Checkbox checked={fields.isPrivate} onChange={(event) => set({ isPrivate: event.target.checked })} label={<OptionText title={t('حلقة خاصة', 'Private circle')} hint={t('لا تظهر في البحث عن الحلقات', 'Not listed when people look for circles')} />} />
        <Checkbox checked={fields.asksFirst} onChange={(event) => set({ asksFirst: event.target.checked })} label={<OptionText title={pick(approvalTitle)} hint={pick(approvalHint)} />} />
      </div>
      {children}
      {error != null && !hasFieldErrors && <p role="alert" className="text-danger">{pick(errorText(error))}</p>}
      <div><Button type="submit" busy={busy} className="w-full sm:w-auto">{submitLabel}</Button></div>
    </form>
  )
}

export const OptionText = ({ title, hint }: { title: string; hint: string }) => (
  <span className="block py-2"><span className="block font-semibold">{title}</span><span className="block text-sm text-muted">{hint}</span></span>
)
