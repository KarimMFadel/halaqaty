import { X } from 'lucide-react'
import { useId, useLayoutEffect, useRef, type ReactNode } from 'react'
import { useLocale } from '@/i18n/locale'
import { Button, IconButton } from './Button'

/** A modal dialog. Render it only while it is open; Escape and an outside press close it unless `busy`. */
export function Dialog({ title, onClose, busy, children, actions }: { title: string; onClose: () => void; busy?: boolean; children?: ReactNode; actions?: ReactNode }) {
  const { t } = useLocale()
  const ref = useRef<HTMLDialogElement>(null)
  const titleId = useId()
  // A layout effect cleans up while the dialog is still in the page, and only then does closing give the focus back.
  useLayoutEffect(() => {
    const dialog = ref.current
    dialog?.showModal()
    return () => dialog?.close()
  }, [])
  return (
    // The press on the backdrop is a shortcut; the close button does the same by keyboard.
    // eslint-disable-next-line jsx-a11y/click-events-have-key-events, jsx-a11y/no-noninteractive-element-interactions
    <dialog
      ref={ref}
      aria-labelledby={titleId}
      onCancel={(event) => {
        // A file picker inside the dialog sends its own cancel event.
        if (event.target !== ref.current) return
        // On a repeated Escape the browser closes the dialog whatever this says, and `onClose` answers.
        if (!event.cancelable) return
        event.preventDefault()
        if (!busy) onClose()
      }}
      onClose={() => {
        // It opens again first, because the answer may be to stay, or to ask in a second dialog.
        if (ref.current?.open !== false) return
        ref.current.showModal()
        if (!busy) onClose()
      }}
      onClick={(event) => event.target === ref.current && !busy && onClose()}
      className="m-auto w-[min(32rem,calc(100vw-2rem))] rounded-3xl bg-surface p-0 text-ink"
    >
      <div className="flex max-h-[85dvh] flex-col gap-4 overflow-y-auto p-6">
        <div className="flex items-start justify-between gap-2">
          <h2 id={titleId} className="text-xl font-semibold text-title">{title}</h2>
          <IconButton icon={X} label={t('إغلاق', 'Close')} onClick={onClose} disabled={busy} className="-me-3 -mt-2" />
        </div>
        {children}
        {actions && <div className="flex flex-wrap justify-end gap-2">{actions}</div>}
      </div>
    </dialog>
  )
}

/** Asks before an action that is hard to undo. */
export function ConfirmDialog({ title, children, confirm, danger, busy, error, onConfirm, onClose }: { title: string; children?: ReactNode; confirm: string; danger?: boolean; busy?: boolean; error?: string | null; onConfirm: () => void; onClose: () => void }) {
  const { t } = useLocale()
  return (
    <Dialog
      title={title}
      onClose={onClose}
      busy={busy}
      actions={
        <>
          <Button variant="text" onClick={onClose} disabled={busy}>{t('إلغاء', 'Cancel')}</Button>
          <Button variant={danger ? 'danger' : 'filled'} onClick={onConfirm} busy={busy}>{confirm}</Button>
        </>
      }
    >
      {children}
      {error && <p role="alert" className="text-danger">{error}</p>}
    </Dialog>
  )
}
