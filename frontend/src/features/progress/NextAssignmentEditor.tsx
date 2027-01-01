import { useInfiniteQuery, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Check } from 'lucide-react'
import { useState } from 'react'
import { api, unwrap, type Schema } from '@/api/client'
import { Button, Loading } from '@/ui'
import { assignmentParts, canSave, clearPart, emptyDraft, partOf, setPart, shownRange, togglePart, type AssignmentDraft, type AssignmentPartName, type OpenPart } from './assignment'
import { useProgressLabels } from './labels'
import { PartText } from './NextAssignmentCard'
import { firstRange, lastRecitation, placeAfter } from './nextPlace'
import { isOffline, isRateLimited, Panel, RetryNote, StatusChip, tooManyRequests } from './parts'
import { circleAssignmentsQuery, isUnavailable, quranDivisionsQuery, sessionsQuery } from './queries'
import { rangeText, sameRange, type AyahRange } from './quran'
import { RangeFields } from './RangeFields'

interface EditorProps {
  circleId: string
  studentId: string
  completedRoundType?: string
  onSaved?: () => void
}

/**
 * Where a circle's current staff set what a student prepares for next time.
 * Nothing shows for a reader who may not, or a person who is not a current student.
 */
export function NextAssignmentEditor({ circleId, studentId, completedRoundType, onSaved }: EditorProps) {
  const { t } = useProgressLabels()
  const { data, error, refetch } = useQuery(circleAssignmentsQuery(circleId))
  if (isUnavailable(error)) return null
  if (!data && error) {
    return <RetryNote message={t('تعذر تحميل واجب المرة القادمة.', 'Could not load the next assignment.')} onRetry={() => void refetch()} />
  }
  const student = data?.find((entry) => entry.student_id === studentId)
  if (data && !student) return null
  return (
    <Panel title={t('واجب المرة القادمة', 'Next assignment')}>
      <p className="text-sm text-muted">
        {t('يحدده المعلم أو المشرف في أي وقت، ويبدأ من الجلسة القادمة.', 'A teacher or supervisor sets it at any time. It starts from the next session.')}
      </p>
      {student ? <AssignmentForm circleId={circleId} studentId={studentId} parts={student.parts} completedRoundType={completedRoundType} onSaved={onSaved} /> : <Loading />}
    </Panel>
  )
}

function useSaveAssignment({ circleId, studentId, onSaved }: Omit<EditorProps, 'completedRoundType'>) {
  const client = useQueryClient()
  const { queryKey } = circleAssignmentsQuery(circleId)
  return useMutation({
    mutationFn: (changes: Schema<'UpdateAssignmentRequest'>) =>
      unwrap(api.PATCH('/circles/{circleId}/assignments/{userId}', { params: { path: { circleId, userId: studentId } }, body: changes })),
    onSuccess: async (saved) => {
      // A list asked for before the save must not replace its answer.
      await client.cancelQueries({ queryKey })
      client.setQueryData(queryKey, (students) => students?.map((entry) => (entry.student_id === studentId ? saved : entry)))
      onSaved?.()
    },
    onError: (error) => {
      // The caller or the student may have left: ask who is listed now.
      if (isUnavailable(error)) void client.invalidateQueries({ queryKey })
    },
  })
}

/** Where the student goes on in each part, after what they recited last in this circle. */
function usePlaces(circleId: string, studentId: string) {
  // Asked for before a picker opens, and again right after a turn.
  const sessions = useInfiniteQuery({ ...sessionsQuery({ kind: 'student', circleId, studentId, allCircles: false }, false), staleTime: 0 })
  const pages = sessions.data?.pages.flatMap(({ data }) => data) ?? []
  const hasRecited = pages.some(({ recitations }) => recitations.length > 0)
  const divisions = useQuery({ ...quranDivisionsQuery, enabled: hasRecited }).data
  return (part: AssignmentPartName) => placeAfter(lastRecitation(pages, part), divisions) ?? firstRange
}

