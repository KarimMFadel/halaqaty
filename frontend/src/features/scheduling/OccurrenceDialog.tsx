import { useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { api, unwrap } from '@/api/client'
import { useLocale, type Text } from '@/i18n/locale'
import { useRetryKey } from '@/lib/useRetryKey'
import { Button, Checkbox, Dialog, TextField, toast } from '@/ui'
import { usePlanSave } from './overlaps'
import { FormError, StartAndDuration } from './PlanFields'
import { scheduleErrorText } from './planErrors'
import { reloadPlans, type Schedule } from './queries'
import { nextOccurrence, occurrenceChange, occurrenceErrors, occurrenceProblem, todayIn, type OccurrenceForm } from './schedulePlan'

/** Moves or cancels one session of a recurring schedule. It is named by its original date, also after a move. */
export function OccurrenceDialog({ circleId, schedule, onClose }: { circleId: string; schedule: Schedule; onClose: () => void }) {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const keyFor = useRetryKey()
  const today = todayIn(schedule.plan.timezone)
  const [form, setForm] = useState<OccurrenceForm>(() => ({ original: nextOccurrence(schedule.plan) ?? today, isCancelled: false, date: '', start: '', duration: null }))
  const [problem, setProblem] = useState<Text | null>(null)
  const [attempts, setAttempts] = useState(0)
  const { save, isSaving, error, dialog } = usePlanSave({
    timeZone: schedule.plan.timezone,
    send: (confirmation) => {
      const body = {
        expected_series_version: schedule.version,
        expected_occurrence_version: schedule.occurrence_versions?.[form.original] ?? 0,
        ...occurrenceChange(form),
        ...confirmation,
      }
      return unwrap(api.PATCH('/circles/{circleId}/schedules/{scheduleId}/occurrences/{localDate}', { params: { path: { circleId, scheduleId: schedule.id, localDate: form.original }, header: { 'Idempotency-Key': keyFor([form.original, body]) } }, body }))
    },
    onSaved: () => {
      toast(t('تم حفظ الموعد', 'Schedule saved'))
      onClose()
      void reloadPlans(client, circleId)
    },
  })
  const submit = () => {
    const found = occurrenceProblem(form)
    setProblem(found)
    setAttempts(attempts + 1)
    if (!found && !occurrenceErrors(form).duration) save()
  }
  return (
    <Dialog
      title={t('تعديل جلسة واحدة', 'Edit one occurrence')}
      busy={isSaving}
      onClose={onClose}
      actions={
        <>
          <Button variant="text" onClick={onClose} disabled={isSaving}>{t('إلغاء', 'Cancel')}</Button>
          <Button onClick={submit} busy={isSaving}>{t('تطبيق', 'Apply')}</Button>
        </>
      }
    >
      <TextField type="date" min={today} label={t('التاريخ الأصلي', 'Original date')} value={form.original} onChange={(event) => setForm({ ...form, original: event.target.value })} />
      <Checkbox label={t('إلغاء هذه الجلسة', 'Cancel this occurrence')} checked={form.isCancelled} onChange={(event) => setForm({ ...form, isCancelled: event.target.checked })} />
      {!form.isCancelled && (
        <>
          <TextField type="date" min={today} label={t('تاريخ جديد', 'New date')} value={form.date} onChange={(event) => setForm({ ...form, date: event.target.value })} />
          <StartAndDuration isReplacement start={form.start} duration={form.duration} onStart={(start) => setForm({ ...form, start })} onDuration={(duration) => setForm({ ...form, duration })} errors={attempts > 0 ? occurrenceErrors(form) : undefined} attempts={attempts} />
        </>
      )}
      {problem ? <FormError>{pick(problem)}</FormError> : error && <FormError>{pick(scheduleErrorText(error))}</FormError>}
      {dialog}
    </Dialog>
  )
}
