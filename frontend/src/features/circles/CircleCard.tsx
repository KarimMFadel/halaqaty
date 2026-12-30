import { BookOpen, ChevronLeft } from 'lucide-react'
import type { ReactNode } from 'react'
import { Link } from 'react-router'
import type { Schema } from '@/api/client'
import { useLocale } from '@/i18n/locale'
import { Badge, Card } from '@/ui'
import { audienceText, languageText } from './labels'

export type CircleSummary = Schema<'CircleSummary'>

export const CircleBadge = () => (
  <span className="grid size-12 shrink-0 place-items-center rounded-2xl bg-soft text-on-soft"><BookOpen className="size-6" aria-hidden /></span>
)

/** One of my circles: the whole card opens it. */
export function MyCircleCard({ circle }: { circle: CircleSummary }) {
  return (
    <Link to={`/circles/${circle.id}`} className="flex h-full items-center gap-3 rounded-xl border border-line bg-surface p-4 transition-colors hover:border-primary">
      <CircleBadge />
      <span className="min-w-0 flex-1">
        <span className="block font-semibold break-words">{circle.name}</span>
        {circle.description && <span className="line-clamp-2 text-sm text-muted">{circle.description}</span>}
      </span>
      <ChevronLeft className="flip size-5 shrink-0 text-muted" aria-hidden />
    </Link>
  )
}

export function CircleFacts({ circle }: { circle: CircleSummary }) {
  const { t, pick } = useLocale()
  return (
    <div className="flex flex-wrap gap-2">
      <Badge>{t('السعة', 'Capacity')}: {circle.max_capacity}</Badge>
      <Badge>{t('اللغة', 'Language')}: {pick(languageText(circle.language ?? 'ar'))}</Badge>
      <Badge>{t('الفئة', 'Audience')}: {pick(audienceText[circle.gender_restriction ?? 'unspecified'])}</Badge>
    </div>
  )
}

/** A public circle in the search. `action` is the way to join. */
export function PublicCircleCard({ circle, action }: { circle: CircleSummary; action: ReactNode }) {
  return (
    <Card className="flex h-full flex-col gap-3">
      <div className="flex items-center gap-3">
        <CircleBadge />
        <h3 className="min-w-0 font-semibold break-words">
          <Link to={`/circles/${circle.id}`} state={{ circle }} className="hover:text-primary hover:underline">{circle.name}</Link>
        </h3>
      </div>
      {circle.description && <p className="line-clamp-3 text-muted">{circle.description}</p>}
      <CircleFacts circle={circle} />
      <div className="mt-auto pt-1">{action}</div>
    </Card>
  )
}
