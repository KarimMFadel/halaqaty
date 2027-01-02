import { EllipsisVertical } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState, type ComponentType, type ReactNode } from 'react'
import { IconButton } from './Button'
import { cx } from './cx'

export interface MenuItem {
  /** Tells apart two items that read the same. */
  id?: string
  label: string
  icon?: ComponentType<{ className?: string; 'aria-hidden'?: boolean }>
  danger?: boolean
  disabled?: boolean
  onSelect: () => void
}

/** The least space in pixels between a list and the side of the screen. */
const screenEdge = 8

interface MenuProps {
  label: string
  items: MenuItem[]
  icon?: MenuItem['icon'] & {}
  /** A button of another shape, instead of the icon. Its content is its name. */
  trigger?: { className: string; content: ReactNode }
  /** The button covers a whole card, and the list opens under the card instead of the button. */
  coversCard?: boolean
}

/** A small list of actions that floats by its button and closes on an outside press or Escape. */
export function Menu({ label, items, icon = EllipsisVertical, trigger, coversCard }: MenuProps) {
  const [open, setOpen] = useState(false)
  const root = useRef<HTMLDivElement>(null)
  const list = useRef<HTMLDivElement>(null)

  const close = () => {
    setOpen(false)
    root.current?.querySelector('button')?.focus()
  }

  // After every render, because new data may bring longer names while the list is open.
  useLayoutEffect(() => {
    if (!list.current) return
    list.current.style.translate = ''
    const { left, right } = list.current.getBoundingClientRect()
    const beyondEnd = right - (document.documentElement.clientWidth - screenEdge)
    const move = left < screenEdge ? screenEdge - left : beyondEnd > 0 ? -beyondEnd : 0
    if (move !== 0) list.current.style.translate = `${move}px`
  })

  useEffect(() => {
    if (!open) return
    list.current?.scrollIntoView({ block: 'nearest' })
    list.current?.querySelector<HTMLElement>('[role=menuitem]:not(:disabled)')?.focus()
    const outside = (event: PointerEvent) => !root.current?.contains(event.target as Node) && setOpen(false)
    // Only another width moves the button sideways. A keyboard on the screen changes the height.
    const width = document.documentElement.clientWidth
    const resized = () => document.documentElement.clientWidth !== width && close()
    document.addEventListener('pointerdown', outside)
    window.addEventListener('resize', resized)
    return () => {
      document.removeEventListener('pointerdown', outside)
      window.removeEventListener('resize', resized)
    }
  }, [open])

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
    <div ref={root} className={coversCard ? undefined : 'relative'}>
      {trigger
        ? <button type="button" aria-haspopup="menu" aria-expanded={open} onClick={() => setOpen(!open)} className={trigger.className}>{trigger.content}</button>
        : <IconButton icon={icon} label={label} aria-haspopup="menu" aria-expanded={open} onClick={() => setOpen(!open)} />}
      {open && (
        <div ref={list} role="menu" tabIndex={-1} aria-label={label} onKeyDown={move} className={cx('absolute top-full z-30 min-w-[min(13rem,80vw)] rounded-xl border border-line bg-surface py-1 text-ink shadow-lg', trigger ? 'start-0 max-h-80 w-max max-w-[min(20rem,80vw)] overflow-y-auto text-base font-normal [&_:focus-visible]:-outline-offset-3' : 'end-0')}>
          {items.map(({ id, label: text, icon: Icon, danger, disabled, onSelect }) => (
            <button key={id ?? text} type="button" role="menuitem" disabled={disabled} onClick={() => { close(); onSelect() }} className={cx('flex min-h-12 w-full items-center gap-3 px-4 text-start hover:bg-soft disabled:opacity-40', danger && 'text-danger')}>
              {Icon && <Icon className="size-5 shrink-0" aria-hidden />}
              <span className="min-w-0 break-words">{text}</span>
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
