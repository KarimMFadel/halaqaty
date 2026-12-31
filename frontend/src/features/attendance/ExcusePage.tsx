import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { useParams } from 'react-router'
import { useUser } from '@/auth/store'
import { circleQuery } from '@/features/circles/useCircle'
import { useReloadOnNotice } from '@/features/circles/useReloadOnNotice'
import { isUnavailable } from '@/features/progress/queries'
import { RetryNote, Unavailable } from '@/features/progress/parts'
import { unknownText, useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card, Loading, LoadError, PageHeader, PersonInitial, toast } from '@/ui'
import { ExcuseChip, excuseStatuses } from './ExcuseChip'
import { ExcuseForm, PrivacyNote, StudentPrivacy } from './ExcuseForm'
import { canEditExcuse, type ExcuseRequest } from './excuses'
import { decisionErrorText, staffEffect, studentEffect } from './excuseTexts'
import { useDecideExcuse, useEditExcuse } from './excuseWrites'
import { excuseQuery } from './queries'

/** One excuse: the student reads and corrects their own, and the circle's staff decide on it. */
export function ExcusePage() {
  const { t } = useLocale()
  const { requestId = '' } = useParams()
  const { id: myId } = useUser()
  const query = useQuery(excuseQuery(requestId))
  useReloadOnNotice(() => void query.refetch())
  const request = query.data
  const isMine = request?.student_id === myId
  const title = !request || isMine ? t('العذر', 'Excuse') : t('مراجعة العذر', 'Review excuse')
  const back = request ? (isMine ? '/calendar' : `/circles/${request.circle_id}/excuses`) : '/notifications'
  return (
    <div className="mx-auto max-w-3xl">
      <PageHeader title={title} back={back} />
      {query.isPending && <Loading label={t('جارٍ تحميل العذر...', 'Loading the excuse...')} />}
      {isUnavailable(query.error) ? <Unavailable /> : (
        <>
          {query.error && (request
            ? <RetryNote message={t('تعذر تحديث العذر.', 'Could not refresh the excuse.')} onRetry={() => void query.refetch()} />
            : <LoadError error={query.error} onRetry={() => void query.refetch()} />)}
          {request && (
            <div className="flex flex-col gap-4">
              <Summary request={request} isMine={isMine} />
              {isMine ? <OwnExcuse request={request} /> : <Review request={request} />}
              <Decisions request={request} />
            </div>
          )}
        </>
      )}
    </div>
  )
}

function Summary({ request, isMine }: { request: ExcuseRequest; isMine: boolean }) {
  const { t, pick } = useLocale()
  const { dateTime } = useDateTexts()
  const name = pick(personName(request.student_name))
  return (
    <Card className="flex flex-wrap items-center gap-3">
      {!isMine && <PersonInitial name={name} />}
      <div className="min-w-0 flex-1">
        <p className="font-semibold">{isMine ? request.circle_name : name}</p>
        {!isMine && <p className="text-muted">{request.circle_name}</p>}
        <p className="text-muted">{request.starts_at ? dateTime(request.starts_at) : t('جلسة لم تبدأ بعد', 'A session that has not started')}</p>
      </div>
      <ExcuseChip status={request.status} isApplicable={request.is_applicable} />
    </Card>
  )
}

function Reason({ request, children }: { request: ExcuseRequest; children: React.ReactNode }) {
  const { t } = useLocale()
  const { dateTime } = useDateTexts()
  return (
    <Card className="flex flex-col gap-2">
      <h2 className="font-semibold">{t('سبب العذر', 'Reason')}</h2>
      <p dir="auto" className="whitespace-pre-wrap wrap-anywhere">{request.reason ?? t('السبب لم يعد متاحًا', 'The reason is no longer available')}</p>
      <p className="text-sm text-muted">{t('أُرسل', 'Sent')}: {dateTime(request.submitted_at)}</p>
      {children}
    </Card>
  )
}

