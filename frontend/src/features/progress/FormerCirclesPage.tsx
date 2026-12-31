import { useQuery } from '@tanstack/react-query'
import { ChevronLeft, Eye, History, Users } from 'lucide-react'
import { Link } from 'react-router'
import { EmptyState, PageHeader } from '@/ui'
import { useProgressLabels } from './labels'
import { Section, StatusChip } from './parts'
import { myProgressPath, staffPath } from './paths'
import { formerCirclesQuery } from './queries'

/** Circles the person taught or supervised, open for reading up to the day they left. */
export function FormerCirclesPage() {
  const { t, date } = useProgressLabels()
  return (
    <>
      <PageHeader title={t('الحلقات السابقة', 'Former circles')} subtitle={t('حلقات انتهى وصولك إليها كمعلم أو مشرف', 'Circles where your teacher or supervisor access has ended')} back={myProgressPath()} />
      <Section query={useQuery(formerCirclesQuery)}>
        {(circles) => circles.length === 0 ? (
          <EmptyState icon={History} title={t('لا توجد حلقات سابقة', 'No former circles')} hint={t('تظهر هنا الحلقات التي انتهى وصولك إليها كمعلم أو مشرف.', 'Circles where your staff access has ended appear here.')} />
        ) : (
          <ul className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            {circles.map((circle) => {
              const lastDay = date(circle.access_until, true)
              return (
                <li key={circle.circle_id}>
                  <Link to={staffPath(circle.circle_id, true)} className="flex h-full items-center gap-3 rounded-xl border border-line bg-surface p-4 hover:border-primary">
                    <span className="grid size-11 shrink-0 place-items-center rounded-xl bg-soft text-on-soft"><Users className="size-5" aria-hidden /></span>
                    <span className="flex min-w-0 flex-1 flex-col gap-1">
                      <span className="font-semibold">{circle.circle_name}</span>
                      <span className="text-sm text-muted">{t(`انتهى الوصول في ${lastDay}`, `Access ended ${lastDay}`)}</span>
                      <StatusChip label={{ icon: Eye, text: ['للقراءة فقط', 'Read only'] }} />
                    </span>
                    <ChevronLeft className="flip size-5 shrink-0 text-muted" aria-hidden />
                  </Link>
                </li>
              )
            })}
          </ul>
        )}
      </Section>
    </>
  )
}
