import { useMutation, useQueryClient } from '@tanstack/react-query'
import { Check } from 'lucide-react'
import { useState } from 'react'
import { api, unwrap, type Schema } from '@/api/client'
import { ApiError } from '@/api/errors'
import { Button } from '@/ui'
import { useProgressLabels, type AssessmentOutcome } from './labels'
import { isOffline, isRateLimited, Panel, tooManyRequests } from './parts'
import { isUnavailable, studentKey } from './queries'

const outcomes: readonly AssessmentOutcome[] = ['memorized', 'needs_revision', 'deferred']

interface AssessmentCardProps {
  circleId: string
  studentId: string
  surahId: number
  detail: Schema<'SurahDetail'>
  /** False while the Surah is being asked for again: after a refusal only a newer answer can allow another try. */
  isCurrent: boolean
}

interface Decision { outcome: AssessmentOutcome; key: string }

/**
 * Sends a decision once. One that got no answer may be saved, so sending it
 * again reuses its key, also after leaving the page. A different decision
 * replaces it: the old key would return a record that is no longer the latest.
 */
function useAssessment({ circleId, studentId, surahId }: Pick<AssessmentCardProps, 'circleId' | 'studentId' | 'surahId'>) {
  const client = useQueryClient()
  const unansweredKey = ['progress', 'unanswered-assessment', circleId, studentId, surahId]
  const finish = () => {
    client.removeQueries({ queryKey: unansweredKey })
    void client.invalidateQueries({ queryKey: studentKey({ circleId, studentId }) })
  }
  return useMutation({
    mutationFn: (outcome: AssessmentOutcome) => {
      const previous = client.getQueryData<Decision>(unansweredKey)
      const decision = previous?.outcome === outcome ? previous : { outcome, key: crypto.randomUUID() }
      client.setQueryData(unansweredKey, decision)
      return unwrap(api.POST('/circles/{circleId}/progress/{userId}/surahs/{surahId}/assessments', {
        params: { path: { circleId, userId: studentId, surahId }, header: { 'Idempotency-Key': decision.key } },
        body: { outcome },
      }))
    },
    onSuccess: finish,
    onError: (error) => {
      if (isConflict(error) || isUnavailable(error)) finish()
    },
  })
}

const isConflict = (error: unknown) => error instanceof ApiError && error.status === 409

/** Records a teacher's memorization decision: choose, confirm, then see the saved record. */
export function AssessmentCard({ circleId, studentId, surahId, detail, isCurrent }: AssessmentCardProps) {
  const labels = useProgressLabels()
  const { t, pick } = labels
  const [chosen, setChosen] = useState<AssessmentOutcome | null>(null)
  const assess = useAssessment({ circleId, studentId, surahId })
  const isRefused = isUnavailable(assess.error)
  const mayAssess = detail.can_assess && (!isRefused || isCurrent)
  if (!detail.can_assess && !isRefused) return null
  const startOver = () => { assess.reset(); setChosen(null) }

  const failureText = () => {
    if (isOffline(assess.error)) return t('التقييم يحتاج إلى اتصال. لم يتأكد تسجيل القرار؛ أكّده مرة أخرى.', 'Assessment needs a connection. The decision is not confirmed yet; confirm it again.')
    if (isConflict(assess.error)) return t('تغيّرت بيانات هذا القرار. راجع السورة ثم أكّده مرة أخرى.', 'This decision changed. Review the Surah, then confirm again.')
    if (isRateLimited(assess.error)) return pick(tooManyRequests)
    return t('تعذر تسجيل القرار. حاول مرة أخرى.', 'Could not record the decision. Try again.')
  }

  const content = () => {
    if (assess.data) {
      const recorded = assess.data
      return (
        <>
          <p role="status" className="flex items-start gap-2"><Check className="mt-1 size-5 shrink-0 text-primary" aria-hidden />{t('تم تسجيل القرار', 'Decision recorded')}: {labels.outcome(recorded.outcome)}</p>
          <p className="text-sm text-muted">{labels.facts(`${t('المعلم', 'Teacher')}: ${labels.person(recorded.teacher_name)}`, labels.date(recorded.assessed_at, true))}</p>
          {mayAssess && <Button variant="outlined" onClick={startOver}>{t('تغيير القرار', 'Change decision')}</Button>}
        </>
      )
    }
    if (chosen && isRefused) {
      return (
        <>
          <p role="alert">{mayAssess
            ? t('رُفض هذا القرار، ويمكنك الاختيار مرة أخرى.', 'This decision was refused. You can choose again.')
            : t('لم يعد بإمكانك تسجيل هذا القرار', 'You can no longer record this decision')}</p>
          <p className="text-sm text-muted">{t('لم يُسجّل', 'Not recorded')}: {labels.outcome(chosen)}</p>
          {mayAssess && <Button variant="outlined" onClick={startOver}>{t('العودة إلى الخيارات', 'Back to choices')}</Button>}
        </>
      )
    }
    if (chosen) {
      return (
        <>
          <p>{t('تأكيد القرار', 'Confirm decision')}: <strong>{labels.outcome(chosen)}</strong></p>
          {assess.error && <p role="alert" className="text-sm text-danger">{failureText()}</p>}
          <Button busy={assess.isPending} onClick={() => assess.mutate(chosen)}>{assess.isPending ? t('جارٍ التسجيل…', 'Recording…') : t('تأكيد', 'Confirm')}</Button>
          <Button variant="outlined" disabled={assess.isPending} onClick={startOver}>{t('إلغاء', 'Cancel')}</Button>
        </>
      )
    }
    return (
      <>
        <p className="text-sm text-muted">{detail.assessment_suggested
          ? t('اقتراح: اكتملت التغطية ولم يُسجّل قرار بعد آخر تلاوة.', 'Suggested: coverage is complete and no decision follows the latest recitation.')
          : t('يمكن التقييم عند أي نسبة تغطية.', 'You can assess at any coverage.')}</p>
        {/* Three buttons of equal weight, so none reads as the expected answer. */}
        {outcomes.map((outcome) => (
          <Button key={outcome} variant="outlined" onClick={() => setChosen(outcome)}>{outcome === 'deferred' ? t('تأجيل القرار', 'Defer decision') : labels.outcome(outcome)}</Button>
        ))}
      </>
    )
  }
  return <Panel title={t('تقييم الحفظ', 'Memorization assessment')}>{content()}</Panel>
}
