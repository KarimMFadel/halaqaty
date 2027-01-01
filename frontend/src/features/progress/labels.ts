import { CalendarX2, Check, CircleCheck, CircleDashed, CircleQuestionMark, Clock, Hourglass, Minus, RefreshCw, TriangleAlert, X, type LucideIcon } from 'lucide-react'
import { useMemo } from 'react'
import type { Schema } from '@/api/client'
import { useUser } from '@/auth/store'
import { unknownText, useLocale, type Language, type Text } from '@/i18n/locale'
import { arabicCounted } from '@/lib/arabicCount'
import { clockTime, dayMonth, fullDate, weekday } from '@/lib/dates'
import { viewerTimeZone } from '@/lib/viewerTimeZone'
import { ayahNumbers, inReadingOrder, isolated, makeRange, rangeText, unbrokenSurah, type DivisionLevel } from './quran'

export type Recitation = Schema<'Recitation'>
export type SurahStatus = Schema<'SurahStatus'>
export type AttendanceStatus = Schema<'AttendanceStatus'>
export type AssessmentOutcome = Schema<'AssessmentOutcome'>

export interface StatusLabel { icon: LucideIcon; text: Text }

const recitationTypes: Record<Schema<'RecitationType'>, Text> = {
  new_memorization: ['حفظ جديد', 'New memorization'],
  revision: ['مراجعة قريبة', 'Near revision'],
  old_revision: ['مراجعة بعيدة', 'Far revision'],
  test: ['اختبار', 'Test'],
}
const grades: Record<Schema<'Grade'>, Text> = {
  excellent: ['ممتاز', 'Excellent'],
  good: ['جيد', 'Good'],
  acceptable: ['مقبول', 'Acceptable'],
  needs_review: ['يحتاج مراجعة', 'Needs review'],
  repeat: ['إعادة', 'Repeat'],
}
const outcomes: Record<AssessmentOutcome, Text> = {
  memorized: ['محفوظة', 'Memorized'],
  needs_revision: ['تحتاج مراجعة', 'Needs recap'],
  deferred: ['مؤجل', 'Deferred'],
}
const levels: Record<DivisionLevel, Text> = { juz: ['جزء', 'Juz'], hizb: ['حزب', 'Hizb'], rub: ['ربع', "Rub'"] }

/** The order the statuses are listed in, best known first. */
export const surahStatuses: readonly SurahStatus[] = ['memorized', 'in_revision', 'needs_recap', 'in_progress', 'not_started']
const surahStatusLabels: Record<SurahStatus, StatusLabel> = {
  memorized: { icon: CircleCheck, text: ['محفوظة', 'Memorized'] },
  in_revision: { icon: RefreshCw, text: ['قيد المراجعة', 'In revision'] },
  needs_recap: { icon: TriangleAlert, text: ['تحتاج مراجعة', 'Needs recap'] },
  in_progress: { icon: Clock, text: ['قيد الحفظ', 'In progress'] },
  not_started: { icon: CircleDashed, text: ['لم تبدأ', 'Not started'] },
}
const unknownStatus: StatusLabel = { icon: CircleQuestionMark, text: ['حالة غير معروفة', 'Unknown status'] }
/** A status a newer server may add still gets words. */
export const surahStatusLabel = (status: SurahStatus): StatusLabel => surahStatusLabels[status] ?? unknownStatus

const attendanceLabels: Record<AttendanceStatus, StatusLabel> = {
  present: { icon: Check, text: ['حاضر', 'Present'] },
  late: { icon: Clock, text: ['متأخر', 'Late'] },
  absent: { icon: X, text: ['غائب', 'Absent'] },
  excused: { icon: CalendarX2, text: ['بعذر', 'Excused'] },
}
/** Null is a session held before attendance was recorded. */
export const attendanceLabel = (status: AttendanceStatus | null): StatusLabel =>
  status === null ? { icon: Minus, text: ['غير مسجل', 'Not recorded'] } : (attendanceLabels[status] ?? unknownStatus)

