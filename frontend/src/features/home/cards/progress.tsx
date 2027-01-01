import { ChartNoAxesColumn, Check, Flag, RefreshCw } from 'lucide-react'
import { Link } from 'react-router'
import type { Schema } from '@/api/client'
import { wholeSurah, sameRange } from '@/features/progress/quran'
import { myRecitationPath, mySurahPath } from '@/features/progress/paths'
import { dayMonth } from '@/lib/dates'
import { cx } from '@/ui'
import { nounAfter } from '../counts'
import { useHomeTexts, type HomeTexts } from '../useHomeTexts'
import { HomeCard } from './HomeCard'

type Learning = Schema<'HomeLearning'>
type Passage = Schema<'HomePassage'>
type Grade = Schema<'Grade'>

/** The most Ayahs that get a mark of their own. */
const markedAyahs = 60
const levels: Record<Grade, number> = { repeat: 1, needs_review: 2, acceptable: 3, good: 4, excellent: 5 }

export const quranMapPath = '/progress?tab=map'

export function MilestoneCard({ milestone, isTile }: { milestone: Schema<'HomeMilestone'>; isTile?: boolean }) {
  const { t, count, surahOf } = useHomeTexts()
  const { surah_id, ayah_count: total, covered_ayahs: covered } = milestone
  const surah = surahOf(surah_id)
  const left = count('ayah', total - covered)
  const recited = count('ayah', covered, true)
  const says = covered * 2 >= total
    ? t(`بقي ${left} وتكمل سورة ${surah}`, `${left} left to complete ${surah}`)
    : t(`تلوت ${recited} من سورة ${surah}`, `${recited} recited of ${surah}`)
  return (
    <HomeCard icon={Flag} title={t('أقرب إنجاز', isTile ? 'Milestone' : 'Closest milestone')} says={says} to={mySurahPath(surah_id)} tone={isTile ? 'plain' : 'lead'} isTile={isTile}>
      <AyahMarks total={total} covered={covered} isTile={isTile} />
      <p className={cx('text-sm', isTile ? 'text-muted' : 'text-ink')}>{t(`تلوت ${covered} من ${total} ${nounAfter('ayah', total, 'ar')}`, `${covered} of ${total} Ayahs recited`)}</p>
    </HomeCard>
  )
}

/** One mark for each Ayah, or a bar for a long Surah. The sentence under it says the same. */
function AyahMarks({ total, covered, isTile }: { total: number; covered: number; isTile?: boolean }) {
  if (total > markedAyahs) {
    return (
      <div aria-hidden className="my-3 h-5 overflow-hidden rounded-md border border-outline sm:my-auto">
        <div className="h-full bg-primary" style={{ width: `${(covered / total) * 100}%` }} />
      </div>
    )
  }
  return (
    <div aria-hidden className={cx('mt-2 mb-1 flex', isTile ? 'h-6 gap-px' : 'h-7 gap-0.5 sm:mt-3.5 sm:mb-2 sm:h-auto sm:max-h-24 sm:min-h-13 sm:flex-1 sm:gap-[3px]')}>
      {Array.from({ length: total }, (_, ayah) => (
        <i key={ayah} className={cx('flex-1 rounded-[3px]', ayah < covered ? 'bg-primary' : cx('border-dashed border-care', isTile ? 'border-s' : 'border'))} />
      ))}
    </div>
  )
}

/** The passage as it is named: a whole Surah needs no Ayah numbers. */
const passageName = ({ range }: Passage, { t, range: text, surahOf }: HomeTexts) =>
  sameRange(range, wholeSurah(range.surah_id)) ? t(`سورة ${surahOf(range.surah_id)}`, `Surah ${surahOf(range.surah_id)}`) : text(range)

