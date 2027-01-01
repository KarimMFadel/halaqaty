import { expect, it } from 'vitest'
import { nextDayStart } from './dates'

it.each([
  ['an ordinary day', 'Africa/Cairo', '2027-01-07T16:00:00Z', '2027-01-07T22:00:00Z'],
  ['the first moment of a day', 'Africa/Cairo', '2027-01-07T22:00:00Z', '2027-01-08T22:00:00Z'],
  ['a day of 23 hours', 'America/New_York', '2027-03-14T05:00:00Z', '2027-03-15T04:00:00Z'],
  ['a day of 25 hours', 'America/New_York', '2027-11-07T04:00:00Z', '2027-11-08T05:00:00Z'],
  // The clock goes from 23:59 to 01:00.
  ['a day without a midnight', 'Africa/Cairo', '2027-04-29T12:00:00Z', '2027-04-29T22:00:00Z'],
  ['a zone at three quarters of an hour', 'Asia/Kathmandu', '2027-01-07T16:00:00Z', '2027-01-07T18:15:00Z'],
])('finds the start of the next day after %s', (_, zone, from, start) => {
  expect(new Date(nextDayStart(Date.parse(from), zone)).toISOString()).toBe(start.replace('Z', '.000Z'))
})
