import { ArrowRight, type LucideIcon } from 'lucide-react'
import { useEffect, useState, type HTMLAttributes, type ReactNode } from 'react'
import { Link } from 'react-router'
import { errorText } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { Button, Spinner } from './Button'
import { cx } from './cx'

/** The title row of a page, with an optional way back and actions at the end. */
export function PageHeader({ title, subtitle, back, actions }: { title: ReactNode; subtitle?: ReactNode; back?: string; actions?: ReactNode }) {
  const { t } = useLocale()
  return (
    <header className="mb-6 flex flex-wrap items-center gap-x-3 gap-y-2">
      {back && (
        <Link to={back} aria-label={t('رجوع', 'Back')} title={t('رجوع', 'Back')} className="grid size-12 place-items-center rounded-xl hover:bg-soft">
          <ArrowRight className="flip size-5" aria-hidden />
        </Link>
      )}
      <div className="min-w-0 flex-1">
        <h1 className="text-2xl font-semibold text-balance text-title sm:text-3xl">{title}</h1>
        {subtitle && <p className="text-muted">{subtitle}</p>}
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </header>
  )
}

/** A bordered surface. A `p-*` class replaces its own padding. */
export function Card({ className, ...rest }: HTMLAttributes<HTMLDivElement>) {
  return <div className={cx('rounded-xl border border-line bg-surface', !/(^| )p-/.test(className ?? '') && 'p-4', className)} {...rest} />
}

export function SectionTitle({ children, action }: { children: ReactNode; action?: ReactNode }) {
  return (
    <div className="mb-3 flex min-h-12 items-center justify-between gap-3">
      <h2 className="text-lg font-semibold">{children}</h2>
      {action}
    </div>
  )
}

/** Says what is loading, but only after a moment, so a quick answer does not flash. */
export function Loading({ label }: { label?: string }) {
  const { t } = useLocale()
  const [shown, setShown] = useState(false)
  useEffect(() => {
    const timer = setTimeout(() => setShown(true), 300)
    return () => clearTimeout(timer)
  }, [])
  return (
    <div role="status" className="flex min-h-40 flex-col items-center justify-center gap-3 text-muted">
      {shown && <><Spinner className="size-8 text-primary" /><span>{label ?? t('جارٍ التحميل...', 'Loading...')}</span></>}
    </div>
  )
}

/** A failed load, in words, with a way to try again. */
export function LoadError({ error, onRetry, title }: { error: unknown; onRetry?: () => void; title?: string }) {
  const { t, pick } = useLocale()
  return (
    <Card role="alert" className="flex flex-wrap items-center justify-between gap-3">
      <div>
        {title && <p className="font-semibold">{title}</p>}
        <p>{pick(errorText(error))}</p>
      </div>
      {onRetry && <Button variant="outlined" onClick={onRetry}>{t('إعادة المحاولة', 'Try again')}</Button>}
    </Card>
  )
}

export function EmptyState({ icon: Icon, title, hint, action }: { icon?: LucideIcon; title: string; hint?: string; action?: ReactNode }) {
  return (
    <Card className="flex flex-col items-center gap-2 px-6 py-10 text-center">
      {Icon && <span className="mb-1 grid size-14 place-items-center rounded-2xl bg-soft text-on-soft"><Icon className="size-7" aria-hidden /></span>}
      <p className="font-semibold">{title}</p>
      {hint && <p className="max-w-md text-muted">{hint}</p>}
      {action && <div className="mt-2">{action}</div>}
    </Card>
  )
}

const tones = {
  neutral: 'bg-surface-variant text-ink',
  green: 'bg-soft text-on-soft',
  gold: 'bg-gold text-on-gold',
  danger: 'border border-danger text-danger',
  warning: 'border border-warning text-warning',
}
export function Badge({ tone = 'neutral', children }: { tone?: keyof typeof tones; children: ReactNode }) {
  return <span className={cx('inline-flex items-center gap-1 rounded-lg px-2.5 py-0.5 text-sm font-semibold whitespace-nowrap', tones[tone])}>{children}</span>
}

/** The first letter of a person's name. Decorative: the name is always written beside it. */
export function PersonInitial({ name, className }: { name?: string | null; className?: string }) {
  const first = name?.trim() ? [...name.trim()][0] : '؟'
  return <span aria-hidden className={cx('grid size-10 shrink-0 place-items-center rounded-full bg-soft font-semibold text-on-soft', className)}>{first}</span>
}
