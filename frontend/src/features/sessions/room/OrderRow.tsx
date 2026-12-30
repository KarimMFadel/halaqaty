import type { ReactNode } from 'react'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { cx } from '@/ui'
import { entryStatusText } from '../labels'

interface OrderRowProps {
  position: number
  name: string | null
  status?: keyof typeof entryStatusText
  isCurrent?: boolean
  isMine?: boolean
  /** Under the name, such as a grade. */
  under?: ReactNode
  /** Beside the status, or in its place on the student's own row. */
  action?: ReactNode
  /** Across the whole row, such as the answers to a skip request. */
  below?: ReactNode
}

/** One person in the recitation order. */
export function OrderRow({ position, name, status, isCurrent, isMine, under, action, below }: OrderRowProps) {
  const { t, pick } = useLocale()
  return (
    <li className="border-b border-line py-1 last:border-0" aria-current={isCurrent || undefined}>
      <div className="flex min-h-13 items-center gap-3">
        <span className={cx('grid size-7 shrink-0 place-items-center rounded-full text-sm font-semibold', isCurrent ? 'bg-primary text-on-primary' : 'bg-soft')}>
          <span className="sr-only">{isMine ? t('موضعك:', 'Your position:') : t('الموضع', 'Position')} </span>{position}
        </span>
        <div className="min-w-0 flex-1">
          <span className={cx('break-words', name === null && 'text-muted')}>{pick(personName(name))}</span>
          {isMine && <YouMark />}
          {under && <span className="block text-sm text-muted">{under}</span>}
        </div>
        {status && !(isMine && action) && (
          <span aria-live={isMine ? 'polite' : undefined} className={cx('text-end text-sm', isCurrent ? 'font-semibold text-primary' : 'text-muted')}>{pick(entryStatusText[status])}</span>
        )}
        {action}
      </div>
      {below}
    </li>
  )
}

export function YouMark() {
  const { t } = useLocale()
  return <span className="ms-1.5 inline-block rounded-full bg-gold px-2 text-xs whitespace-nowrap text-on-gold">{t('أنت', 'You')}</span>
}
