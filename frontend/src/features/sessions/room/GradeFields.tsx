import { useState } from 'react'
import { ayahCountOf, endSurahOf, makeRange, rangeText, surahName, type AyahRange } from '@/features/progress/quran'
import { useLocale } from '@/i18n/locale'
import { quranSurahs } from '@/lib/quranSurahs'
import { Button, cx, SelectField } from '@/ui'
import { grades, gradeText } from '../labels'
import type { Grade } from '../queueStore'

export const noteLimit = 500

/** The grades side by side, so one press grades a turn. */
export function GradeChoices({ selected, onSelect }: { selected: Grade | null; onSelect: (grade: Grade) => void }) {
  const { t, pick } = useLocale()
  return (
    <div role="group" aria-label={t('التقييم', 'Grade')} className="grid grid-cols-[repeat(auto-fit,minmax(6.5rem,1fr))] gap-2">
      {grades.map((grade) => (
        <button
          key={grade}
          type="button"
          aria-pressed={grade === selected}
          onClick={() => onSelect(grade)}
          className={cx('min-h-12 rounded-lg border px-2 py-1 font-semibold', grade === selected ? 'border-primary bg-primary text-on-primary' : 'border-outline text-primary hover:bg-soft')}
        >
          {pick(gradeText[grade])}
        </button>
      ))}
    </div>
  )
}

interface RecitedRangeProps {
  /** What the student was expected to recite. */
  expected: AyahRange
  /** The choice, or null while its last Ayah is not chosen. */
  recited: AyahRange | null
  /** Called when the teacher starts to change the range, and on every change. */
  onChange: (range: AyahRange | null) => void
}

/** What the student recited. It stays one line until the teacher wants to change it. */
export function RecitedRange({ expected, recited, onChange }: RecitedRangeProps) {
  const { t, language } = useLocale()
  const [isEditing, setEditing] = useState(false)
  if (!isEditing) {
    return (
      <div className="flex flex-wrap items-center justify-between gap-2">
        <p>{t('المقروء', 'Recited')}: {rangeText(expected, language)}</p>
        <Button variant="text" aria-label={t('تغيير المقروء', 'Change what was recited')} onClick={() => { setEditing(true); onChange(expected) }}>{t('تغيير', 'Change')}</Button>
      </div>
    )
  }
  return (
    <fieldset className="flex flex-col gap-3">
      <legend className="mb-2 font-semibold">{t('المقروء', 'Recited')}</legend>
      <RecitedRangeFields initial={expected} onChange={onChange} />
      <p role="status" className="font-semibold">{recited ? rangeText(recited, language) : t('اختر الآية التي توقف عندها الطالب', 'Choose the Ayah the student stopped at')}</p>
    </fieldset>
  )
}

/**
 * Both ends of what was recited. Nothing fills the end in, since that would
 * claim Ayahs nobody read: another end Surah leaves its Ayah to be chosen.
 */
function RecitedRangeFields({ initial, onChange }: { initial: AyahRange; onChange: (range: AyahRange | null) => void }) {
  const { t, language } = useLocale()
  const [ends, setEnds] = useState({ surah: initial.surah_id, from: initial.from_ayah, endSurah: endSurahOf(initial), to: initial.to_ayah as number | null })
  const change = (next: typeof ends) => {
    setEnds(next)
    onChange(next.to === null ? null : makeRange(next.surah, next.from, next.endSurah, next.to))
  }
  const { surah, from, endSurah, to } = ends
  const isOneSurah = surah === endSurah
  const surahs = (first: number, last: number) =>
    range(first, last).map((id) => <option key={id} value={id}>{id}. {surahName(id, language)}</option>)
  const ayahs = (first: number, last: number) => range(first, last).map((ayah) => <option key={ayah} value={ayah}>{ayah}</option>)
  return (
    <div className="grid grid-cols-2 gap-3">
      <SelectField label={t('من سورة', 'From Surah')} value={surah} onChange={({ target }) => Number(target.value) !== surah && change({ ...ends, surah: Number(target.value), from: 1 })}>{surahs(1, endSurah)}</SelectField>
      <SelectField label={t('من آية', 'From Ayah')} value={from} onChange={({ target }) => change({ ...ends, from: Number(target.value) })}>{ayahs(1, isOneSurah ? (to ?? ayahCountOf(surah)) : ayahCountOf(surah))}</SelectField>
      <SelectField label={t('إلى سورة', 'To Surah')} value={endSurah} onChange={({ target }) => change({ ...ends, endSurah: Number(target.value), to: null })}>{surahs(surah, quranSurahs.length)}</SelectField>
      <SelectField label={t('إلى آية', 'To Ayah')} value={to ?? ''} onChange={({ target }) => change({ ...ends, to: Number(target.value) })}>
        {to === null && <option value="" disabled>{t('اختر', 'Choose')}</option>}
        {ayahs(isOneSurah ? from : 1, ayahCountOf(endSurah))}
      </SelectField>
    </div>
  )
}

const range = (first: number, last: number) => Array.from({ length: last - first + 1 }, (_, index) => first + index)
