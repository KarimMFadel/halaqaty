import { useMutation, useQueryClient } from '@tanstack/react-query'
import { CalendarX2, CircleCheck, CircleQuestionMark, Clock, Pencil, Play, Radio, type LucideIcon } from 'lucide-react'
import { useState } from 'react'
import { Link, useNavigate } from 'react-router'
import { api, unwrap } from '@/api/client'
import { ExcuseEntry } from '@/features/attendance/ExcuseEntry'
import { asksBeforeLeaving, liveSession } from '@/features/sessions/liveSession'
import { unknownText, useLocale, type Text } from '@/i18n/locale'
import { dayMonth, weekday } from '@/lib/dates'
import { sessionTitle } from '@/lib/sessionTitle'
import { timeZoneCity } from '@/lib/timeZones'
import { useDateTexts } from '@/lib/useDateTexts'
import { useRetryKey } from '@/lib/useRetryKey'
import { Badge, Button, Card, ConfirmDialog, LinkButton, toast } from '@/ui'
import { canStart, hasExcuseEntry, isManager, isOpenOneOff, type CalendarItem, type OpenOneOff } from './calendarItems'
import { OneOffDialog } from './OneOffDialog'
import { oneOffChangeErrorText, startErrorText } from './planErrors'
import { reloadPlans } from './queries'

type State = CalendarItem['state']
export const stateLabels: Record<State, { text: Text; icon: LucideIcon; tone: 'neutral' | 'green' | 'gold' | 'danger' }> = {
  scheduled: { text: ['مجدولة', 'Scheduled'], icon: Clock, tone: 'neutral' },
  active: { text: ['مباشرة', 'Live'], icon: Radio, tone: 'gold' },
  completed: { text: ['مكتملة', 'Completed'], icon: CircleCheck, tone: 'green' },
  cancelled: { text: ['ملغاة', 'Cancelled'], icon: CalendarX2, tone: 'danger' },
}

const roomPath = (circleId: string, sessionId: string) => `/circles/${circleId}/room/${sessionId}`

/** One session of the calendar with what the person can do about it. */
export function SessionCard({ item, now, showDate }: { item: CalendarItem; now: number; showDate: boolean }) {
  const { t, pick, language } = useLocale()
  const dates = useDateTexts()
  const { text, icon: Icon, tone } = stateLabels[item.state] ?? { text: unknownText, icon: CircleQuestionMark, tone: 'neutral' }
  const when = `${showDate ? `${weekday(item.starts_at, language, dates.zone)}${t('', ',')} ${dayMonth(item.starts_at, language, dates.zone)}${t('، ', ' · ')}` : ''}${dates.time(item.starts_at)}\u2060–\u2060${dates.time(item.ends_at)}`
  const isLive = item.state === 'active' && item.session_id
  return (
    <Card className="flex flex-col gap-2">
      <div className="flex flex-wrap items-start justify-between gap-2">
        <h3 className="min-w-0 text-lg font-semibold">
          <Link to={`/circles/${item.circle_id}`} aria-label={t(`الحلقة: ${item.circle_name}`, `Circle: ${item.circle_name}`)} className="hover:underline">{item.circle_name}</Link>
        </h3>
        <Badge tone={tone}><Icon className="size-4" aria-hidden />{pick(text)}</Badge>
      </div>
      <p className="font-semibold text-muted">{when}</p>
      <div className="flex flex-wrap items-center gap-x-3">
        <div className="flex min-h-12 min-w-0 flex-1 basis-40 flex-col justify-center">
          <p>{pick(sessionTitle(item.title))}</p>
          {item.planning_timezone !== dates.zone && (
            <p className="text-sm text-muted">{t(`مخطط بتوقيت ${timeZoneCity(item.planning_timezone, 'ar')}`, `Planned in ${timeZoneCity(item.planning_timezone, 'en')} time`)}</p>
          )}
        </div>
        <div className="ms-auto flex flex-wrap items-center justify-end gap-1 empty:hidden">
          {hasExcuseEntry(item) && <ExcuseEntry item={item} session={`${item.circle_name}${t('، ', ' · ')}${when}`} />}
          {isOpenOneOff(item) && <OneOffActions item={item} />}
          {canStart(item, now) && <StartButton item={item} />}
          {isLive && <LinkButton to={roomPath(item.circle_id, item.session_id!)} icon={Radio}>{t('انضمام', 'Join')}</LinkButton>}
          {item.state === 'completed' && item.session_id && (
            isManager(item)
              ? <LinkButton variant="text" to={`/circles/${item.circle_id}/progress/sessions/${item.session_id}`}>{t('ملخص الجلسة', 'Session summary')}</LinkButton>
              : <LinkButton variant="text" to={`/circles/${item.circle_id}/sessions/${item.session_id}/attendance`}>{t('الحضور', 'Attendance')}</LinkButton>
          )}
        </div>
      </div>
    </Card>
  )
}