function AssignmentForm({ circleId, studentId, parts, completedRoundType, onSaved }: EditorProps & { parts: OpenPart[] }) {
  const { t, pick } = useProgressLabels()
  const [draft, setDraft] = useState<AssignmentDraft>(() => {
    const finished = partOf(parts, completedRoundType)
    return finished?.rest ? setPart(emptyDraft, finished.part, finished.rest) : emptyDraft
  })
  const save = useSaveAssignment({ circleId, studentId, onSaved })
  const placeOf = usePlaces(circleId, studentId)
  const change = (next: AssignmentDraft) => { save.reset(); setDraft(next) }
  const failure = save.error && (isOffline(save.error)
    ? t('الحفظ يحتاج إلى اتصال. لم يتأكد حفظ الواجب؛ حاول مرة أخرى.', 'Saving needs a connection. The assignment is not confirmed yet; try again.')
    : isRateLimited(save.error) ? pick(tooManyRequests) : t('تعذر حفظ الواجب. حاول مرة أخرى.', 'Could not save the assignment. Try again.'))
  return (
    <>
      {assignmentParts.map((part) => (
        <PartRow key={part} part={part} stored={partOf(parts, part)} place={placeOf(part)} draft={draft} onChange={change} disabled={save.isPending} />
      ))}
      {failure && <p role="alert" className="text-sm text-danger">{failure}</p>}
      {save.isSuccess && <p role="status" className="flex items-center gap-2 font-semibold text-primary"><Check className="size-5" aria-hidden />{t('حُفظ الواجب', 'Assignment saved')}</p>}
      {draft.opened && <p className="text-sm text-muted">{t('اختر النطاق المفتوح أو أغلقه قبل تغيير جزء آخر أو الحفظ.', 'Use the open range or close it before you change another part or save.')}</p>}
      <Button disabled={!canSave(draft)} busy={save.isPending} onClick={() => save.mutate(draft.changes, { onSuccess: () => setDraft(emptyDraft) })}>
        {save.isPending ? t('جارٍ الحفظ…', 'Saving…') : t('حفظ الواجب', 'Save assignment')}
      </Button>
    </>
  )
}

interface PartRowProps {
  part: AssignmentPartName
  stored: OpenPart | undefined
  /** Where the picker opens when nothing is set. */
  place: AyahRange
  draft: AssignmentDraft
  onChange: (draft: AssignmentDraft) => void
  disabled: boolean
}

/** One part with its range, what is left of it, and the fields that change it. */
function PartRow({ part, stored, place, draft, onChange, disabled }: PartRowProps) {
  const { t, language, recitationType } = useProgressLabels()
  const range = shownRange(draft, part, stored)
  const isChanged = draft.changes[part] !== undefined
  const opened = draft.opened?.part === part ? draft.opened : null
  const rest = stored?.rest
  const chosen = opened?.range ?? (isChanged ? null : rest) ?? range ?? place
  const partName = recitationType(part)
  const openLabel = opened ? t('إغلاق', 'Close') : range ? t('تغيير', 'Change') : t('اختيار', 'Choose')
  return (
    <div className="flex flex-col gap-3 border-t border-line pt-3">
      <div className="flex flex-wrap items-center justify-between gap-x-3">
        <div className="flex flex-wrap items-end gap-2">
          <dl><PartText part={part} value={range && rangeText(range, language)} /></dl>
          {isChanged && range && rest && sameRange(range, rest) && <StatusChip tone="gold" label={{ icon: Check, text: ['الباقي', 'The rest'] }} />}
        </div>
        <div className="flex">
          <Button variant="text" aria-label={`${openLabel} ${partName}`} aria-expanded={opened !== null} disabled={disabled || (draft.opened !== null && !opened)} onClick={() => onChange(togglePart(draft, part))}>{openLabel}</Button>
          {range && <Button variant="text" aria-label={`${t('مسح', 'Clear')} ${partName}`} disabled={disabled} onClick={() => onChange(clearPart(draft, part, stored !== undefined))}>{t('مسح', 'Clear')}</Button>}
        </div>
      </div>
      {rest && !isChanged && (
        // Accepting it would drop the range being chosen for this part.
        <Button variant="outlined" disabled={disabled || opened !== null} onClick={() => onChange(setPart(draft, part, rest))}>
          {t(`اقتراح: الباقي ${rangeText(rest, 'ar')}، اضغط للقبول`, `Suggestion: the rest, ${rangeText(rest, 'en')}. Press to accept`)}
        </Button>
      )}
      {opened && (
        <>
          <RangeFields range={chosen} onChange={(next) => onChange({ ...draft, opened: { part, range: next } })} />
          <Button variant="outlined" disabled={disabled} onClick={() => onChange(setPart(draft, part, chosen))}>{t('اختيار هذا النطاق', 'Use this range')}</Button>
        </>
      )}
    </div>
  )
}
