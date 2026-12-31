import { useMutation } from '@tanstack/react-query'
import { useState, type FormEvent } from 'react'
import { useNavigate, useParams } from 'react-router'
import { api, unwrap } from '@/api/client'
import { useLocale } from '@/i18n/locale'
import { Button, Card, ConfirmDialog, PageHeader, TextField, toast } from '@/ui'
import { inviteInvalid, joinErrorText } from './circleErrors'
import { isWaitingRequest, readInvite } from './invite'
import { requestWaiting } from './labels'
import { useReloadCircles } from './queries'

/** Joins with a code or link. A shared link opens this page with its code and asks at once. */
export function JoinCirclePage() {
  const { t, pick } = useLocale()
  const navigate = useNavigate()
  const reload = useReloadCircles()
  const { code: linkCode = '' } = useParams()
  const [typed, setTyped] = useState(linkCode)
  const [isInvalid, setInvalid] = useState(() => linkCode !== '' && !readInvite(linkCode))
  const [confirming, setConfirming] = useState(() => readInvite(linkCode))
  const join = useMutation({
    mutationFn: (invite_code: string) => unwrap(api.POST('/circles/join', { body: { invite_code } })),
    onSuccess: async (answer) => {
      if (isWaitingRequest(answer)) {
        toast(pick(requestWaiting))
        await navigate('/circles', { replace: true })
      } else await navigate(`/circles/${answer.id}`, { replace: true })
      await reload()
    },
    onError: () => setConfirming(null),
  })
  const submit = (event: FormEvent) => {
    event.preventDefault()
    const code = readInvite(typed)
    setInvalid(!code)
    join.reset()
    setConfirming(code)
  }
  const problem = isInvalid ? inviteInvalid : join.error && joinErrorText(join.error, 'link')
  return (
    <div className="mx-auto max-w-xl">
      <PageHeader back="/circles" title={t('الانضمام إلى حلقة', 'Join a circle')} subtitle={t('أدخل رمز الدعوة أو الرابط الذي شاركه معك المعلّم.', 'Enter the invite code or link shared by your teacher.')} />
      <Card>
        <form onSubmit={submit} className="flex flex-col gap-4">
          <TextField
            label={t('رمز أو رابط الدعوة', 'Invite code or link')}
            placeholder="HLQ-7X2KABCDEFGH"
            dir="ltr"
            autoCapitalize="characters"
            autoComplete="off"
            spellCheck={false}
            value={typed}
            onChange={(event) => { setTyped(event.target.value); setInvalid(false) }}
            error={problem && pick(problem)}
          />
          <Button type="submit">{t('متابعة', 'Continue')}</Button>
        </form>
      </Card>
      {confirming && (
        <ConfirmDialog title={t('تأكيد الانضمام', 'Confirm joining')} confirm={t('انضمام', 'Join')} busy={join.isPending} onConfirm={() => join.mutate(confirming)} onClose={() => setConfirming(null)}>
          <p>{t('هل تريد الانضمام باستخدام رابط الدعوة؟', 'Join using this invite link?')}</p>
          <p dir="ltr" className="text-center font-semibold">{confirming}</p>
        </ConfirmDialog>
      )}
    </div>
  )
}
