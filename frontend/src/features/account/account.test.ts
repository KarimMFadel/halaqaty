import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { birthDateProblem, isBelowMinimumAge, isoBirthDate, withMonthOrYear } from './birthDate'
import { countryNames } from './countryNames'
import { loadLegalText, parseLegalText } from './legalText'
import { resetFailure } from './signInChecks'

describe('date of birth', () => {
  it('clears a day the month does not have and never moves it', () => {
    const cleared = withMonthOrYear({ day: 31, month: 1, year: 2001 }, { month: 4 })
    expect(cleared).toEqual({ day: undefined, month: 4, year: 2001, lostDay: 31 })
    // The next month has the day, so nothing is said about it any more.
    expect(withMonthOrYear(cleared, { month: 5 })).toEqual({ day: undefined, month: 5, year: 2001, lostDay: undefined })
  })

  it('accepts 29 February until a year without it is chosen', () => {
    const leapDay = { day: 29, month: 2 }
    expect(withMonthOrYear(leapDay, { year: 2004 }).day).toBe(29)
    expect(withMonthOrYear(leapDay, { year: 2001 }).lostDay).toBe(29)
  })

  it('counts 13 years to the UTC day', () => {
    const now = new Date('2026-03-01T00:00:00Z')
    expect(isBelowMinimumAge('2013-03-01', now)).toBe(false)
    expect(isBelowMinimumAge('2013-03-02', now)).toBe(true)
    // Born on 29 February: reached on 1 March in a year without it.
    expect(isBelowMinimumAge('2012-02-29', new Date('2025-02-28T23:59:59Z'))).toBe(true)
    expect(isBelowMinimumAge('2012-02-29', new Date('2025-03-01T00:00:00Z'))).toBe(false)
  })

  it('refuses a missing, partial or future date', () => {
    const now = new Date('2026-06-15T12:00:00Z')
    expect(birthDateProblem({}, { isRequired: true, now })).not.toBeNull()
    expect(birthDateProblem({}, { isRequired: false, now })).toBeNull()
    expect(birthDateProblem({ day: 1, month: 2 }, { isRequired: false, now })).not.toBeNull()
    expect(birthDateProblem({ day: 16, month: 6, year: 2026 }, { isRequired: false, now })).not.toBeNull()
    expect(birthDateProblem({ day: 15, month: 6, year: 2026 }, { isRequired: false, now })).toBeNull()
    expect(isoBirthDate({ day: 5, month: 9, year: 1999 })).toBe('1999-09-05')
  })
})

it('names every country exactly as the mobile app does', () => {
  const dart = readFileSync('../mobile/lib/core/country_names.dart', 'utf8')
  const rows = [...dart.matchAll(/'([A-Z]{2})': \(\s*ar: '(.*?)',\s*en: ['"](.*?)['"],?\s*\)/g)]
  expect(rows).toHaveLength(249)
  expect(Object.fromEntries(rows.map(([, code, arabic, english]) => [code, [arabic, english]]))).toEqual(countryNames)
})

describe('legal texts', () => {
  it.each(['terms', 'privacy'] as const)('reads all of %s in both languages', async (name) => {
    const [arabic, english] = await Promise.all([loadLegalText(name, 'ar'), loadLegalText(name, 'en')])
    expect(arabic.map((block) => block.kind)).toEqual(english.map((block) => block.kind))
    expect(arabic.filter((block) => block.kind === 'heading').length).toBeGreaterThan(5)
    // Nothing of the Markdown is left for a reader to see.
    expect(JSON.stringify([arabic, english])).not.toMatch(/\*\*|\]\(|\| ?---|"text":"#/)
  })

  it('keeps HTML as text and points every link at the privacy policy', () => {
    expect(parseLegalText('<img src=x onerror=alert(1)> [here](javascript:alert(1)')).toEqual([
      { kind: 'paragraph', spans: [{ kind: 'plain', text: '<img src=x onerror=alert(1)> ' }, { kind: 'privacy', text: 'here' }] },
    ])
  })
})

it('never tells which emails have an account', () => {
  expect(resetFailure('auth/user-not-found')).toBeNull()
  expect(resetFailure('auth/user-disabled')).toBeNull()
  expect(resetFailure('auth/network-request-failed')).not.toBeNull()
})
