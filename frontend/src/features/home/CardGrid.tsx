import { useSyncExternalStore, type ReactNode } from 'react'
import { cx } from '@/ui'

export interface Cell { id: string; content: ReactNode }

const narrow = '(width < 40rem)'
/** Whether Home has the small layout of the phone. The same width as the `sm:` classes. */
export const useIsNarrow = () =>
  useSyncExternalStore((onChange) => {
    const query = matchMedia(narrow)
    query.addEventListener('change', onChange)
    return () => query.removeEventListener('change', onChange)
  }, () => matchMedia(narrow).matches)

// How a row of one, two or three cards fills the 12 columns of a wide screen.
const leadingSpans = [['xl:col-span-12'], ['xl:col-span-7', 'xl:col-span-5'], ['xl:col-span-5', 'xl:col-span-4', 'xl:col-span-3']]
const evenSpans = [['xl:col-span-12'], ['xl:col-span-6', 'xl:col-span-6'], ['xl:col-span-4', 'xl:col-span-4', 'xl:col-span-4']]

/** Cards in rows of up to three, so that a missing one leaves no hole. On a middle width there are two in a row. */
export function CardGrid({ cells }: { cells: Cell[] }) {
  const rows = Array.from({ length: Math.ceil(cells.length / 3) }, (_, row) => cells.slice(row * 3, row * 3 + 3))
  return (
    <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-12">
      {rows.flatMap((row, rowIndex) =>
        row.map(({ id, content }, index) => (
          <div key={id} className={cx('min-w-0', index === 0 && row.length !== 2 && 'sm:col-span-2', (rowIndex === 0 ? leadingSpans : evenSpans)[row.length - 1]![index])}>{content}</div>
        )))}
    </div>
  )
}

/** Small cards side by side. One alone, or one too many, takes the full width. */
export const Tiles = ({ cells }: { cells: Cell[] }) => (
  <div className="flex flex-wrap gap-2">{cells.map(({ id, content }) => <div key={id} className="min-w-0 flex-[1_1_9rem]">{content}</div>)}</div>
)
