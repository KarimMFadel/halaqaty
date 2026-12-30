import { useLocale } from '@/i18n/locale'
import { nameKey } from '@/lib/nameKey'
import { SearchSelect, type SearchOption } from '@/ui/SearchSelect'
import { countryNames } from './countryNames'

/** Other names people search for. Only the CLDR names are ever shown. */
const otherNames: Record<string, string> = {
  AE: 'UAE',
  CI: 'Ivory Coast',
  CZ: 'Czech Republic',
  DK: 'الدنمارك',
  GB: 'UK England Great Britain بريطانيا إنجلترا',
  HU: 'المجر',
  NL: 'Holland',
  PS: 'Palestinian Territories الأراضي الفلسطينية',
  SA: 'KSA',
  SY: 'سورية',
  TR: 'Turkey',
  US: 'USA United States of America الولايات المتحدة الأمريكية أمريكا',
}

/** Chooses a country by name. The person never sees `code`, the ISO code that is stored and sent. */
export function CountryField({ code, onChange, error }: { code: string | null; onChange: (code: string) => void; error?: string | null }) {
  const { t, pick } = useLocale()
  const options = (): SearchOption[] =>
    Object.entries(countryNames)
      .map(([value, names]) => ({ value, title: pick(names), search: [...names, otherNames[value] ?? ''].join(' ') }))
      .sort((a, b) => (nameKey(a.title) < nameKey(b.title) ? -1 : 1))
  const saved = code ? countryNames[code] : undefined
  const shown = !code ? t('اختر من القائمة', 'Choose from the list') : saved ? pick(saved) : t('دولة محفوظة ليست في القائمة', 'Saved country, not in the list')
  return <SearchSelect label={t('الدولة', 'Country')} shown={shown} value={code} options={options} onChange={onChange} searchLabel={t('ابحث عن دولة', 'Search for a country')} error={error} />
}
