import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { UserCheck } from 'lucide-react'
import { api, unwrap } from '@/api/client'
import { blocksQuery } from '@/features/chat/safety'
import { RetryNote, RowList } from '@/features/progress/parts'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { Button, EmptyState, Loading, LoadError, PageHeader, PersonInitial, toast } from '@/ui'

/** The people whose messages the person does not want, with a way to allow each again. */
export function BlockedPage() {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const { data: people, error, refetch, isPending } = useQuery(blocksQuery)
  const unblock = useMutation({
    mutationFn: (userId: string) => unwrap(api.DELETE('/users/me/blocks/{userId}', { params: { path: { userId } } })),
    onSuccess: () => {
      toast(t('تم إلغاء الحظر', 'Unblocked'))
      // Conversations show the person's messages again.
      return client.invalidateQueries({ queryKey: ['chat'] })
    },
    onError: () => toast(t('تعذر تنفيذ الإجراء، حاول مرة أخرى', 'That did not work. Try again.')),
  })
  return (
    <div className="mx-auto max-w-3xl">
      <PageHeader title={t('المحظورون', 'Blocked people')} back="/profile" />
      <p className="mb-4 text-muted">{t('لا ترى رسائلهم في محادثات الحلقات، وتتوقف الرسائل الخاصة بينكم في الاتجاهين.', 'You do not see their messages in circle chats, and direct messages stop both ways.')}</p>
      {isPending && <Loading label={t('جارٍ تحميل المحظورين...', 'Loading blocked people...')} />}
      {error && (people
        ? <RetryNote message={t('تعذر تحميل قائمة المحظورين', 'Could not load the blocked list.')} onRetry={() => void refetch()} />
        : <LoadError error={error} title={t('تعذر تحميل قائمة المحظورين', 'Could not load the blocked list.')} onRetry={() => void refetch()} />)}
      {people?.length === 0 && <EmptyState icon={UserCheck} title={t('لم تحظر أحدًا', "You haven't blocked anyone")} />}
      {people && people.length > 0 && (
        <RowList>
          {people.map((person) => {
            const name = pick(personName(person.display_name))
            return (
              <li key={person.user_id} className="flex min-h-16 items-center gap-3 px-4 py-2">
                <PersonInitial name={name} />
                <span className="min-w-0 flex-1 truncate font-semibold"><bdi>{name}</bdi></span>
                <Button variant="outlined" aria-label={t(`إلغاء حظر ${name}`, `Unblock ${name}`)} busy={unblock.isPending && unblock.variables === person.user_id} disabled={unblock.isPending} onClick={() => unblock.mutate(person.user_id)}>{t('إلغاء الحظر', 'Unblock')}</Button>
              </li>
            )
          })}
        </RowList>
      )}
    </div>
  )
}
