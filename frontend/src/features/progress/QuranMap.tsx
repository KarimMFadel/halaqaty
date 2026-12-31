import { useQuery } from '@tanstack/react-query'
import { Link, useSearchParams } from 'react-router'
import type { Schema } from '@/api/client'
import { surahStatuses, surahStatusLabel, useProgressLabels } from './labels'
import { CoverageBar, NoResults, SearchField, Section, Segments } from './parts'
import { divisionsQuery, mapQuery, type Scope } from './queries'
import type { DivisionLevel } from './quran'
import { matchesNumber, matchesSurah } from './search'

type SurahProgress = Schema<'SurahProgress'>
const levels: readonly DivisionLevel[] = ['juz', 'hizb', 'rub']

/** How many Surahs have each status, in the order the statuses are listed. */
export const countStatuses = (surahs: SurahProgress[]) =>
  surahStatuses.map((status) => ({ status, count: surahs.filter((surah) => surah.status === status).length }))

/** A test counts towards coverage but never starts a Surah. */
export const hasOnlyTests = (surah: SurahProgress) => surah.status === 'not_started' && surah.covered_ayahs > 0

interface QuranMapProps { scope: Scope; hint?: string; surahLink: (surahId: number) => string }

/** All 114 Surahs, or the 30 Juz, 60 Hizb or 240 Rub', with how much of each was recited. */
export function QuranMap({ scope, hint, surahLink }: QuranMapProps) {
  const labels = useProgressLabels()
  const { t } = labels
  const [search, setSearch] = useSearchParams()
  const level = levels.find((name) => name === search.get('by'))
  const query = search.get('q') ?? ''
  const change = (values: Record<string, string>) =>
    setSearch((params) => {
      for (const [name, value] of Object.entries(values)) if (value) params.set(name, value); else params.delete(name)
      return params
    }, { replace: true, preventScrollReset: true })
  const find = (text: string) => change({ q: text })
  return (
    <>
      <div className="flex flex-wrap items-center gap-3">
        <Segments
          name={t('تقسيم الخريطة', 'Map division')}
          options={[['surah', t('سورة', 'Surah')], ...levels.map((name) => [name, labels.level(name)] as const)]}
          selected={level ?? 'surah'}
          // A number means another place at every level, so its search starts over.
          onSelect={(chosen) => change({ by: chosen === 'surah' ? '' : chosen, q: '' })}
        />
        <SearchField label={level ? t('ابحث بالرقم', 'Search by number') : t('ابحث باسم السورة أو رقمها', 'Search by Surah name or number')} value={query} onChange={find} numeric={level !== undefined} />
      </div>
      {level
        ? <Divisions scope={scope} level={level} query={query} onClear={() => find('')} />
        : <Surahs scope={scope} hint={hint} query={query} surahLink={surahLink} onClear={() => find('')} />}
    </>
  )
}

interface MapPartProps { scope: Scope; query: string; onClear: () => void }

const grid = 'grid grid-cols-[repeat(auto-fill,minmax(min(100%,10.5rem),1fr))] gap-2.5'

function Surahs({ scope, hint, query, surahLink, onClear }: MapPartProps & Omit<QuranMapProps, 'scope'>) {
  const { t } = useProgressLabels()
  return (
    <Section query={useQuery(mapQuery(scope))} staleMessage={t('تعذر تحديث الخريطة.', 'Could not refresh the map.')}>
      {({ surahs }) => {
        const matches = surahs.filter((surah) => matchesSurah(query, surah))
        if (matches.length === 0) return <NoResults hint={t('ابحث باسم السورة أو رقمها.', 'Search by Surah name or number.')} onClear={onClear} />
        return (
          <>
            <StatusCounts surahs={surahs} />
            {hint && <p className="text-sm text-muted">{hint}</p>}
            <ul className={grid}>
              {matches.map((surah) => <SurahTile key={surah.surah_id} surah={surah} to={surahLink(surah.surah_id)} />)}
            </ul>
          </>
        )
      }}
    </Section>
  )
}

