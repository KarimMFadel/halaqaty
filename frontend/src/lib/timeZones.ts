import type { Language } from '@/i18n/locale'

// Same cities and names as mobile/lib/features/scheduling/presentation/time_zone_field.dart.
/** Cities of the Arab world, listed first and named in Arabic. */
const arabCities: Record<string, string> = {
  'Africa/Cairo': 'القاهرة',
  'Asia/Riyadh': 'الرياض',
  'Asia/Dubai': 'دبي',
  'Asia/Kuwait': 'الكويت',
  'Asia/Qatar': 'الدوحة',
  'Asia/Bahrain': 'المنامة',
  'Asia/Muscat': 'مسقط',
  'Asia/Aden': 'صنعاء',
  'Asia/Baghdad': 'بغداد',
  'Asia/Amman': 'عمّان',
  'Asia/Damascus': 'دمشق',
  'Asia/Beirut': 'بيروت',
  'Asia/Jerusalem': 'القدس',
  'Asia/Gaza': 'غزة',
  'Africa/Khartoum': 'الخرطوم',
  'Africa/Tripoli': 'طرابلس',
  'Africa/Tunis': 'تونس',
  'Africa/Algiers': 'الجزائر',
  'Africa/Casablanca': 'الدار البيضاء',
  'Africa/Nouakchott': 'نواكشوط',
  'Africa/Mogadishu': 'مقديشو',
  'Africa/Djibouti': 'جيبوتي',
}

/** Zones whose English name is not the last part of their ID. */
const englishCities: Record<string, string> = {
  'Asia/Qatar': 'Doha',
  'Asia/Bahrain': 'Manama',
  'Asia/Aden': "Sana'a",
}

/** Other words people may search for. */
const searchWords: Record<string, string> = {
  'Asia/Riyadh': 'مكة المدينة المنورة جدة السعودية makkah mecca madinah jeddah',
  'Africa/Cairo': 'مصر egypt',
  'Asia/Dubai': 'أبوظبي الإمارات abu dhabi uae',
  'Asia/Qatar': 'قطر',
  'Asia/Aden': 'عدن اليمن yemen',
}

const cityAreas = new Set(['Africa', 'America', 'Asia', 'Atlantic', 'Australia', 'Europe', 'Indian', 'Pacific'])
const isCityZone = (zone: string) => cityAreas.has(zone.split('/')[0] ?? '')

/** The server stores this until a person chooses a zone, and the list does not offer it. */
export const unchosenTimeZone = 'UTC'

export const browserTimeZone = () => Intl.DateTimeFormat().resolvedOptions().timeZone

/** The name people know a time zone by: its city. */
export function timeZoneCity(zone: string, language: Language): string {
  if (zone === unchosenTimeZone) return language === 'ar' ? 'التوقيت العالمي' : 'Universal time'
  const arabic = language === 'ar' ? arabCities[zone] : undefined
  return arabic ?? englishCities[zone] ?? (zone.split('/').at(-1) ?? zone).replaceAll('_', ' ')
}

/** The browser's zone first, then Arab cities, then the rest by name. */
export function cityTimeZones(): string[] {
  const own = browserTimeZone()
  const rest = Intl.supportedValuesOf('timeZone')
    .filter((zone) => isCityZone(zone) && !(zone in arabCities))
    .sort((a, b) => timeZoneCity(a, 'en').localeCompare(timeZoneCity(b, 'en')))
  return [...new Set([...(isCityZone(own) ? [own] : []), ...Object.keys(arabCities), ...rest])]
}

/** The difference from UTC at a moment, such as `UTC+3`. It stays in one direction inside Arabic text. */
export function utcOffset(zone: string, at = new Date()): string {
  const name = new Intl.DateTimeFormat('en-US', { timeZone: zone, timeZoneName: 'shortOffset' })
    .formatToParts(at)
    .find((part) => part.type === 'timeZoneName')?.value
  const offset = (name ?? 'GMT').replace('GMT', 'UTC').replace('\u2212', '-')
  return offset === 'UTC' ? offset : `\u2066${offset}\u2069`
}

/** The city of a zone with its difference from UTC today, because daylight saving changes it. */
export const timeZoneLabel = (zone: string, language: Language) =>
  isCityZone(zone) ? `${timeZoneCity(zone, language)} · ${utcOffset(zone)}` : timeZoneCity(zone, language)

/** Everything a search for a zone may match: its ID, its city in both languages and other words. */
export const timeZoneSearch = (zone: string) =>
  [zone, timeZoneCity(zone, 'ar'), timeZoneCity(zone, 'en'), searchWords[zone] ?? ''].join(' ')

/** What a calendar and a wall clock show in a zone at a moment. */
export function wallClock(instant: Date | string, zone: string): { date: string; minutes: number } {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat('en-US', { timeZone: zone, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit' })
      .formatToParts(new Date(instant))
      .map(({ type, value }) => [type, value]),
  )
  return { date: `${parts.year}-${parts.month}-${parts.day}`, minutes: Number(parts.hour) * 60 + Number(parts.minute) }
}
