import type { Text } from '@/i18n/locale'

/** The earliest birth year the server accepts (ADR-040). */
export const firstBirthYear = 1900
/** Halaqaty is for people aged 13 and over for now (OQ-069). */
const minimumAge = 13

/** The chosen parts of a date of birth, each missing until it is chosen. Months count from 1. */
export interface BirthDateParts {
  day?: number
  month?: number
  year?: number
  /** The day that was cleared because the chosen month does not have it. */
  lostDay?: number
}

/** How many days the chosen month has. February has 29 until a year says otherwise. */
export const dayCount = ({ month, year }: BirthDateParts) => (month ? new Date(Date.UTC(year ?? 2000, month, 0)).getUTCDate() : 31)

/**
 * Applies a new month or year. A day it does not have is cleared, never moved
 * to another day, and stays cleared until the person chooses again.
 */
export function withMonthOrYear(parts: BirthDateParts, change: Pick<BirthDateParts, 'month' | 'year'>): BirthDateParts {
  const { month, year } = { ...parts, ...change }
  const isMissing = (day?: number) => day !== undefined && day > dayCount({ month, year })
  return {
    day: isMissing(parts.day) ? undefined : parts.day,
    month,
    year,
    lostDay: [parts.day, parts.lostDay].find(isMissing),
  }
}

export const isEmptyDate = ({ day, month, year }: BirthDateParts) => !day && !month && !year

const utcDay = (date: Date) => Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate())

/** The date as the server reads it, `YYYY-MM-DD`, or undefined until all three parts are chosen. */
export function isoBirthDate({ day, month, year }: BirthDateParts): string | undefined {
  if (!day || !month || !year) return undefined
  return new Date(Date.UTC(year, month - 1, day)).toISOString().slice(0, 10)
}

/**
 * Whether the person has not yet completed 13 years on the current UTC day,
 * the server's rule (ADR-040). A 29 February birthday is reached on 1 March in
 * years without it. The server stays authoritative.
 */
export function isBelowMinimumAge(isoDate: string, now = new Date()) {
  const born = new Date(isoDate)
  return utcDay(now) < Date.UTC(born.getUTCFullYear() + minimumAge, born.getUTCMonth(), born.getUTCDate())
}

/** Why a missing, partial or future date is refused. Being under 13 is not an error here: the form says it gently. */
export function birthDateProblem(parts: BirthDateParts, { isRequired, now = new Date() }: { isRequired: boolean; now?: Date }): Text | null {
  if (isEmptyDate(parts)) return isRequired ? ['تاريخ الميلاد مطلوب', 'Date of birth is required'] : null
  const date = isoBirthDate(parts)
  if (!date) return ['اختر اليوم والشهر والسنة', 'Choose the day, month and year']
  if (new Date(date).getTime() > utcDay(now)) return ['اختر تاريخًا حتى اليوم', 'Choose a date up to today']
  return null
}
