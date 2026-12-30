import { useMutation } from '@tanstack/react-query'
import { TriangleAlert } from 'lucide-react'
import { useState } from 'react'
import { useLocale } from '@/i18n/locale'
import { clockTime, fullDate } from '@/lib/dates'
import { isolated } from '@/features/progress/quran'
import { Button, Dialog } from '@/ui'
import { overlapsOf, type OverlapWarning } from './planErrors'

/** Sessions that overlap, with the time both take. */
export function OverlapList({ warnings, timeZone }: { warnings: OverlapWarning[]; timeZone: string }) {
  const { t, language } = useLocale()
  return (
    <div className="rounded-xl border border-warning p-4">
      <p className="flex items-center gap-2 font-semibold text-warning">
        <TriangleAlert className="size-5 shrink-0" aria-hidden />{t('تنبيه: تداخل في المواعيد', 'Schedule overlap')}
      </p>
      <p className="text-sm text-muted">{t('للعلم فقط؛ يمكنك المشاركة في أي جلسة.', 'For your information; you may attend any session.')}</p>
      <ul className="mt-2 flex flex-col gap-2">
        {warnings.toSorted((a, b) => Date.parse(a.overlap_starts_at) - Date.parse(b.overlap_starts_at)).map((warning) => (
          <li key={warning.warning_id}>
            <p>{t(`${isolated(warning.first_circle_name)} و${isolated(warning.second_circle_name)}`, `${isolated(warning.first_circle_name)} overlaps ${isolated(warning.second_circle_name)}`)}</p>
            <p className="text-sm text-muted">
              {fullDate(warning.overlap_starts_at, language, timeZone)}{t('، ', ' · ')}
              {clockTime(warning.overlap_starts_at, language, timeZone)}–{clockTime(warning.overlap_ends_at, language, timeZone)}
            </p>
          </li>
        ))}
      </ul>
    </div>
  )
}

/** What a write adds to its body to accept the overlaps the person has read. */
export interface Confirmation {
  confirm_overlaps: boolean
  confirmed_warning_ids?: string[]
}

/**
 * Saves a plan. When it overlaps other sessions the server refuses it with a
 * list; `dialog` shows that list, and saving anyway names every overlap in it.
 * If the overlaps changed meanwhile, the new list is asked about again.
 */
export function usePlanSave({ timeZone, send, onSaved }: { timeZone: string; send: (confirmation: Confirmation) => Promise<unknown>; onSaved: () => void }) {
  const { t } = useLocale()
  const [overlaps, setOverlaps] = useState<OverlapWarning[]>([])
  // A confirmed save whose answer was lost may have worked. The next save must
  // repeat it exactly: another body would get a new key, and a second schedule.
  const [unanswered, setUnanswered] = useState<Confirmation | null>(null)
  const mutation = useMutation({
    mutationFn: send,
    onSuccess: onSaved,
    onError: (error, confirmation) => {
      const found = overlapsOf(error)
      setOverlaps(found)
      setUnanswered(found.length === 0 && confirmation.confirm_overlaps ? confirmation : null)
    },
  })
  const reviewLater = () => {
    setOverlaps([])
    mutation.reset()
  }
  return {
    save: () => mutation.mutate(unanswered ?? { confirm_overlaps: false }),
    isSaving: mutation.isPending,
    /** A failure other than overlaps. */
    error: overlapsOf(mutation.error).length > 0 ? null : mutation.error,
    dialog: overlaps.length > 0 && (
      <Dialog
        title={t('تعارض في المواعيد', 'Schedule conflicts')}
        busy={mutation.isPending}
        onClose={reviewLater}
        actions={
          <>
            <Button variant="text" onClick={reviewLater} disabled={mutation.isPending}>{t('مراجعة لاحقاً', 'Review later')}</Button>
            <Button onClick={() => mutation.mutate({ confirm_overlaps: true, confirmed_warning_ids: overlaps.map((warning) => warning.warning_id) })} busy={mutation.isPending}>{t('حفظ رغم ذلك', 'Save anyway')}</Button>
          </>
        }
      >
        <OverlapList warnings={overlaps} timeZone={timeZone} />
      </Dialog>
    ),
  }
}
