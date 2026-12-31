import { useEffect, useRef, useState, type ReactNode } from 'react'
import { cx, type MenuItem } from '@/ui'

export interface RoomMenuItem extends MenuItem {
  /** What it means, in a smaller line under it. */
  detail?: string
}

interface FloatingProps {
  isOpen: boolean
  onClose: () => void
  /** Above the button when it sits at the bottom of the screen. */
  isAbove?: boolean
  children: ReactNode
}

/** A box that floats by its button and closes on an outside press or Escape. Place both in a `relative` parent. */
export function Floating({ isOpen, onClose, isAbove, children }: FloatingProps) {
  const box = useRef<HTMLDivElement>(null)
  const latestClose = useRef(onClose)
  useEffect(() => { latestClose.current = onClose })
  useEffect(() => {
    if (!isOpen) return
    const parent = box.current?.parentElement
    box.current?.querySelector<HTMLElement>('button:not(:disabled)')?.focus()
    const outside = (event: PointerEvent) => !parent?.contains(event.target as Node) && latestClose.current()
    const escape = (event: KeyboardEvent) => {
      if (event.key !== 'Escape') return
      latestClose.current()
      parent?.querySelector('button')?.focus()
    }
    document.addEventListener('pointerdown', outside)
    document.addEventListener('keydown', escape)
    return () => {
      document.removeEventListener('pointerdown', outside)
      document.removeEventListener('keydown', escape)
    }
  }, [isOpen])
  if (!isOpen) return null
  return (
    <div
      ref={box}
      className={cx('absolute end-0 z-30 max-h-[60dvh] w-72 max-w-[calc(100vw-1.5rem)] overflow-y-auto rounded-xl border border-outline bg-surface p-1.5 text-start text-ink shadow-lg', isAbove ? 'bottom-full mb-1' : 'top-full mt-1')}
    >
      {children}
    </div>
  )
}

export function MenuLine({ label, detail, icon: Icon, danger, disabled, onSelect, ...rest }: RoomMenuItem & { role?: 'menuitem' }) {
  return (
    <button type="button" disabled={disabled} onClick={onSelect} className="flex min-h-12 w-full items-center gap-3 rounded-lg px-3 py-2 text-start hover:bg-soft disabled:opacity-40" {...rest}>
      {Icon && <Icon className="size-5 shrink-0" aria-hidden />}
      <span className={cx(danger && 'text-danger')}>
        {label}
        {detail && <span className="block text-sm text-muted">{detail}</span>}
      </span>
    </button>
  )
}

interface RoomMenuProps {
  /** The menu's name, and the button's when it shows only an icon. */
  label: string
  items: RoomMenuItem[]
  isAbove?: boolean
  disabled?: boolean
  className?: string
  children: ReactNode
}

/** A list of actions behind any button. */
export function RoomMenu({ label, items, isAbove, disabled, className, children }: RoomMenuProps) {
  const [isOpen, setOpen] = useState(false)
  const move = (event: React.KeyboardEvent<HTMLDivElement>) => {
    if (event.key === 'Tab') return setOpen(false)
    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return
    event.preventDefault()
    const options = [...event.currentTarget.querySelectorAll<HTMLElement>('[role=menuitem]:not(:disabled)')]
    const step = event.key === 'ArrowDown' ? 1 : -1
    options[(options.indexOf(document.activeElement as HTMLElement) + step + options.length) % options.length]?.focus()
  }
  return (
    <div className="relative">
      <button type="button" aria-label={label} aria-haspopup="menu" aria-expanded={isOpen} disabled={disabled} onClick={() => setOpen(!isOpen)} className={className}>
        {children}
      </button>
      <Floating isOpen={isOpen && !disabled} onClose={() => setOpen(false)} isAbove={isAbove}>
        <div role="menu" tabIndex={-1} aria-label={label} onKeyDown={move}>
          {items.map((item) => (
            <MenuLine key={item.label} role="menuitem" {...item} onSelect={() => { setOpen(false); item.onSelect() }} />
          ))}
        </div>
      </Floating>
    </div>
  )
}