function StartButton({ item }: { item: CalendarItem }) {
  const { t, pick } = useLocale()
  const navigate = useNavigate()
  const client = useQueryClient()
  const keyFor = useRetryKey()
  const start = useMutation({
    mutationFn: async () => {
      // A one-off session starts like an ad-hoc one; repeating that is safe.
      if (!item.schedule_id) {
        const sessionId = item.session_id!
        await unwrap(api.POST('/sessions/{sessionId}/start', { params: { path: { sessionId } } }))
        return sessionId
      }
      const path = { circleId: item.circle_id, scheduleId: item.schedule_id!, localDate: item.original_local_date! }
      const header = { 'Idempotency-Key': keyFor(path) }
      return (await unwrap(api.POST('/circles/{circleId}/schedules/{scheduleId}/occurrences/{localDate}/start', { params: { path, header } }))).session.id
    },
    onSuccess: (sessionId) => void navigate(roomPath(item.circle_id, sessionId)),
    onError: (error) => toast(pick(startErrorText(error))),
    onSettled: () => void reloadPlans(client, item.circle_id),
  })
  const press = () => {
    // A second room would fight the open one over the audio.
    if (asksBeforeLeaving(liveSession.read())) toast(t('أنت في جلسة مباشرة. اخرج منها أولًا.', 'You are in a live session. Leave it first.'))
    else start.mutate()
  }
  return <Button icon={Play} busy={start.isPending} onClick={press}>{t('بدء الجلسة', 'Start session')}</Button>
}

function OneOffActions({ item }: { item: OpenOneOff }) {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const keyFor = useRetryKey()
  const [open, setOpen] = useState<'edit' | 'cancel' | null>(null)
  const cancel = useMutation({
    mutationFn: () => {
      const body = { expected_version: item.version, cancelled: true, confirm_overlaps: false }
      return unwrap(api.PATCH('/sessions/{sessionId}/planned-details', { params: { path: { sessionId: item.session_id }, header: { 'Idempotency-Key': keyFor(body) } }, body }))
    },
    onSuccess: () => {
      setOpen(null)
      void reloadPlans(client, item.circle_id)
    },
  })
  return (
    <>
      <Button variant="text" icon={Pencil} onClick={() => setOpen('edit')}>{t('تعديل', 'Edit')}</Button>
      <Button variant="text" icon={CalendarX2} onClick={() => { cancel.reset(); setOpen('cancel') }}>{t('إلغاء الجلسة', 'Cancel session')}</Button>
      {open === 'edit' && <OneOffDialog circleId={item.circle_id} circleName={item.circle_name} editing={item} onClose={() => setOpen(null)} />}
      {open === 'cancel' && (
        <ConfirmDialog
          title={t('إلغاء هذه الجلسة؟', 'Cancel this session?')}
          confirm={t('إلغاء الجلسة', 'Cancel session')}
          danger
          busy={cancel.isPending}
          error={cancel.error && pick(oneOffChangeErrorText(cancel.error))}
          onConfirm={() => cancel.mutate()}
          onClose={() => setOpen(null)}
        >
          <p>{t('ستظهر الجلسة ملغاة لكل أعضاء الحلقة.', 'Every member of the circle will see it as cancelled.')}</p>
        </ConfirmDialog>
      )}
    </>
  )
}