/** The key of the map's icons, with how many Surahs have each status. */
function StatusCounts({ surahs }: { surahs: SurahProgress[] }) {
  const { pick } = useProgressLabels()
  return (
    <dl className="flex flex-wrap gap-x-6 gap-y-2">
      {countStatuses(surahs).map(({ status, count }) => {
        const { icon: Icon, text } = surahStatusLabel(status)
        return (
          <div key={status} className="flex items-center gap-2">
            <dt className="flex items-center gap-2 text-sm text-muted"><StatusIcon status={status} icon={Icon} />{pick(text)}</dt>
            <dd className="font-semibold">{count}</dd>
          </div>
        )
      })}
    </dl>
  )
}

const iconFills: Record<Schema<'SurahStatus'>, string> = {
  memorized: 'bg-primary text-on-primary',
  in_revision: 'bg-soft text-on-soft',
  needs_recap: 'bg-gold text-on-gold',
  in_progress: 'border border-primary text-primary',
  not_started: 'text-muted',
}

/** Each status has its own icon; the fill only makes it quicker to find. */
export function StatusIcon({ status, icon: Icon }: { status: Schema<'SurahStatus'>; icon: ReturnType<typeof surahStatusLabel>['icon'] }) {
  return <span aria-hidden className={`grid size-7 shrink-0 place-items-center rounded-full ${iconFills[status] ?? 'text-muted'}`}><Icon className="size-4" /></span>
}

function SurahTile({ surah, to }: { surah: SurahProgress; to: string }) {
  const labels = useProgressLabels()
  const { t, pick } = labels
  const { icon, text } = surahStatusLabel(surah.status)
  return (
    <li>
      <Link to={to} className="flex h-full flex-col gap-2 rounded-xl border border-line bg-surface p-3 hover:border-primary hover:bg-soft/40">
        <span className="flex items-start justify-between gap-2">
          <span className="font-semibold"><span className="text-sm font-normal text-muted">{surah.surah_id}.</span> {labels.surah(surah)}</span>
          <StatusIcon status={surah.status} icon={icon} />
        </span>
        <span className="mt-auto flex flex-wrap justify-between gap-x-2 text-sm text-muted">
          <span>{pick(text)}{hasOnlyTests(surah) && ` (${t('اختبار فقط', 'Test only')})`}</span>
          <span className="font-semibold text-ink">{labels.percent(surah.coverage_percent)}</span>
        </span>
        <CoverageBar percent={surah.coverage_percent} />
        {surah.is_stale && surah.last_revision && <span className="text-sm text-muted">{labels.lastRevision(surah.last_revision)}</span>}
      </Link>
    </li>
  )
}

function Divisions({ scope, level, query, onClear }: MapPartProps & { level: DivisionLevel }) {
  const labels = useProgressLabels()
  const { t } = labels
  return (
    <Section query={useQuery(divisionsQuery(scope, level))} staleMessage={t('تعذر تحديث الخريطة.', 'Could not refresh the map.')}>
      {(divisions) => {
        const matches = divisions.filter((division) => matchesNumber(query, division.number))
        if (matches.length === 0) return <NoResults hint={t('ابحث بالرقم.', 'Search by number.')} onClear={onClear} />
        return (
          <ul className={grid}>
            {matches.map((division) => (
              <li key={division.number} className="flex flex-col gap-2 rounded-xl border border-line bg-surface p-3">
                <span className="font-semibold">{labels.division(level, division.number, division.name_arabic)}</span>
                <span className="mt-auto text-sm text-muted">{labels.coverage(division.covered_ayahs, division.ayah_count, division.coverage_percent)}</span>
                <CoverageBar percent={division.coverage_percent} />
              </li>
            ))}
          </ul>
        )
      }}
    </Section>
  )
}
