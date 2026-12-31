import type { InfiniteData, UseInfiniteQueryResult, UseQueryResult } from '@tanstack/react-query'
import { Lock, Search, SearchX } from 'lucide-react'
import { useId, type ReactNode } from 'react'
import { ApiError } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { Button, Card, cx, EmptyState, Loading, LoadError, Spinner } from '@/ui'
import type { StatusLabel } from './labels'
import { isUnavailable } from './queries'

/** The words of a failure that waiting or a better connection may solve. */
export function RetryNote({ message, onRetry }: { message: string; onRetry: () => void }) {
  const { t } = useLocale()
  return (
    <div role="alert" className="flex flex-wrap items-center justify-between gap-2 text-sm text-muted">
      <span>{message}</span>
      <Button variant="text" onClick={onRetry}>{t('إعادة المحاولة', 'Retry')}</Button>
    </div>
  )
}

/** A card whose rows reach its edges, divided by lines. */
export function RowList({ children }: { children: ReactNode }) {
  return <div className="overflow-hidden rounded-xl border border-line bg-surface"><ul className="divide-y divide-line">{children}</ul></div>
}

/** Stands in for data the reader may not see, without saying what it was. */
export function Unavailable({ title, action }: { title?: string; action?: ReactNode }) {
  const { t } = useLocale()
  return <EmptyState icon={Lock} title={title ?? t('هذه البيانات غير متاحة', 'This is not available')} hint={t('قد لا تكون متاحة لك الآن.', 'It may no longer be available to you.')} action={action} />
}

type SectionProps<T> = {
  query: UseQueryResult<T> | UseInfiniteQueryResult<T>
  /** Replaces the general "not available" title. */
  unavailableTitle?: string
  /** Said above content that could not be refreshed. */
  staleMessage?: string
  children: (data: T) => ReactNode
}

/** One part of a page: its first load, its failure, or its content. Lost access hides what was loaded before. */
export function Section<T>({ query, unavailableTitle, staleMessage, children }: SectionProps<T>) {
  const { t } = useLocale()
  const { data, error } = query
  const retry = () => void query.refetch()
  if (isUnavailable(error)) return <Unavailable title={unavailableTitle} />
  if (data === undefined) return error ? <LoadError error={error} onRetry={retry} /> : <Loading label={t('جارٍ تحميل التقدم...', 'Loading progress...')} />
  const isStale = error && !('isFetchNextPageError' in query && query.isFetchNextPageError)
  return (
    <>
      {isStale && <RetryNote message={staleMessage ?? t('قد لا تكون هذه أحدث البيانات.', 'This may not be the latest data.')} onRetry={retry} />}
      {children(data)}
    </>
  )
}

/** Loads the next page when the reader nears the end of a list. A failed page keeps the rows and offers a retry. */
export function NextPage<T>({ query }: { query: UseInfiniteQueryResult<InfiniteData<T>> }) {
  const { t } = useLocale()
  const { hasNextPage, isFetchNextPageError, isFetching, fetchNextPage } = query
  if (!hasNextPage) return null
  if (isFetchNextPageError) {
    return <RetryNote message={t('تعذر تحميل بقية السجلات.', 'Could not load more records.')} onRetry={() => void fetchNextPage()} />
  }
  const watch = (element: HTMLDivElement | null) => {
    if (!element || isFetching) return
    const observer = new IntersectionObserver(([entry]) => { if (entry?.isIntersecting) void fetchNextPage() }, { rootMargin: '400px' })
    observer.observe(element)
    return () => observer.disconnect()
  }
  return (
    <div ref={watch} role="status" aria-label={t('جارٍ التحميل', 'Loading')} className="flex min-h-16 items-center justify-center text-primary">
      <Spinner />
    </div>
  )
}

