import { EllipsisVertical } from 'lucide-react'
import { useEffect, useRef, useState, type ComponentType, type ReactNode } from 'react'
import { IconButton } from './Button'
import { cx } from './cx'

export interface MenuItem {
  label: string
  icon?: ComponentType<{ className?: string; 'aria-hidden'?: boolean }>
  danger?: boolean
  disabled?: boolean
  onSelect: () => void
}

/** A small list of actions that floats by its button and closes on an outside press or Escape. */
export function Menu({ label, items, icon = EllipsisVertical }: { label: string; items: MenuItem[]; icon?: MenuItem['icon'] & {} }) {
  const [open, setOpen] = useState(false)
  const root = useRef<HTMLDivElement>(null)
  const list = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (!open) return
    list.current?.querySelector<HTMLElement>('[role=menuitem]:not(:disabled)')?.focus()
    const outside = (event: PointerEvent) => !root.current?.contains(event.target as Node) && setOpen(false)
    document.addEventListener('pointerdown', outside)
    return () => document.removeEventListener('pointerdown', outside)
  }, [open])

  const close = () => {
    setOpen(false)
    root.current?.querySelector('button')?.focus()
  }
  const move = (event: React.KeyboardEvent) => {
    if (event.key === 'Escape') return close()
    if (event.key === 'Tab') return setOpen(false)
    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return
    event.preventDefault()
    const options = [...(list.current?.querySelectorAll<HTMLElement>('[role=menuitem]:not(:disabled)') ?? [])]
    const step = event.key === 'ArrowDown' ? 1 : -1
    options[(options.indexOf(document.activeElement as HTMLElement) + step + options.length) % options.length]?.focus()
  }

  if (items.length === 0) return null
  return (
    <div ref={root} className="relative">
      <IconButton icon={icon} label={label} aria-haspopup="menu" aria-expanded={open} onClick={() => setOpen(!open)} />
      {open && (
        <div ref={list} role="menu" tabIndex={-1} aria-label={label} onKeyDown={move} className="absolute end-0 top-full z-30 min-w-52 rounded-xl border border-line bg-surface py-1 shadow-lg">
          {items.map(({ label: text, icon: Icon, danger, disabled, onSelect }) => (
            <button key={text} type="button" role="menuitem" disabled={disabled} onClick={() => { close(); onSelect() }} className={cx('flex min-h-12 w-full items-center gap-3 px-4 text-start hover:bg-soft disabled:opacity-40', danger && 'text-danger')}>
              {Icon && <Icon className="size-5 shrink-0" aria-hidden />}
              {text}
            </button>
          ))}
        </div>
      )}
    </div>
  )
}

/** Links or buttons that switch between parts of one page. Scrolls sideways on narrow screens. */
export function TabBar({ label, children }: { label: string; children: ReactNode }) {
  return <nav aria-label={label} className="flex gap-1 overflow-x-auto border-b border-line">{children}</nav>
}
/** The class of one tab, for `NavLink` or a button. */
export const tabClass = (active: boolean) =>
  cx('flex min-h-12 shrink-0 items-center gap-2 border-b-3 px-4 font-semibold', active ? 'border-primary text-primary' : 'border-transparent text-muted hover:text-ink')
