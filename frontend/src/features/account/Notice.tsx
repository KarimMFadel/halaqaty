import { CircleAlert, CircleCheck, Info } from 'lucide-react'
import type { ReactNode } from 'react'
import { cx } from '@/ui'

const tones = {
  problem: { icon: CircleAlert, className: 'border border-danger text-danger', role: 'alert' },
  done: { icon: CircleCheck, className: 'bg-soft text-on-soft', role: 'status' },
  neutral: { icon: Info, className: 'bg-surface-variant text-ink', role: 'status' },
} as const

/** A message beside its cause, read once by a screen reader. */
export function Notice({ tone, children, action }: { tone: keyof typeof tones; children: ReactNode; action?: ReactNode }) {
  const { icon: Icon, className, role } = tones[tone]
  return (
    <div className={cx('flex flex-col gap-2 rounded-xl px-4 py-3', className)}>
      <div role={role} className="flex items-start gap-3">
        <Icon className="mt-1 size-5 shrink-0" aria-hidden />
        <div className="min-w-0 flex-1">{children}</div>
      </div>
      {action && <div className="ps-8">{action}</div>}
    </div>
  )
}