/** A status as an icon with its name, never by colour alone. */
export function StatusChip({ label: { icon: Icon, text }, tone = 'soft' }: { label: StatusLabel; tone?: 'soft' | 'gold' }) {
  const { pick } = useLocale()
  return (
    <span className={cx('inline-flex w-fit items-center gap-1.5 rounded-full px-3 py-0.5 text-sm font-semibold', tone === 'gold' ? 'bg-gold text-on-gold' : 'bg-soft text-on-soft')}>
      <Icon className="size-4 shrink-0" aria-hidden />{pick(text)}
    </span>
  )
}

/** How much is covered. The percent is always written beside it, so screen readers skip the bar. */
export function CoverageBar({ percent, className }: { percent: number; className?: string }) {
  return (
    <span aria-hidden className={cx('block h-2 overflow-hidden rounded-full bg-soft forced-colors:border', className)}>
      <span className="block h-full rounded-full bg-primary forced-colors:bg-[Highlight]" style={{ width: `${Math.min(100, Math.max(0, percent))}%` }} />
    </span>
  )
}

interface SegmentsProps<T extends string> {
  /** Names the group for screen readers. */
  name: string
  options: readonly (readonly [value: T, label: string])[]
  selected: T
  onSelect: (value: T) => void
  disabled?: boolean
}

/** One choice out of a few, side by side. */
export function Segments<T extends string>({ name, options, selected, onSelect, disabled }: SegmentsProps<T>) {
  const group = useId()
  return (
    <fieldset disabled={disabled} className="flex w-full flex-wrap gap-1 rounded-xl border border-line bg-surface p-1 sm:w-fit">
      <legend className="sr-only">{name}</legend>
      {options.map(([value, label]) => (
        <label key={value} className={cx('flex min-h-11 flex-1 cursor-pointer items-center justify-center rounded-lg px-4 text-center font-semibold whitespace-nowrap has-focus-visible:outline-3 has-focus-visible:outline-primary', value === selected ? 'bg-primary text-on-primary' : 'text-muted hover:bg-soft hover:text-ink')}>
          <input type="radio" name={group} value={value} checked={value === selected} onChange={() => onSelect(value)} className="sr-only" />
          {label}
        </label>
      ))}
    </fieldset>
  )
}

export function SearchField({ label, value, onChange, numeric }: { label: string; value: string; onChange: (value: string) => void; numeric?: boolean }) {
  return (
    <label className="relative block w-full sm:max-w-sm">
      <span className="sr-only">{label}</span>
      <Search className="pointer-events-none absolute start-3 top-1/2 size-5 -translate-y-1/2 text-muted" aria-hidden />
      <input
        type="search"
        inputMode={numeric ? 'numeric' : 'search'}
        autoComplete="off"
        placeholder={label}
        value={value}
        onChange={(event) => onChange(event.target.value)}
        className="min-h-12 w-full rounded-lg border border-outline bg-surface ps-11 pe-3 text-ink placeholder:text-muted focus:border-primary"
      />
    </label>
  )
}

export function NoResults({ hint, onClear }: { hint: string; onClear: () => void }) {
  const { t } = useLocale()
  return <EmptyState icon={SearchX} title={t('لا توجد نتائج لهذا البحث', 'No results')} hint={hint} action={<Button variant="outlined" onClick={onClear}>{t('مسح البحث', 'Clear search')}</Button>} />
}

/** A titled card, the frame most parts of these pages share. */
export function Panel({ title, action, children, className }: { title: string; action?: ReactNode; children: ReactNode; className?: string }) {
  return (
    <Card className={cx('flex flex-col gap-3 p-5', className)}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-lg font-semibold">{title}</h2>
        {action}
      </div>
      {children}
    </Card>
  )
}

export const isOffline = (error: unknown) => error instanceof ApiError && error.status === 0
export const isRateLimited = (error: unknown) => error instanceof ApiError && error.status === 429
export const tooManyRequests = ['محاولات كثيرة. انتظر دقيقة ثم حاول مرة أخرى.', 'Too many attempts. Wait a minute, then try again.'] as const
