import { ChevronLeft, type LucideIcon } from 'lucide-react'
import type { ReactNode } from 'react'
import { Link } from 'react-router'
import { cx } from '@/ui'
import { OpenOne, type Destination } from './OpenOne'

export type Tone = 'plain' | 'lead' | 'care'

interface HomeCardProps {
  icon: LucideIcon
  title: string
  /** The conclusion, in one sentence. */
  says?: string
  /** The page with the details, or several to choose from. The whole card opens it. */
  to?: string | Destination[]
  tone?: Tone
  /** The small form beside another one on a narrow screen. */
  isTile?: boolean
  children?: ReactNode
}

/** One conclusion of Home: what it is about, what it says, and a chart or a line. */
export function HomeCard({ icon: Icon, title, says, to, tone = 'plain', isTile, children }: HomeCardProps) {
  const heading = cx('mt-0.5 leading-snug font-bold text-balance break-words', isTile ? 'text-[0.9375rem]' : 'text-[1.0625rem] sm:text-xl', tone === 'care' && 'text-care')
  const only = typeof to === 'string' ? to : to?.length === 1 ? to[0]!.to : undefined
  const Title = says ? 'p' : 'h2'
  return (
    <section
      className={cx(
        'relative flex h-full min-w-0 flex-col rounded-[1.125rem] border leading-normal transition-colors',
        isTile ? 'px-3 py-2.5' : 'px-3.5 py-3 sm:p-4',
        tone === 'lead' ? 'border-transparent bg-soft' : 'border-line bg-surface',
        to && 'has-[.card-link:hover]:border-primary has-[.card-link:focus-visible]:outline-3 has-[.card-link:focus-visible]:outline-offset-2 has-[.card-link:focus-visible]:outline-primary',
      )}
    >
      <Title className={cx('flex items-center gap-[min(0.375rem,1.5vw)] text-sm', tone === 'lead' ? 'text-ink' : 'text-muted')}>
        <Icon className="size-[min(1rem,5vw)] shrink-0" aria-hidden /><span className="min-w-0 break-words">{title}</span>
        {to && <ChevronLeft className="flip ms-auto size-[min(1rem,5vw)] shrink-0 text-primary" aria-hidden />}
      </Title>
      {says && (
        <h2 className={heading}>
          {only ? <Link to={only} className="card-link after:absolute after:inset-0 after:rounded-[1.125rem] focus-visible:outline-none">{says}</Link> : says}
        </h2>
      )}
      {says && typeof to === 'object' && to.length > 1 && (
        <OpenOne destinations={to} label={title} className="card-link absolute inset-0 rounded-[1.125rem] focus-visible:outline-none" coversCard>
          <span className="sr-only">{says}</span>
        </OpenOne>
      )}
      {children}
    </section>
  )
}
