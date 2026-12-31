import { useMutation } from '@tanstack/react-query'
import { X } from 'lucide-react'
import { useState } from 'react'
import { useNavigate } from 'react-router'
import { api, unwrap, type Schema } from '@/api/client'
import { fieldErrorText } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { useRetryKey } from '@/lib/useRetryKey'
import { Button, Card, IconButton, PageHeader, PersonInitial, toast } from '@/ui'
import { CircleForm } from './CircleForm'
import { PersonSearch, type FoundPerson } from './PersonSearch'
import { useReloadCircles } from './queries'

export function CreateCirclePage() {
  const { t, pick } = useLocale()
  const navigate = useNavigate()
  const reload = useReloadCircles()
  const [supervisor, setSupervisor] = useState<FoundPerson | null>(null)
  const keyFor = useRetryKey()
  const create = useMutation({
    mutationFn: (body: Schema<'CreateCircleRequest'>) => unwrap(api.POST('/circles', { params: { header: { 'Idempotency-Key': keyFor(body) } }, body })),
    onSuccess: async (circle) => {
      toast(t('تم إنشاء الحلقة', 'Circle created'))
      await navigate(`/circles/${circle.id}`, { replace: true })
      await reload()
    },
    onError: keyFor.failed,
  })
  const supervisorError = fieldErrorText(create.error, 'backup_supervisor_user_id')
  return (
    <div className="mx-auto max-w-3xl">
      <PageHeader back="/circles" title={t('إنشاء حلقة', 'Create circle')} />
      <Card className="sm:p-6">
        <CircleForm
          submitLabel={t('إنشاء الحلقة', 'Create circle')}
          busy={create.isPending}
          error={create.error}
          onSubmit={(settings) => create.mutate({ ...settings, grading_policy: 'required', backup_supervisor_user_id: supervisor?.id })}
        >
          <fieldset className="rounded-xl border border-line p-4">
            <legend className="px-2 font-semibold">{t('مشرف', 'Supervisor')}</legend>
            {supervisor ? (
              <div className="flex items-center gap-3">
                <PersonInitial name={supervisor.display_name} />
                <span className="min-w-0 flex-1 break-words">{pick(personName(supervisor.display_name))}</span>
                <IconButton icon={X} label={t('إزالة', 'Remove')} onClick={() => setSupervisor(null)} />
              </div>
            ) : (
              <PersonSearch
                label={t('ابحث عن مستخدم', 'Search users')}
                action={(person) => (
                  <Button variant="text" aria-label={t(`اختيار ${person.display_name} مشرفاً`, `Select ${person.display_name} as supervisor`)} onClick={() => setSupervisor(person)}>{t('مشرف', 'Supervisor')}</Button>
                )}
              />
            )}
            {supervisorError && <p role="alert" className="mt-2 text-sm text-danger">{pick(supervisorError)}</p>}
          </fieldset>
        </CircleForm>
      </Card>
    </div>
  )
}
