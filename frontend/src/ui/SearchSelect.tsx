import { ChevronDown } from 'lucide-react'
import { useEffect, useId, useRef, useState } from 'react'
import { useLocale } from '@/i18n/locale'
import { matchesName } from '@/lib/nameKey'
import { cx } from './cx'

export interface SearchOption {
  value: string
  title: string
  detail?: string
  /** Everything a search may match, when it is more than the title. */
  search?: string
}

interface SearchSelectProps {
  label: string
  /** What the closed field shows. */
  shown: string
  value: string | null
  /** Built only when the list opens. */
  options: () => SearchOption[]
  onChange: (value: string) => void
  searchLabel: string
  error?: string | null
  disabled?: boolean
}

/** A long list with a search box. It floats by its field and closes on an outside press or Escape. */
export function SearchSelect({ label, shown, value, options, onChange, searchLabel, error, disabled }: SearchSelectProps) {
  const id = useId()
  const [isOpen, setOpen] = useState(false)
  const root = useRef<HTMLDivElement>(null)
  const button = useRef<HTMLButtonElement>(null)

  useEffect(() => {
    if (!isOpen) return
    const outside = (event: PointerEvent) => !root.current?.contains(event.target as Node) && setOpen(false)
    document.addEventListener('pointerdown', outside)
    return () => document.removeEventListener('pointerdown', outside)
  }, [isOpen])

  const close = () => {
    setOpen(false)
    button.current?.focus()
  }
  return (
    <div ref={root} className="relative flex flex-col gap-1.5">
      <span id={`${id}-label`} className="text-sm font-semibold">{label}</span>
      <button
        ref={button}
        type="button"
        disabled={disabled}
        aria-haspopup="listbox"
        aria-expanded={isOpen}
        aria-labelledby={`${id}-label ${id}-shown`}
        aria-describedby={error ? `${id}-error` : undefined}
        data-invalid={error ? true : undefined}
        onClick={() => setOpen(!isOpen)}
        className={cx('flex min-h-12 w-full items-center justify-between gap-2 rounded-lg border bg-surface px-3 py-2 text-start disabled:opacity-50', error ? 'border-danger' : 'border-outline')}
      >
        <span id={`${id}-shown`} className={cx('min-w-0 truncate', value === null && 'text-muted')}>{shown}</span>
        <ChevronDown className="size-5 shrink-0 text-muted" aria-hidden />
      </button>
      {isOpen && (
        <OptionList
          options={options}
          value={value}
          label={label}
          searchLabel={searchLabel}
          onClose={close}
          onLeave={() => setOpen(false)}
          onChoose={(chosen) => { close(); onChange(chosen) }}
        />
      )}
      {error && <p id={`${id}-error`} role="alert" className="text-sm text-danger">{error}</p>}
    </div>
  )
}

interface OptionListProps extends Pick<SearchSelectProps, 'options' | 'value' | 'label' | 'searchLabel'> {
  onClose: () => void
  onLeave: () => void
  onChoose: (value: string) => void
}

function OptionList({ options, value, label, searchLabel, onClose, onLeave, onChoose }: OptionListProps) {
  const { t } = useLocale()
  const id = useId()
  const [all] = useState(options)
  const [query, setQuery] = useState('')
  const [active, setActive] = useState(() => Math.max(0, all.findIndex((option) => option.value === value)))
  const list = useRef<HTMLUListElement>(null)
  const search = useRef<HTMLInputElement>(null)
  const found = all.filter((option) => matchesName(query, option.search ?? option.title))

  useEffect(() => search.current?.focus(), [])
  useEffect(() => {
    // Only the list itself scrolls, never the page.
    const row = list.current?.children[active] as HTMLElement | undefined
    if (!row || !list.current) return
    const { scrollTop, clientHeight } = list.current
    if (row.offsetTop < scrollTop || row.offsetTop + row.offsetHeight > scrollTop + clientHeight) {
      list.current.scrollTop = row.offsetTop - clientHeight / 2 + row.offsetHeight / 2
    }
  }, [active, query])

  const press = (event: React.KeyboardEvent) => {
    if (event.key === 'Tab') return onLeave()
    if (event.key === 'Escape') {
      event.stopPropagation()
      return onClose()
    }
    if (event.key === 'Enter') {
      event.preventDefault()
      const chosen = found[active]
      if (chosen) onChoose(chosen.value)
      return
    }
    const step = { ArrowDown: 1, ArrowUp: -1, PageDown: 8, PageUp: -8 }[event.key]
    if (!step) return
    event.preventDefault()
    setActive(Math.min(found.length - 1, Math.max(0, active + step)))
  }
  return (
    <div className="absolute inset-x-0 top-full z-30 mt-1 overflow-hidden rounded-xl border border-line bg-surface shadow-lg">
      <input
        ref={search}
        role="combobox"
        aria-label={searchLabel}
        aria-expanded
        aria-controls={`${id}-list`}
        aria-activedescendant={found[active] ? `${id}-${active}` : undefined}
        placeholder={searchLabel}
        autoComplete="off"
        value={query}
        onChange={(event) => { setQuery(event.target.value); setActive(0) }}
        onKeyDown={press}
        className="min-h-12 w-full border-b border-line bg-surface px-3 text-ink placeholder:text-muted/80 focus:border-b-primary focus-visible:outline-none"
      />
      <ul ref={list} id={`${id}-list`} role="listbox" aria-label={label} className="relative max-h-64 overflow-y-auto py-1">
        {found.map((option, index) => (
          // The keyboard works through the search box above, which keeps the focus.
          // eslint-disable-next-line jsx-a11y/click-events-have-key-events
          <li
            key={option.value}
            id={`${id}-${index}`}
            role="option"
            aria-selected={option.value === value}
            onClick={() => onChoose(option.value)}
            className={cx('flex min-h-12 cursor-pointer items-center justify-between gap-3 px-3 py-2 hover:bg-soft', index === active && 'bg-soft', option.value === value && 'font-semibold text-primary')}
          >
            <span>{option.title}</span>
            {option.detail && <span className="shrink-0 text-sm text-muted">{option.detail}</span>}
          </li>
        ))}
      </ul>
      {found.length === 0 && <p role="status" className="px-3 pb-3 text-muted">{t('لا توجد نتائج', 'No results')}</p>}
    </div>
  )
}