/** A passage whose grade is weak, with what the teacher said about it. */
export function WeakGradeCard({ passage, session, now }: { passage: Passage; session: Schema<'HomeSession'> | undefined; now: number }) {
  const { t, range, daysTo } = useHomeTexts()
  const days = session && session.state !== 'live' ? daysTo(session.starts_at, now) : undefined
  const title =
    days === undefined ? t('راجعه', 'Review it')
    : days === 1 ? t('راجعه قبل جلسة الغد', "Review before tomorrow's session")
    : days === 0 ? t('راجعه قبل جلسة اليوم', "Review before today's session")
    : t('راجعه قبل الجلسة القادمة', 'Review before the next session')
  return (
    <HomeCard icon={RefreshCw} title={title} says={t(`${range(passage.range)} تحتاج إلى مراجعة`, `${range(passage.range)} needs review`)} to={myRecitationPath(passage.recitation_id)} tone="care">
      <GradeSteps steps={passage.steps} isCare />
      <TeacherNote note={passage.note} isCare />
    </HomeCard>
  )
}

/** A passage whose latest grade is better than the one before it. */
export function ImprovementCard({ passage, isTile }: { passage: Passage; isTile?: boolean }) {
  const { t, range, surahOf } = useHomeTexts()
  const improvedIn = isTile ? surahOf(passage.range.surah_id) : range(passage.range)
  return (
    <HomeCard
      icon={ChartNoAxesColumn}
      title={isTile ? t('أداؤك', 'Your grades') : t('أداؤك في الموضع نفسه', 'The same passage over time')}
      says={t(`تحسّنت في سورة ${improvedIn}`, `You improved in ${improvedIn}`)}
      to={myRecitationPath(passage.recitation_id)}
      isTile={isTile}
    >
      <GradeSteps steps={isTile ? climbOf(passage.steps) : passage.steps} isTile={isTile} />
      {!isTile && <TeacherNote note={passage.note} />}
    </HomeCard>
  )
}

/** The two steps a small card has room for: the latest grade and the first one it is better than. */
function climbOf(steps: Passage['steps']) {
  const latest = steps.at(-1)!
  const lower = steps.find(({ grade }) => levels[grade] < levels[latest.grade])
  return lower ? [lower, latest] : [latest]
}

/** Grades as stairs: the height is the grade. */
function GradeSteps({ steps, isCare, isTile }: { steps: Passage['steps']; isCare?: boolean; isTile?: boolean }) {
  const { grade: gradeName, language, zone } = useHomeTexts()
  const rise = isTile ? 0.45 : 0.85
  return (
    <ol className={cx('grid grid-cols-[repeat(auto-fit,minmax(min(100%,3.75rem),1fr))] items-end gap-1 text-center text-xs text-muted', isTile ? 'mt-auto pt-2' : 'my-2.5')}>
      {steps.map(({ grade, completed_at }, index) => {
        const isLatest = index === steps.length - 1
        return (
          <li key={completed_at} className="min-w-0">
            <b
              className={cx('grid place-items-center rounded-t-lg border px-0.5 text-sm leading-tight break-words', !isLatest ? 'border-outline bg-surface-variant text-ink' : isCare ? 'border-care bg-care text-on-care' : 'border-primary bg-primary text-on-primary')}
              style={{ minHeight: `${1.15 + levels[grade] * rise}rem` }}
            >
              {gradeName(grade)}
            </b>
            {!isTile && dayMonth(completed_at, language, zone)}
          </li>
        )
      })}
    </ol>
  )
}

function TeacherNote({ note, isCare }: { note?: string; isCare?: boolean }) {
  const { t, name } = useHomeTexts()
  if (!note) return null
  return <p className={cx('mt-auto line-clamp-3 border-s-3 ps-2.5 text-sm break-words', isCare ? 'border-care' : 'border-primary')}>{t('معلمك: ', 'Teacher: ')}{name(note)}</p>
}