function OwnExcuse({ request }: { request: ExcuseRequest }) {
  const { t, pick } = useLocale()
  const [isEditing, setEditing] = useState(false)
  const edit = useEditExcuse(request, () => {
    setEditing(false)
    toast(t('تم إرسال العذر', 'Excuse sent'))
  })
  const canEdit = canEditExcuse(request)
  if (isEditing && canEdit) {
    return <Card><ExcuseForm request={request} isSending={edit.isPending} error={edit.error} onSend={(reason) => edit.mutate(reason)} onCancel={() => { edit.reset(); setEditing(false) }} /></Card>
  }
  return (
    <>
      <p>{pick(studentEffect(request))}</p>
      <Reason request={request}><StudentPrivacy /></Reason>
      {canEdit && (
        <Button className="self-start" variant={request.status === 'pending' ? 'outlined' : 'filled'} onClick={() => setEditing(true)}>
          {request.status === 'pending' ? t('تعديل السبب', 'Edit the reason') : t('إرسال توضيح جديد', 'Send a new explanation')}
        </Button>
      )}
    </>
  )
}

function Review({ request }: { request: ExcuseRequest }) {
  const { t, pick } = useLocale()
  const [isChanging, setChanging] = useState(false)
  // Whether the circle is archived; when it cannot be read, the server refuses the decision.
  const circle = useQuery(circleQuery(request.circle_id)).data
  const decide = useDecideExcuse(request, () => {
    setChanging(false)
    toast(t('تم تسجيل القرار', 'Decision recorded'))
  })
  const isKnown = request.status in excuseStatuses
  const readOnly = !request.is_applicable
    ? t('أُلغيت الجلسة أو تغيّر موعدها، فلا حاجة إلى قرار.', 'The session was cancelled or moved, so no decision is needed.')
    : circle?.is_archived && t('الحلقة مؤرشفة، فالعذر للقراءة فقط.', 'The circle is archived, so this excuse is read-only.')
  const choice = (decision: 'approved' | 'rejected', label: string) => (
    <Button variant="outlined" className="flex-1" busy={decide.isPending && decide.variables === decision} disabled={decide.isPending} onClick={() => decide.mutate(decision)}>{label}</Button>
  )
  return (
    <>
      <Reason request={request}><PrivacyNote>{t('خاص، ولا يظهر في التقدم ولا في الإشعارات.', 'Private. It does not appear in progress or notifications.')}</PrivacyNote></Reason>
      {decide.error && <p role="alert" className="text-danger">{pick(decisionErrorText(decide.error))}</p>}
      {readOnly ? <p>{readOnly}</p> : request.status === 'pending' || (isKnown && isChanging) ? (
        <div className="flex flex-col gap-3">
          <p className="text-sm text-muted">{t('سيصل الطالب إشعار بالقرار، ويمكنك تغييره لاحقًا.', 'The student is notified of the decision. You can change it later.')}</p>
          {/* Two buttons of equal weight, so neither reads as the expected answer. */}
          <div className="flex gap-3">{choice('approved', t('قبول العذر', 'Accept'))}{choice('rejected', t('عدم القبول', 'Do not accept'))}</div>
          {isChanging && <Button variant="text" className="self-center" disabled={decide.isPending} onClick={() => { decide.reset(); setChanging(false) }}>{t('إلغاء', 'Cancel')}</Button>}
        </div>
      ) : (
        <div className="flex flex-wrap items-center justify-between gap-3">
          <p>{pick(staffEffect(request))}</p>
          {isKnown && <Button variant="outlined" onClick={() => setChanging(true)}>{t('تغيير القرار', 'Change decision')}</Button>}
        </div>
      )}
    </>
  )
}

function Decisions({ request: { decisions } }: { request: ExcuseRequest }) {
  const { t, pick } = useLocale()
  const { dateTime } = useDateTexts()
  if (decisions.length === 0) return null
  return (
    <section className="flex flex-col gap-2">
      <h2 className="font-semibold">{t('القرارات', 'Decisions')}</h2>
      {decisions.map((decision) => (
        <Card key={decision.decided_at} className="flex flex-wrap justify-between gap-2">
          <span className="font-semibold">{pick(excuseStatuses[decision.decision]?.text ?? unknownText)}</span>
          <span className="text-sm text-muted">{pick(personName(decision.decided_by_name))}{t('، ', ' · ')}{dateTime(decision.decided_at)}</span>
        </Card>
      ))}
    </section>
  )
}
