import { useInfiniteQuery } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { api, unwrap } from '@/api/client'
import { useLocale } from '@/i18n/locale'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Dialog, LoadError, Spinner, TextField } from '@/ui'
import { previewOf, senderName } from './words'

const shortest = 2
const longest = 200
const waitAfterTyping = 350

/** Finds messages of a circle's chat by their words. */
export function SearchDialog({ circleId, onClose }: { circleId: string; onClose: () => void }) {
  const { t, pick } = useLocale()
  const { dateTime } = useDateTexts()
  const [text, setText] = useState('')
  const query = useSettled(text.trim())
  const isLongEnough = [...query].length >= shortest
  const search = useInfiniteQuery({
    queryKey: ['chat', 'circle', circleId, 'search', query],
    enabled: isLongEnough,
    gcTime: 0,
    initialPageParam: undefined as string | undefined,
    queryFn: ({ pageParam: before }) => unwrap(api.GET('/circles/{circleId}/messages/search', { params: { path: { circleId }, query: { q: query, before } } })),
    getNextPageParam: (page) => (page.has_more ? (page.next_before ?? undefined) : undefined),
  })
  const found = search.data?.pages.flatMap((page) => page.data) ?? []
  return (
    <Dialog title={t('بحث في المحادثة', 'Search chat')} onClose={onClose}>
      <TextField label={t('ابحث في الرسائل', 'Search messages')} type="search" dir="auto" maxLength={longest} value={text} onChange={({ target }) => setText(target.value)} />
      <div aria-live="polite" className="min-h-40">
        {!isLongEnough && <p className="text-muted">{t('أدخل حرفين على الأقل', 'Enter at least 2 characters')}</p>}
        {search.isLoading && <p className="flex items-center gap-2 text-muted"><Spinner />{t('جارٍ البحث...', 'Searching...')}</p>}
        {search.isError && <LoadError error={search.error} onRetry={() => void search.refetch()} />}
        {search.isSuccess && found.length === 0 && <p>{t('لا توجد نتائج', 'No results')}</p>}
        <ul>
          {found.map((message) => (
            <li key={message.id} className="border-b border-line py-3 last:border-0">
              <p className="flex flex-wrap justify-between gap-x-3 text-sm text-muted">
                <bdi className="font-semibold text-title">{pick(senderName(message.sender_name))}</bdi>
                <time dateTime={message.sent_at}>{dateTime(message.sent_at)}</time>
              </p>
              <p className="break-words whitespace-pre-wrap"><bdi>{pick(previewOf(message))}</bdi></p>
            </li>
          ))}
        </ul>
        {search.hasNextPage && <Button variant="outlined" onClick={() => void search.fetchNextPage()} busy={search.isFetchingNextPage}>{t('تحميل الرسائل الأقدم', 'Load older messages')}</Button>}
      </div>
    </Dialog>
  )
}

/** The text once the person stops typing. */
function useSettled(text: string) {
  const [settled, setSettled] = useState(text)
  useEffect(() => {
    const timer = setTimeout(() => setSettled(text), waitAfterTyping)
    return () => clearTimeout(timer)
  }, [text])
  return settled
}
