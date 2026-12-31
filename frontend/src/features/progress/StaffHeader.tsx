import { ArrowRight } from 'lucide-react'
import type { ReactNode } from 'react'
import { Link } from 'react-router'
import { PageHeader } from '@/ui'
import { useProgressLabels } from './labels'
import { useStaffCircle } from './useStaffStudent'

interface StaffHeaderProps {
  title: ReactNode
  facts?: (string | false | null | undefined)[]
  back: string
  actions?: ReactNode
}

/**
 * The heading of a page about a circle's progress. Current staff read it under
 * the circle's own header, so it is one level lower and leaves out the circle.
 */
export function StaffHeader({ title, facts = [], back, actions }: StaffHeaderProps) {
  const { t, name, facts: join } = useProgressLabels()
  const { isFormer, circleName } = useStaffCircle()
  if (isFormer) return <PageHeader title={title} subtitle={join(...facts, circleName && name(circleName))} back={back} actions={actions} />
  const subtitle = join(...facts)
  return (
    <header className="mb-5 flex flex-wrap items-center gap-x-2 gap-y-2">
      <Link to={back} aria-label={t('رجوع', 'Back')} title={t('رجوع', 'Back')} className="grid size-12 place-items-center rounded-xl hover:bg-soft"><ArrowRight className="flip size-5" aria-hidden /></Link>
      <div className="min-w-0 flex-1">
        <h2 className="text-xl font-semibold text-balance">{title}</h2>
        {subtitle && <p className="text-sm text-muted">{subtitle}</p>}
      </div>
      {actions}
    </header>
  )
}
