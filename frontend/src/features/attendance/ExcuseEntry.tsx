import { Link } from 'react-router'
import type { Schema } from '@/api/client'
import { useLocale } from '@/i18n/locale'
import { LinkButton } from '@/ui'
import { ExcuseChip } from './ExcuseChip'
import { newExcusePath, targetOf } from './excuses'

/** The student's way into an excuse: writing one, or the status of the one already sent. `session` names it to screen readers. */
export function ExcuseEntry({ item, session }: { item: Schema<'CalendarItem'>; session: string }) {
  const { t } = useLocale()
  const target = targetOf(item)
  if (item.excuse_request) {
    return (
      <Link to={`/excuses/${item.excuse_request.id}`} className="flex min-h-12 items-center gap-2 rounded-xl px-2 font-semibold hover:bg-soft">
        {t('العذر', 'Excuse')}<ExcuseChip status={item.excuse_request.status} /><span className="sr-only">{session}</span>
      </Link>
    )
  }
  return target && <LinkButton variant="text" to={newExcusePath(item.circle_id, target)} aria-label={`${t('اعتذار', 'Excuse')}: ${session}`}>{t('اعتذار', 'Excuse')}</LinkButton>
}
