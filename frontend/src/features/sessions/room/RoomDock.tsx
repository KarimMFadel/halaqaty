import type { ReactNode } from 'react'

/** The main button of the moment, with at most one beside it, kept at the bottom of its column. */
export function RoomDock({ children }: { children: ReactNode }) {
  return (
    <div className="sticky bottom-0 z-10 -mx-4 mt-auto flex gap-2 border-t border-line bg-surface px-4 py-3 lg:-mx-6 lg:px-6 [&>:first-child]:flex-3 [&>:nth-child(2)]:min-w-24 [&>:nth-child(2)]:flex-1 [&>*]:rounded-lg">
      {children}
    </div>
  )
}
