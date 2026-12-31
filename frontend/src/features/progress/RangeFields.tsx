import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { Button, SelectField } from '@/ui'
import { quranSurahs } from '@/lib/quranSurahs'
import { useProgressLabels } from './labels'
import { RetryNote, Segments } from './parts'
import { quranDivisionsQuery } from './queries'
import { ayahCountOf, divisionsAt, endSurahOf, makeRange, rangeText, sameRange, surahName, wholeSurah, withEndSurah, withFromAyah, type AyahRange, type DivisionLevel } from './quran'

interface RangeProps { range: AyahRange; onChange: (range: AyahRange) => void }

/** Both ends of a range, or a whole Juz, Hizb or Rub', from lists that only offer a possible range. */
export function RangeFields({ range, onChange }: RangeProps) {
  const labels = useProgressLabels()
  const { t } = labels
  const [unit, setUnit] = useState<'surah' | DivisionLevel>('surah')
  return (
    <div className="flex flex-col gap-3">
      <Segments
        name={t('طريقة الاختيار', 'Choose by')}
        options={[['surah', t('سورة', 'Surah')], ['juz', labels.level('juz')], ['hizb', labels.level('hizb')], ['rub', labels.level('rub')]]}
        selected={unit}
        onSelect={setUnit}
      />
      {unit === 'surah' ? <SurahFields range={range} onChange={onChange} /> : <DivisionField level={unit} range={range} onChange={onChange} />}
      <p aria-live="polite" className="font-semibold">{t('النطاق', 'Range')}: {rangeText(range, labels.language)}</p>
    </div>
  )
}

function SurahFields({ range, onChange }: RangeProps) {
  const { t, language } = useProgressLabels()
  const end = endSurahOf(range)
  const [isEndShown, setEndShown] = useState(end !== range.surah_id)
  const showsEnd = isEndShown || end !== range.surah_id
  const surahs = (first: number) =>
    quranSurahs.slice(first - 1).map((surah, index) => (
      <option key={first + index} value={first + index}>{first + index}. {surahName(first + index, language)} ({t('آخر آية', 'Last Ayah')} {surah.ayahCount})</option>
    ))
  const lastAyah = ayahCountOf(end)
  return (
    <>
      <div className="grid grid-cols-2 gap-3">
        <div className={showsEnd ? undefined : 'col-span-2'}>
          <SelectField
            label={showsEnd ? t('من سورة', 'From Surah') : t('السورة', 'Surah')}
            value={range.surah_id}
            onChange={(event) => { setEndShown(false); onChange(wholeSurah(Number(event.target.value))) }}
          >
            {surahs(1)}
          </SelectField>
        </div>
        <AyahSelect label={t('من آية', 'From Ayah')} value={range.from_ayah} first={1} last={ayahCountOf(range.surah_id)} onSelect={(ayah) => onChange(withFromAyah(range, ayah))} />
        {showsEnd && (
          <SelectField label={t('إلى سورة', 'To Surah')} value={end} onChange={(event) => { setEndShown(Number(event.target.value) !== range.surah_id); onChange(withEndSurah(range, Number(event.target.value))) }}>
            {surahs(range.surah_id)}
          </SelectField>
        )}
        <AyahSelect
          label={t('إلى آية', 'To Ayah')}
          value={range.to_ayah}
          first={end === range.surah_id ? range.from_ayah : 1}
          last={lastAyah}
          onSelect={(ayah) => onChange(makeRange(range.surah_id, range.from_ayah, end, ayah))}
        />
      </div>
      {!showsEnd && range.surah_id < quranSurahs.length && (
        <Button variant="text" className="self-start" onClick={() => setEndShown(true)}>{t('ينتهي في سورة أخرى', 'Ends in another Surah')}</Button>
      )}
    </>
  )
}

function AyahSelect({ label, value, first, last, onSelect }: { label: string; value: number; first: number; last: number; onSelect: (ayah: number) => void }) {
  return (
    <SelectField label={label} value={value} onChange={(event) => onSelect(Number(event.target.value))}>
      {Array.from({ length: last - first + 1 }, (_, index) => <option key={first + index} value={first + index}>{first + index}</option>)}
    </SelectField>
  )
}

function DivisionField({ level, range, onChange }: RangeProps & { level: DivisionLevel }) {
  const labels = useProgressLabels()
  const { t, language } = labels
  const query = useQuery(quranDivisionsQuery)
  if (!query.data && query.error) {
    return <RetryNote message={t('تعذر تحميل القائمة. يمكنك اختيار السورة والآيات.', 'Could not load the list. You can choose the Surah and Ayahs.')} onRetry={() => void query.refetch()} />
  }
  const divisions = query.data ? divisionsAt(level, query.data) : []
  const chosen = divisions.find((division) => sameRange(division.range, range))
  return (
    <SelectField
      label={labels.level(level)}
      value={chosen?.number ?? ''}
      disabled={!query.data}
      onChange={(event) => {
        const division = divisions.find(({ number }) => number === Number(event.target.value))
        if (division) onChange(division.range)
      }}
    >
      <option value="" disabled>{query.data ? t('اختر من القائمة', 'Choose from the list') : t('جارٍ تحميل القائمة...', 'Loading the list...')}</option>
      {divisions.map(({ number, nameArabic, range: whole }) => <option key={number} value={number}>{labels.division(level, number, nameArabic)} ({rangeText(whole, language)})</option>)}
    </SelectField>
  )
}
