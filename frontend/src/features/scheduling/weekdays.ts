import type { Language } from '@/i18n/locale'
import { weekday } from '@/lib/dates'

/** The name of a weekday by its number in the contract. 4 January 2026 is a Sunday, which is 0. */
export const weekdayName = (day: number, language: Language) => weekday(new Date(Date.UTC(2026, 0, 4 + day, 12)), language, 'UTC')
