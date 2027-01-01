import { useQueryClient } from '@tanstack/react-query'
import { CalendarPlus, X } from 'lucide-react'
import { useState } from 'react'
import { api, unwrap } from '@/api/client'
import { Segments } from '@/features/progress/parts'
import { useLocale, type Text } from '@/i18n/locale'
import { fullDate } from '@/lib/dates'
import { useViewerTimeZone } from '@/lib/useDateTexts'
import { useRetryKey } from '@/lib/useRetryKey'
import { Button, cx, Dialog, TextField, toast } from '@/ui'
import { asUtcNoon } from './localDates'
import { weekOrder } from './monthWeeks'
import { usePlanSave } from './overlaps'
import { FormError, PlanTimes } from './PlanFields'
import { scheduleErrorText } from './planErrors'
import { reloadPlans, type Schedule } from './queries'
import { changeDate, newScheduleForm, planOf, scheduleFormError, scheduleFormOf, timesErrors, todayIn, withPattern, type Plan, type ScheduleForm } from './schedulePlan'
import { weekdayName } from './weekdays'

/** Creates a recurring schedule, or changes one from today on. */
export function ScheduleDialog({ circleId, editing, onClose }: { circleId: string; editing?: Schedule; onClose: () => void }) {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const zone = useViewerTimeZone()
  const keyFor = useRetryKey()
  const [form, setForm] = useState<ScheduleForm>(() => (editing ? scheduleFormOf(editing.plan, pick) : newScheduleForm(zone)))
  const [problem, setProblem] = useState<Text | null>(null)
  const [attempts, setAttempts] = useState(0)
  const { save, isSaving, error, dialog } = usePlanSave({
    timeZone: form.timezone,
    send: (confirmation) => {
      const plan = planOf(form)
      if (!editing) {
        const body = { ...plan, ...confirmation }
        return unwrap(api.POST('/circles/{circleId}/schedules', { params: { path: { circleId }, header: { 'Idempotency-Key': keyFor(body) } }, body }))
      }
      const body = { expected_version: editing.version, effective_local_date: changeDate(editing.plan, plan), plan: { ...plan, confirm_overlaps: false }, ...confirmation }
      return unwrap(api.PATCH('/circles/{circleId}/schedules/{scheduleId}', { params: { path: { circleId, scheduleId: editing.id }, header: { 'Idempotency-Key': keyFor(body) } }, body }))
    },
    onSaved: () => {
      toast(t('تم حفظ الموعد', 'Schedule saved'))
      onClose()
      void reloadPlans(client, circleId)
    },
  })
  const submit = () => {
    const found = scheduleFormError(form, editing?.plan ?? null)
    setProblem(found)
    setAttempts(attempts + 1)
    if (!found && Object.keys(timesErrors(form)).length === 0) save()
  }
  const today = todayIn(form.timezone)
  return (
    <Dialog
      title={editing ? t('تعديل الموعد', 'Edit schedule entry') : t('موعد جديد', 'New schedule entry')}
      busy={isSaving}
      onClose={onClose}
      actions={
        <>
          <Button variant="text" onClick={onClose} disabled={isSaving}>{t('إلغاء', 'Cancel')}</Button>
          <Button onClick={submit} busy={isSaving}>{t('حفظ الموعد', 'Save schedule')}</Button>
        </>
      }
    >
      <TextField label={t('العنوان', 'Title')} placeholder={t('اختياري', 'Optional')} value={form.title} onChange={(event) => setForm({ ...form, title: event.target.value })} />
      <Segments
        name={t('التكرار', 'Repeats')}
        options={[['weekday_pattern', t('أيام أسبوعية', 'Weekly days')], ['interval', t('فاصل زمني', 'Interval')], ['selected_dates', t('تواريخ محددة', 'Selected dates')]]}
        selected={form.mode}
        onSelect={(mode) => setForm(withPattern(form, { mode }, editing?.plan))}
      />
      {form.mode === 'weekday_pattern' && <WeekdayFields form={form} stored={editing?.plan} onChange={setForm} />}
      {form.mode === 'interval' && (
        <div className="grid grid-cols-2 items-end gap-3">
          <TextField inputMode="numeric" label={t('عدد الوحدات', 'Repeat every')} value={form.intervalCount} onChange={(event) => setForm({ ...form, intervalCount: event.target.value.trim() })} />
          <Segments name={t('الوحدة', 'Unit')} options={[['day', t('أيام', 'Days')], ['week', t('أسابيع', 'Weeks')]]} selected={form.intervalUnit} onSelect={(intervalUnit) => setForm({ ...form, intervalUnit })} />
        </div>
      )}
      {form.mode === 'selected_dates'
        ? <SelectedDates dates={form.selectedDates} today={today} onChange={(selectedDates) => setForm({ ...form, selectedDates })} />
        : <TextField type="date" min={editing ? undefined : today} label={t('أول تاريخ', 'First date')} value={form.firstDate} onChange={(event) => setForm({ ...form, firstDate: event.target.value })} />}
      <PlanTimes form={form} onChange={setForm} errors={attempts > 0 ? timesErrors(form) : undefined} attempts={attempts} />
      <TextField type="date" min={today} label={t('تاريخ الانتهاء (اختياري)', 'End date (optional)')} value={form.endDate} onChange={(event) => setForm({ ...form, endDate: event.target.value })} />
      {problem ? <FormError>{pick(problem)}</FormError> : error && <FormError>{pick(scheduleErrorText(error))}</FormError>}
      {dialog}
    </Dialog>
  )
}

