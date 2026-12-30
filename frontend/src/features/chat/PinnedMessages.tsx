import { useQuery } from '@tanstack/react-query'
import { ChevronDown, Pin } from 'lucide-react'
import { useState } from 'react'
import { useLocale } from '@/i18n/locale'
import { cx } from '@/ui'
import { pinnedQuery } from './conversation'
import { previewOf, senderName } from './words'

/** No event tells that a message was pinned or unpinned. */
const pinnedRefresh = 30_000

/** The newest pinned message in one line. Pressing it shows all of them, five at most. */
export function PinnedMessages({ circleId }: { circleId: string }) {
  const { t, pick } = useLocale()
  const { data: pinned = [] } = useQuery({ ...pinnedQuery(circleId), refetchInterval: pinnedRefresh })
  const [isOpen, setIsOpen] = useState(false)
  const [newest] = pinned
  if (!newest) return null
  return (
    <div className="border-b border-line bg-soft/50">
      <button type="button" aria-expanded={isOpen} onClick={() => setIsOpen(!isOpen)} className="flex min-h-12 w-full items-center gap-2 px-4 text-start">
        <Pin className="size-4 shrink-0 text-primary" aria-hidden />
        <span className="shrink-0 font-semibold">{t('الرسائل المثبتة', 'Pinned messages')} ({pinned.length})</span>
        <bdi className="min-w-0 flex-1 truncate text-muted">{!isOpen && pick(previewOf(newest))}</bdi>
        <ChevronDown className={cx('size-5 shrink-0 transition-transform', isOpen && 'rotate-180')} aria-hidden />
      </button>
      {isOpen && (
        <ul className="max-h-60 overflow-y-auto border-t border-line">
          {pinned.map((message) => (
            <li key={message.id} className="border-b border-line px-4 py-2 last:border-0">
              <p className="text-sm font-semibold text-title"><bdi>{pick(senderName(message.sender_name))}</bdi></p>
              <p className="break-words whitespace-pre-wrap"><bdi>{pick(previewOf(message))}</bdi></p>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
