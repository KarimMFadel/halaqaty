import { useLocale } from '@/i18n/locale'
import { browserTimeZone, cityTimeZones, timeZoneCity, timeZoneLabel, timeZoneSearch, utcOffset } from '@/lib/timeZones'
import { SearchSelect, type SearchOption } from './SearchSelect'

/** Chooses a time zone by city, with the zone of this device first. `value` is an IANA name. */
export function TimeZoneField({ value, onChange, error }: { value: string; onChange: (zone: string) => void; error?: string | null }) {
  const { t, language } = useLocale()
  const own = browserTimeZone()
  const options = (): SearchOption[] =>
    cityTimeZones().map((zone) => ({
      value: zone,
      title: timeZoneCity(zone, language),
      detail: zone === own ? `${t('منطقة جهازك', 'Your device')} · ${utcOffset(zone)}` : utcOffset(zone),
      search: timeZoneSearch(zone),
    }))
  return <SearchSelect label={t('المنطقة الزمنية', 'Time zone')} shown={timeZoneLabel(value, language)} value={value} options={options} onChange={onChange} searchLabel={t('ابحث عن مدينة', 'Search for a city')} error={error} />
}
