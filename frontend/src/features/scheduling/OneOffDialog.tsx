import { useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { api, unwrap } from '@/api/client'
import { useLocale } from '@/i18n/locale'
import { useViewerTimeZone } from '@/lib/useDateTexts'
import { useRetryKey } from '@/lib/useRetryKey'
import { Button, Dialog, TextField, toast } from '@/ui'
import type { OpenOneOff } from './calendarItems'
import { usePlanSave } from './overlaps'
import { FormError, PlanTimes } from './PlanFields'
import { oneOffChangeErrorText, oneOffCreateErrorText } from './planErrors'
import { reloadPlans } from './queries'
import { newOneOffForm, oneOffFormErrors, oneOffFormOf, oneOffPlanOf, todayIn, type OneOffForm } from './schedulePlan'

interface OneOffDialogProps {
  circleId: string
  circleName: string
  /** The unstarted session to change, or none to plan a new one. */
  editing?: OpenOneOff
  onClose: () => void
}

/** Plans one session apart from the recurring schedule, or changes it. */
export function OneOffDialog({ circleId, circleName, editing, onClose }: OneOffDialogProps) {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const zone = useViewerTimeZone()
  const keyFor = useRetryKey()
  const [form, setForm] = useState<OneOffForm>(() => (editing ? oneOffFormOf(editing, pick) : newOneOffForm(zone, pick)))
  const [attempts, setAttempts] = useState(0)
  const errors = attempts > 0 ? oneOffFormErrors(form) : {}
  const { save, isSaving, error, dialog } = usePlanSave({
    timeZone: form.timezone,
    send: (confirmation) => {
      const plan = oneOffPlanOf(form)
      if (editing) {
        const body = { expected_version: editing.version, plan: { ...plan, confirm_overlaps: false }, ...confirmation }
        return unwrap(api.PATCH('/sessions/{sessionId}/planned-details', { params: { path: { sessionId: editing.session_id }, header: { 'Idempotency-Key': keyFor(body) } }, body }))
      }
      const body = { ...plan, ...confirmation }
      return unwrap(api.POST('/circles/{circleId}/planned-sessions', { params: { path: { circleId }, header: { 'Idempotency-Key': keyFor(body) } }, body }))
    },
    onSaved: () => {
      toast(editing ? t('تم حفظ التغييرات', 'Changes saved') : t('تم إنشاء الجلسة', 'Session created'))
      onClose()
      return void reloadPlans(client, circleId)
    },
  })
  const submit = () => {
    setAttempts(attempts + 1)
    if (Object.keys(oneOffFormErrors(form)).length === 0) save()
  }
  return (
    <Dialog
      title={editing ? t('تعديل الجلسة', 'Edit session') : t('جلسة لمرة واحدة', 'One-off session')}
      busy={isSaving}
      onClose={onClose}
      actions={
        <>
          <Button variant="text" onClick={onClose} disabled={isSaving}>{t('إلغاء', 'Cancel')}</Button>
          <Button onClick={submit} busy={isSaving}>{editing ? t('حفظ التغييرات', 'Save changes') : t('إنشاء الجلسة', 'Create session')}</Button>
        </>
      }
    >
      <p className="font-semibold">{circleName}</p>
      <TextField label={t('عنوان الجلسة', 'Session title')} value={form.title} onChange={(event) => setForm({ ...form, title: event.target.value })} />
      <TextField type="date" min={todayIn(form.timezone)} label={t('التاريخ', 'Date')} value={form.date} onChange={(event) => setForm({ ...form, date: event.target.value })} error={errors.date && pick(errors.date)} />
      <PlanTimes form={form} onChange={setForm} errors={errors} attempts={attempts} />
      {error && <FormError>{pick(editing ? oneOffChangeErrorText(error) : oneOffCreateErrorText(error))}</FormError>}
      {dialog}
    </Dialog>
  )
}
