import { useId, type InputHTMLAttributes, type ReactNode, type SelectHTMLAttributes, type TextareaHTMLAttributes } from 'react'
import { cx } from './cx'

const control =
  'w-full min-h-12 rounded-lg border border-outline bg-surface px-3 py-2 text-ink placeholder:text-muted/80 focus:border-primary aria-invalid:border-danger disabled:opacity-50'

interface FieldProps {
  label: string
  hint?: ReactNode
  error?: string | null
}

function Field({ id, label, hint, error, children }: FieldProps & { id: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-1.5">
      <label htmlFor={id} className="text-sm font-semibold">{label}</label>
      {children}
      {hint && <p id={`${id}-hint`} className="text-sm text-muted">{hint}</p>}
      {error && <p id={`${id}-error`} role="alert" className="text-sm text-danger">{error}</p>}
    </div>
  )
}

const describe = (id: string, hint: ReactNode, error?: string | null) =>
  ({
    id,
    'aria-invalid': error ? true : undefined,
    'aria-describedby': cx(hint ? `${id}-hint` : null, error ? `${id}-error` : null) || undefined,
  }) as const

export function TextField({ label, hint, error, className, ...rest }: FieldProps & InputHTMLAttributes<HTMLInputElement>) {
  const id = useId()
  return (
    <Field {...{ id, label, hint, error }}>
      <input {...describe(id, hint, error)} className={cx(control, className)} {...rest} />
    </Field>
  )
}

export function TextArea({ label, hint, error, className, ...rest }: FieldProps & TextareaHTMLAttributes<HTMLTextAreaElement>) {
  const id = useId()
  return (
    <Field {...{ id, label, hint, error }}>
      <textarea rows={3} {...describe(id, hint, error)} className={cx(control, className)} {...rest} />
    </Field>
  )
}

/** A native list: it opens in place and closes on an outside press. */
export function SelectField({ label, hint, error, className, children, ...rest }: FieldProps & SelectHTMLAttributes<HTMLSelectElement>) {
  const id = useId()
  return (
    <Field {...{ id, label, hint, error }}>
      <select {...describe(id, hint, error)} className={cx(control, className)} {...rest}>{children}</select>
    </Field>
  )
}

export function Checkbox({ label, className, ...rest }: { label: ReactNode } & Omit<InputHTMLAttributes<HTMLInputElement>, 'type'>) {
  return (
    <label className={cx('flex min-h-12 items-center gap-3', className)}>
      <input type="checkbox" className="size-5 shrink-0 accent-primary" {...rest} />
      <span>{label}</span>
    </label>
  )
}