function WeekdayFields({ form, stored, onChange }: { form: ScheduleForm; stored?: Plan; onChange: (form: ScheduleForm) => void }) {
  const { t, language } = useLocale()
  const toggle = (day: number) =>
    onChange(withPattern(form, { weekdays: form.weekdays.includes(day) ? form.weekdays.filter((chosen) => chosen !== day) : [...form.weekdays, day] }, stored))
  return (
    <>
      <Segments name={t('عدد الأسابيع', 'Weeks')} options={[['1', t('أسبوعي', 'Weekly')], ['2', t('كل أسبوعين', 'Every two weeks')]]} selected={form.weekCadence === 2 ? '2' : '1'} onSelect={(cadence) => onChange({ ...form, weekCadence: cadence === '2' ? 2 : 1 })} />
      <fieldset className="flex flex-wrap gap-2">
        <legend className="mb-1.5 text-sm font-semibold">{t('الأيام', 'Days')}</legend>
        {weekOrder.map((day) => {
          const isChosen = form.weekdays.includes(day)
          return (
            <label key={day} className={cx('flex min-h-12 cursor-pointer items-center rounded-xl border px-3 font-semibold has-focus-visible:outline-3 has-focus-visible:outline-primary', isChosen ? 'border-primary bg-primary text-on-primary' : 'border-outline hover:bg-soft')}>
              <input type="checkbox" className="sr-only" checked={isChosen} onChange={() => toggle(day)} />
              {weekdayName(day, language)}
            </label>
          )
        })}
      </fieldset>
    </>
  )
}

function SelectedDates({ dates, today, onChange }: { dates: string[]; today: string; onChange: (dates: string[]) => void }) {
  const { t, language } = useLocale()
  const [next, setNext] = useState('')
  const add = () => {
    if (next) onChange([...new Set([...dates, next])].sort())
    setNext('')
  }
  return (
    <div className="flex flex-col gap-3">
      <div className="flex items-end gap-2">
        <div className="flex-1"><TextField type="date" min={today} label={t('إضافة تاريخ', 'Add date')} value={next} onChange={(event) => setNext(event.target.value)} /></div>
        <Button variant="outlined" icon={CalendarPlus} disabled={!next} onClick={add}>{t('إضافة', 'Add')}</Button>
      </div>
      {dates.length > 0 && (
        <ul className="flex flex-wrap gap-2">
          {dates.map((date) => {
            const text = fullDate(asUtcNoon(date), language, 'UTC')
            return (
              <li key={date}>
                <button type="button" onClick={() => onChange(dates.filter((other) => other !== date))} aria-label={t(`حذف ${text}`, `Remove ${text}`)} className="flex min-h-12 items-center gap-2 rounded-xl border border-outline px-3 hover:bg-soft">
                  {text}<X className="size-4" aria-hidden />
                </button>
              </li>
            )
          })}
        </ul>
      )}
    </div>
  )
}