type Excuse = Pick<Schema<'ExcuseRequest'>, 'status' | 'is_applicable'>
/** An excuse beside an attendance status, which its own status could be mistaken for. */
export function excuseLabel({ status, is_applicable }: Excuse): StatusLabel {
  if (!is_applicable) return { icon: CalendarX2, text: ['عذر مغلق', 'Excuse closed'] }
  if (status === 'pending') return { icon: Hourglass, text: ['عذر قيد المراجعة', 'Excuse under review'] }
  if (status === 'approved') return { icon: Check, text: ['عذر مقبول', 'Excuse accepted'] }
  if (status === 'rejected') return { icon: X, text: ['عذر غير مقبول', 'Excuse not accepted'] }
  return { icon: CircleQuestionMark, text: ['عذر: غير معروف', 'Excuse: Unknown'] }
}

type Rate = Schema<'Rate'>

/** Text and dates shared by the progress pages. Dates fall on days of `timeZone`. */
export function progressLabels(language: Language, timeZone?: string) {
  const isRtl = language === 'ar'
  const t = (arabic: string, english: string) => (isRtl ? arabic : english)
  const pick = ([arabic, english]: Text = unknownText) => t(arabic, english)
  // A middle dot beside Arabic numbers reads as a zero, so Arabic uses a comma.
  const facts = (...parts: (string | false | null | undefined)[]) => parts.filter(Boolean).join(isRtl ? '، ' : ' · ')
  const year = (moment: Date | string) => new Intl.DateTimeFormat('en-US', { year: 'numeric', timeZone }).format(new Date(moment))
  /** Day and month, with the year unless it is the current one. */
  const date = (moment: string, withYear = false) =>
    withYear || year(moment) !== year(new Date()) ? fullDate(moment, language, timeZone) : dayMonth(moment, language, timeZone)

  /** Whole percent. Only a complete value reads 100%, and only zero reads 0%. */
  const percent = (value: number) => (value <= 0 ? '0%' : value >= 100 ? '100%' : `${Math.min(99, Math.max(1, Math.round(value)))}%`)

  const sessions = (count: number) => {
    if (!isRtl) return `${count} session${count === 1 ? '' : 's'}`
    if (count === 1) return 'جلسة واحدة'
    return count === 2 ? 'جلستين' : `${count} ${arabicCounted(count, { few: 'جلسات', many: 'جلسة', other: 'جلسة' })}`
  }
  /** Counts full days, like the server's 30-day reminder. */
  const timeSince = (moment: string) => {
    const days = Math.floor((Date.now() - Date.parse(moment)) / 86_400_000)
    if (days < 1) return t('منذ أقل من يوم', 'less than a day ago')
    if (!isRtl) return `${days} day${days === 1 ? '' : 's'} ago`
    const arabic = days === 1 ? 'يوم' : days === 2 ? 'يومين' : `${days} ${arabicCounted(days, { few: 'أيام', many: 'يومًا', other: 'يوم' })}`
    return `منذ ${arabic}`
  }

  return {
    language, isRtl, t, pick, facts, date, percent, sessions,
    /** Weekday, day and time of a session. */
    dateTime: (moment: string) =>
      `${weekday(moment, language, timeZone)}${t('', ',')} ${date(moment)}${t('،', ',')} ${clockTime(moment, language, timeZone)}`,
    weekdayDate: (moment: string) => `${weekday(moment, language, timeZone)}${t('', ',')} ${date(moment)}`,
    /** An inclusive range of calendar days, which have no time zone. */
    dayRange: (from: string, to: string) => {
      const start = from.slice(0, 4) === to.slice(0, 4) ? dayMonth(from, language, 'UTC') : fullDate(from, language, 'UTC')
      return t(`من ${start} إلى ${fullDate(to, 'ar', 'UTC')}`, `${start} to ${fullDate(to, 'en', 'UTC')}`)
    },
    day: (value: string) => dayMonth(value, language, 'UTC'),
    month: (value: string) => new Intl.DateTimeFormat(isRtl ? 'ar-EG' : 'en-US', { month: 'long', timeZone: 'UTC' }).format(new Date(value)),
    name: isolated,
    person: (name: string | null) => (name === null ? t('مستخدم محذوف', 'Deleted user') : isolated(name === 'Member' ? t('عضو', 'Member') : name)),
    surah: (surah: { name_arabic: string; name_transliterated: string }) => isolated(t(surah.name_arabic, surah.name_transliterated)),
    ranges: (ranges: Schema<'SurahDetail'>['covered_ranges']) =>
      inReadingOrder(ranges.map((range) => ayahNumbers(range.from_ayah, range.to_ayah, language)).join(t('، ', ', ')), language),
    recitationType: (type: keyof typeof recitationTypes) => pick(recitationTypes[type]),
    recitationTitle: (recitation: Recitation) =>
      rangeText(makeRange(recitation.surah_id, recitation.from_ayah, recitation.to_surah_id ?? recitation.surah_id, recitation.to_ayah), language),
    grade: (grade: Schema<'Grade'> | null) => (grade === null ? t('لم تُقيّم بعد', 'Not graded yet') : pick(grades[grade])),
    outcome: (outcome: AssessmentOutcome) => (outcomes[outcome] ? pick(outcomes[outcome]) : t('قرار غير معروف', 'Unknown decision')),
    level: (level: DivisionLevel) => pick(levels[level]),
    /** A division's number, and its Arabic name in both languages if it has one. */
    division: (level: DivisionLevel, number: number, nameArabic: string | null) =>
      facts(`${pick(levels[level])} ${number}`, nameArabic && isolated(nameArabic)),
    coverage: (covered: number, total: number, value: number) =>
      facts(t(`${covered} من ${total} ${arabicCounted(total, { few: 'آيات', many: 'آية', other: 'آية' })}`, `${covered} of ${total} Ayahs`), percent(value)),
    /** A rate without sessions is missing, not zero. */
    rate: (rate: Rate) => (rate.percent === null ? t('غير متاح', 'Not available') : percent(rate.percent)),
    rateSessions: (rate: Rate) => t(`${rate.numerator} من ${sessions(rate.denominator)}`, `${rate.numerator} of ${sessions(rate.denominator)}`),
    rateCounts: (rate: Rate) => t(`${rate.numerator} من ${rate.denominator}`, `${rate.numerator} of ${rate.denominator}`),
    lastRevision: ({ at, source }: NonNullable<Schema<'SurahProgress'>['last_revision']>) =>
      `${source === 'assessment' ? t('اعتُمد الحفظ', 'Approved') : t('آخر مراجعة', 'Last revised')} ${timeSince(at)}`,
    readOnlyUntil: (accessUntil: string) => {
      const day = date(accessUntil, true)
      return facts(t('للقراءة فقط', 'Read only'), t(`السجلات حتى ${day}`, `records through ${day}`))
    },
  }
}
export type ProgressLabels = ReturnType<typeof progressLabels>

/** Labels in the person's language and own time zone. */
export function useProgressLabels(): ProgressLabels {
  const { language } = useLocale()
  const timezone = viewerTimeZone(useUser().timezone)
  return useMemo(() => progressLabels(language, timezone), [language, timezone])
}

/** A range in words, for a reader who does not know the app's short form. */
export function rangeInWords(recitation: { surah: string; from: number; endSurah: string | null; to: number }, isRtl: boolean) {
  const start = unbrokenSurah(recitation.surah)
  const { from, to } = recitation
  if (recitation.endSurah !== null) {
    const end = unbrokenSurah(recitation.endSurah)
    return isRtl ? `من سورة ${start}، الآية ${from}، إلى سورة ${end}، الآية ${to}` : `From ${start}, Ayah ${from}, to ${end}, Ayah ${to}`
  }
  if (from === to) return isRtl ? `سورة ${start}، الآية ${from}` : `${start}, Ayah ${from}`
  return isRtl ? `سورة ${start}، الآيات ${from} إلى ${to}` : `${start}, Ayahs ${from} to ${to}`
}
