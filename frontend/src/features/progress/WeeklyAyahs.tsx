import { useState } from 'react'
import type { Schema } from '@/api/client'
import { cx } from '@/ui'
import { useProgressLabels } from './labels'
import { Panel } from './parts'

type Bucket = Schema<'ProgressStats'>['buckets'][number]

/** A clean, even top for an axis that has a mark at its half. */
export function axisTop(largest: number) {
  if (largest <= 2) return 2
  const step = 10 ** Math.floor(Math.log10(largest))
  const top = [1, 1.2, 1.6, 2, 3, 4, 6, 8, 10].map((times) => Math.ceil(times * step)).find((value) => value >= largest) ?? largest
  return top % 2 === 0 ? top : top + 1
}

/** Recited Ayahs of each of the latest weeks, oldest first in reading order. */
export function WeeklyAyahs({ buckets }: { buckets: Bucket[] }) {
  const { t, day } = useProgressLabels()
  const [active, setActive] = useState<number | null>(null)
  const largest = Math.max(...buckets.map((bucket) => bucket.recited_ayahs), 0)
  if (largest === 0) return null
  const top = axisTop(largest)
  const week = (bucket: Bucket) => t(`أسبوع ${day(bucket.bucket_start)}`, `Week of ${day(bucket.bucket_start)}`)
  const shown = active === null ? undefined : buckets[active]
  return (
    <Panel title={t('الآيات المسموعة كل أسبوع', 'Recited Ayahs each week')} action={<p aria-hidden className="min-h-6 text-sm">{shown && <><strong>{shown.recited_ayahs}</strong> <span className="text-muted">{week(shown)}</span></>}</p>}>
      <div aria-hidden className="grid grid-cols-[auto_1fr] gap-x-3 text-xs text-muted">
        <div className="flex h-44 flex-col justify-between text-end tabular-nums">{[top, top / 2, 0].map((value) => <span key={value} className="flex h-0 items-center justify-end">{value}</span>)}</div>
        <div className="relative h-44">
          {[0, 50, 100].map((height) => <span key={height} className="absolute inset-x-0 border-t border-line/60" style={{ bottom: `${height}%` }} />)}
          <div className="absolute inset-0 flex" onPointerLeave={() => setActive(null)}>
            {buckets.map((bucket, index) => (
              <div key={bucket.bucket_start} onPointerEnter={() => setActive(index)} onPointerDown={() => setActive(index)} className={cx('flex h-full flex-1 items-end justify-center rounded-t-lg px-0.5', active === index && 'bg-soft/60')}>
                <span className="w-full max-w-6 rounded-t bg-primary forced-colors:bg-[Highlight]" style={{ height: `${(bucket.recited_ayahs / top) * 100}%` }} />
              </div>
            ))}
          </div>
        </div>
        <span />
        <div className="flex pt-2">
          {buckets.map((bucket, index) => {
            const weeksBeforeLast = buckets.length - 1 - index
            // Few weeks are named, and fewer on a phone, so the names never meet.
            return (
              <span key={bucket.bucket_start} className={cx('flex w-0 flex-1 whitespace-nowrap', weeksBeforeLast === 0 ? 'justify-end' : 'justify-center')}>
                {weeksBeforeLast % 3 === 0 && <span className={weeksBeforeLast % 6 === 0 ? undefined : 'max-sm:hidden'}>{day(bucket.bucket_start)}</span>}
              </span>
            )
          })}
        </div>
      </div>
      <details>
        <summary className="flex min-h-12 items-center font-semibold text-primary">{t('عرض الأرقام في جدول', 'Show the numbers in a table')}</summary>
        <table className="w-full max-w-md text-start">
          <thead><tr className="text-sm text-muted"><th scope="col" className="py-2 text-start font-normal">{t('الأسبوع', 'Week')}</th><th scope="col" className="py-2 text-end font-normal">{t('الآيات المسموعة', 'Recited Ayahs')}</th></tr></thead>
          <tbody>
            {buckets.map((bucket) => (
              <tr key={bucket.bucket_start} className="border-t border-line"><th scope="row" className="py-2 text-start font-normal">{week(bucket)}</th><td className="py-2 text-end tabular-nums">{bucket.recited_ayahs}</td></tr>
            ))}
          </tbody>
        </table>
      </details>
    </Panel>
  )
}
