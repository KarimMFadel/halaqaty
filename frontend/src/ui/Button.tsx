import type { ButtonHTMLAttributes, ComponentType } from 'react'
import { Link, type LinkProps } from 'react-router'
import { cx } from './cx'

type Variant = 'filled' | 'outlined' | 'text' | 'danger'
type Icon = ComponentType<{ className?: string; 'aria-hidden'?: boolean }>

const base =
  'inline-flex min-h-12 items-center justify-center gap-2 rounded-xl px-5 py-2 text-center font-semibold transition-colors disabled:cursor-not-allowed disabled:opacity-40'
const variants: Record<Variant, string> = {
  filled: 'bg-primary text-on-primary enabled:hover:bg-primary-hover',
  outlined: 'border border-outline text-primary hover:bg-soft',
  text: 'text-primary hover:bg-soft px-3',
  danger: 'bg-danger text-on-danger hover:opacity-90',
}

interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: Variant
  icon?: Icon
  /** Shows that the action is running and stops a second press. */
  busy?: boolean
}

export function Button({ variant = 'filled', icon: Icon, busy, className, children, disabled, ...rest }: ButtonProps) {
  return (
    <button type="button" className={cx(base, variants[variant], className)} disabled={disabled || busy} aria-busy={busy || undefined} {...rest}>
      {busy ? <Spinner /> : Icon && <Icon className="size-5 shrink-0" aria-hidden />}
      {children}
    </button>
  )
}

/** A link that looks like a button. */
export function LinkButton({ variant = 'filled', icon: Icon, className, children, ...rest }: LinkProps & { variant?: Variant; icon?: Icon; children?: React.ReactNode }) {
  return (
    <Link className={cx(base, variants[variant], variant === 'filled' && 'hover:bg-primary-hover', className as string)} {...rest}>
      {Icon && <Icon className="size-5 shrink-0" aria-hidden />}
      {children}
    </Link>
  )
}

/** A square button with an icon only. `label` is what screen readers and the tooltip say. */
export function IconButton({ icon: Icon, label, className, ...rest }: Omit<ButtonHTMLAttributes<HTMLButtonElement>, 'children'> & { icon: Icon; label: string }) {
  return (
    <button type="button" aria-label={label} title={label} className={cx('inline-grid size-12 shrink-0 place-items-center rounded-xl text-current hover:bg-soft disabled:cursor-not-allowed disabled:opacity-40', className)} {...rest}>
      <Icon className="size-5" aria-hidden />
    </button>
  )
}

export function Spinner({ className }: { className?: string }) {
  return <span aria-hidden className={cx('inline-block size-5 shrink-0 animate-spin rounded-full border-2 border-current border-e-transparent', className)} />
}