export function RevisionCard({ revision, isTile }: { revision: Schema<'HomeRevision'>; isTile?: boolean }) {
  const { t, count } = useHomeTexts()
  const { stale } = revision
  const groups = [
    { surahs: revision.up_to_7, days: '7', words: t('حتى 7', 'up to 7') },
    { surahs: revision.up_to_14, days: '14', words: t('حتى 14', 'up to 14') },
    { surahs: revision.up_to_21, days: '21', words: t('حتى 21', 'up to 21') },
    { surahs: revision.under_30, days: '30', words: t('حتى 30', 'up to 30') },
    ...(stale > 0 ? [{ surahs: stale, days: '+30', words: t('بعد 30', 'over 30'), isDue: true }] : []),
  ]
  const most = Math.max(...groups.map(({ surahs }) => surahs))
  const due = count('surah', stale)
  const says = stale === 0
    ? t('راجعت كل محفوظك خلال 30 يومًا', 'All revised within 30 days')
    : t(`${due} لم ${stale === 2 ? 'تراجعهما' : 'تراجعها'} منذ 30 يومًا`, `${due} due for revision`)
  const inWords = groups.map(({ surahs, words }) => `${surahs} ${words}`).join(t('، ', ', '))
  return (
    <HomeCard icon={RefreshCw} title={t('محفوظك', 'Memorized')} says={says} to={quranMapPath} isTile={isTile}>
      <div role="img" aria-label={`${t('عدد السور حسب الأيام منذ آخر مراجعة:', 'Surahs by days since last revision:')} ${inWords}`} className={cx('flex items-end text-center text-xs leading-snug text-muted', isTile ? 'mt-auto h-16 gap-1 pt-2' : 'mt-2 h-30 gap-2')}>
        {groups.map(({ surahs, days, isDue }) => (
          <div key={days} className={cx('flex h-full flex-1 flex-col justify-end', isDue && 'font-bold text-care')}>
            {surahs}
            <i className={cx('min-h-[3px] rounded-t-[5px]', isDue ? 'min-h-2 border-[1.5px] border-care bg-[repeating-linear-gradient(135deg,var(--care)_0_4px,var(--surface)_4px_7px)]' : 'bg-primary')} style={{ height: `${(surahs / most) * 60}%` }} />
            <span dir="ltr">{days}</span>
          </div>
        ))}
      </div>
      {!isTile && <p className="mt-auto text-sm text-muted">{t('سور، حسب أيام آخر مراجعة', 'Surahs, by days since revision')}</p>}
    </HomeCard>
  )
}

/** One line from the student's own past: after a weak grade a passage that improved, otherwise the sessions they recited in. */
export function Encouragement({ learning: { weak_grade, proof, steady_sessions: steady } }: { learning: Learning }) {
  const texts = useHomeTexts()
  const { t, grade, count } = texts
  const [first, last] = (weak_grade && proof?.steps) || []
  const hasProof = proof && first && last
  if (!hasProof && steady === undefined) return null
  const Icon = hasProof ? Flag : Check
  const passage = hasProof && passageName(proof, texts)
  const look = 'mt-auto flex flex-wrap items-center gap-x-2 rounded-[0.875rem] bg-soft px-[min(0.875rem,10vw-0.75rem)] py-2 text-sm font-bold text-on-soft'
  const content = (
    <>
      <Icon className="size-5 shrink-0" aria-hidden />
      <span className="min-w-0 flex-[1_1_7rem] break-words">{hasProof
        ? t(`${passage} بدأتها بدرجة «${grade(first.grade)}»، وأصبحت «${grade(last.grade)}»`, `${passage}: from “${grade(first.grade)}” to “${grade(last.grade)}”`)
        : t(`سمّعت في آخر ${count('session', steady!, true)} حضرتها`, `You recited in your last ${count('session', steady!)}`)}</span>
    </>
  )
  // `relative` keeps it above the link that covers the card.
  return hasProof
    ? <Link to={myRecitationPath(proof.recitation_id)} className={cx(look, 'relative min-h-12 hover:ring-2 hover:ring-primary hover:ring-inset')}>{content}</Link>
    : <p className={look}>{content}</p>
}
