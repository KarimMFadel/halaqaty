import { useInfiniteQuery } from '@tanstack/react-query'
import type { ReactNode } from 'react'
import type { Schema } from '@/api/client'
import { Card } from '@/ui'
import { surahStatusLabel, useProgressLabels } from './labels'
import { NextPage, Panel, Section, StatusChip } from './parts'
import type { ProgressLinks } from './ProgressTabs'
import { surahQuery, type Scope } from './queries'
import { hasOnlyTests } from './QuranMap'
import { remainingRanges } from './quran'
import { RecitationRows } from './RecitationList'

type Detail = Schema<'SurahDetail'>

interface SurahDetailProps {
  scope: Scope
  surahId: number
  /** Which circles are combined, where the page does not already say so. */
  scopeName?: string
  links: ProgressLinks
  /** Where a teacher records a decision. */
  assessment?: (detail: Detail, isCurrent: boolean) => ReactNode
}

/** One Surah: its status, covered Ayahs, the teacher's decisions, and every recitation. */
export function SurahDetail({ scope, surahId, scopeName, links, assessment }: SurahDetailProps) {
  const labels = useProgressLabels()
  const { t } = labels
  const query = useInfiniteQuery(surahQuery(scope, surahId))
  return (
    <Section query={query} staleMessage={t('تعذر تحديث بيانات السورة.', 'Could not refresh this Surah.')}>
      {({ pages }) => {
        // Every page repeats the summary; the last is the newest.
        const detail = pages.at(-1)
        if (!detail) return null
        const recitations = pages.flatMap((page) => page.recitations)
        const name = labels.surah(detail.surah)
        return (
          <>
            <p className="mb-4 text-lg">{labels.facts(t(`سورة ${name}`, name), scopeName)}</p>
            <div className="grid items-start gap-5 lg:grid-cols-[minmax(0,1fr)_22rem]">
              <div className="flex min-w-0 flex-col gap-5">
                <Coverage detail={detail} />
                <section className="flex flex-col gap-3">
                  <h2 className="text-lg font-semibold">{t('التلاوات', 'Recitations')}</h2>
                  {recitations.length === 0 && !query.hasNextPage && <p className="text-muted">{t('لا توجد تلاوات لهذه السورة بعد.', 'No recitations for this Surah yet.')}</p>}
                  <RecitationRows recitations={recitations} links={links} />
                  <NextPage query={query} />
                </section>
              </div>
              <div className="flex flex-col gap-5">
                <LastRevision surah={detail.surah} />
                {assessment?.(detail, !query.isFetching && !query.isError)}
                <Assessments assessments={detail.assessments} />
              </div>
            </div>
          </>
        )
      }}
    </Section>
  )
}

function Coverage({ detail }: { detail: Detail }) {
  const labels = useProgressLabels()
  const { t } = labels
  const { surah, covered_ranges: covered } = detail
  const remaining = remainingRanges(covered, surah.ayah_count)
  return (
    <Panel title={t('التغطية المسجلة', 'Recorded coverage')} action={<StatusChip label={surahStatusLabel(surah.status)} />}>
      <p>{labels.coverage(surah.covered_ayahs, surah.ayah_count, surah.coverage_percent)}</p>
      <CoveredAyahs detail={detail} />
      {covered.length > 0 && <p className="text-sm text-muted">{t('مسموع', 'Recited')}: {labels.ranges(covered)}</p>}
      {covered.length > 0 && remaining.length > 0 && <p className="text-sm text-muted">{t('متبقٍ', 'Remaining')}: {labels.ranges(remaining)}</p>}
      {hasOnlyTests(surah) && <p className="text-sm text-muted">{t('التلاوة المسجلة اختبار فقط، والاختبار لا يغيّر حالة السورة.', 'Only a test recitation is recorded, and a test does not change the Surah status.')}</p>}
      <p className="text-sm text-muted">{t('التغطية لا تحدد الحفظ؛ القرار للمعلم.', 'Coverage does not decide memorization; the teacher does.')}</p>
    </Panel>
  )
}

/** Where in the Surah the covered Ayahs are. The same ranges are written under it. */
function CoveredAyahs({ detail: { surah, covered_ranges } }: { detail: Detail }) {
  const share = (ayahs: number) => `${(ayahs / surah.ayah_count) * 100}%`
  return (
    <div aria-hidden>
      <div className="relative h-4 overflow-hidden rounded-full bg-soft forced-colors:border">
        {covered_ranges.map(({ from_ayah, to_ayah }) => (
          <span key={from_ayah} className="absolute inset-y-0 bg-primary forced-colors:bg-[Highlight]" style={{ insetInlineStart: share(from_ayah - 1), width: share(to_ayah - from_ayah + 1) }} />
        ))}
      </div>
      <div className="mt-1 flex justify-between text-xs text-muted"><span>1</span><span>{surah.ayah_count}</span></div>
    </div>
  )
}

function LastRevision({ surah: { last_revision: revision, is_stale } }: { surah: Detail['surah'] }) {
  const labels = useProgressLabels()
  if (!revision) return null
  return (
    <Card className="p-5">
      <p className="font-semibold">{labels.lastRevision(revision)}</p>
      <p className="text-sm text-muted">{labels.facts(labels.date(revision.at, true), is_stale && labels.t('حان وقت المراجعة، وتبقى السورة محفوظة.', 'Time for a revision. The Surah stays memorized.'))}</p>
    </Card>
  )
}

function Assessments({ assessments }: { assessments: Detail['assessments'] }) {
  const labels = useProgressLabels()
  const { t } = labels
  return (
    <Panel title={t('التقييمات', 'Assessments')}>
      {assessments.length === 0 && <p className="text-sm text-muted">{t('لا توجد تقييمات بعد.', 'No assessments yet.')}</p>}
      <ul className="divide-y divide-line">
        {assessments.map((assessment) => (
          <li key={assessment.id} className="py-3 first:pt-0 last:pb-0">
            <p className="font-semibold">{labels.outcome(assessment.outcome)}</p>
            <p className="text-sm text-muted">
              {labels.facts(`${t('المعلم', 'Teacher')}: ${labels.person(assessment.teacher_name)}`, labels.name(assessment.circle_name), labels.date(assessment.assessed_at))}
            </p>
          </li>
        ))}
      </ul>
    </Panel>
  )
}
