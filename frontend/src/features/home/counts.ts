import type { Language } from '@/i18n/locale'
import { arabicCounted } from '@/lib/arabicCount'

interface CountedWord {
  one: string
  two: string
  /** The two after a preposition or as an object, where it differs. */
  twoOf?: string
  few: string
  many: string
  /** After round hundreds, where it differs from `many`. */
  other?: string
  english: readonly [one: string, more: string]
}

// The table of docs/engineering/design/HOME_COPY.md.
const words = {
  day: { one: 'يوم', two: 'يومين', few: 'أيام', many: 'يومًا', other: 'يوم', english: ['day', 'days'] },
  hour: { one: 'ساعة', two: 'ساعتين', few: 'ساعات', many: 'ساعة', english: ['hour', 'hours'] },
  minute: { one: 'دقيقة', two: 'دقيقتين', few: 'دقائق', many: 'دقيقة', english: ['minute', 'minutes'] },
  ayah: { one: 'آية واحدة', two: 'آيتان', twoOf: 'آيتين', few: 'آيات', many: 'آية', english: ['Ayah', 'Ayahs'] },
  surah: { one: 'سورة', two: 'سورتان', few: 'سور', many: 'سورة', english: ['Surah', 'Surahs'] },
  juz: { one: 'جزء', two: 'جزآن', twoOf: 'جزأين', few: 'أجزاء', many: 'جزءًا', other: 'جزء', english: ["Juz'", "Juz'"] },
  session: { one: 'جلسة واحدة', two: 'جلستان', twoOf: 'جلستين', few: 'جلسات', many: 'جلسة', english: ['session', 'sessions'] },
  student: { one: 'طالب واحد', two: 'طالبان', twoOf: 'طالبين', few: 'طلاب', many: 'طالبًا', other: 'طالب', english: ['student', 'students'] },
  thing: { one: 'أمر واحد', two: 'أمران', few: 'أمور', many: 'أمرًا', other: 'أمر', english: ['thing', 'things'] },
  message: { one: 'رسالة', two: 'رسالتان', few: 'رسائل', many: 'رسالة', english: ['message', 'messages'] },
  invitation: { one: 'دعوة', two: 'دعوتان', few: 'دعوات', many: 'دعوة', english: ['invitation', 'invitations'] },
  joinRequest: { one: 'طلب انضمام', two: 'طلبا انضمام', few: 'طلبات انضمام', many: 'طلب انضمام', english: ['join request', 'join requests'] },
  excuse: { one: 'عذر', two: 'عذران', few: 'أعذار', many: 'عذرًا', other: 'عذر', english: ['excuse', 'excuses'] },
  weakGrade: { one: 'درجة ضعيفة', two: 'درجتان ضعيفتان', few: 'درجات ضعيفة', many: 'درجة ضعيفة', english: ['weak grade', 'weak grades'] },
} satisfies Record<string, CountedWord>
export type Counted = keyof typeof words

/** The noun that follows a number shown on its own. */
export function nounAfter(word: Counted, count: number, language: Language) {
  const { one, two, few, many, other = many, english }: CountedWord = words[word]
  if (language === 'en') return count === 1 ? english[0] : english[1]
  if (count === 1) return one
  return count === 2 ? two : arabicCounted(count, { few, many, other })
}

/** The number and its noun. Arabic says one and two without a digit; `isObject` is the form after "in", "of" or a verb. */
export function countedParts(word: Counted, count: number, language: Language, isObject = false): { digits: string; noun: string } {
  const { twoOf }: CountedWord = words[word]
  const noun = isObject && count === 2 && language === 'ar' && twoOf ? twoOf : nounAfter(word, count, language)
  return { digits: language === 'ar' && (count === 1 || count === 2) ? '' : String(count), noun }
}

export function counted(word: Counted, count: number, language: Language, isObject = false) {
  const { digits, noun } = countedParts(word, count, language, isObject)
  return digits ? `${digits} ${noun}` : noun
}
