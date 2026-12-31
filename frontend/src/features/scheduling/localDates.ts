const dayMs = 86_400_000

const toMs = (date: string) => Date.parse(`${date}T00:00:00Z`)
const fromMs = (ms: number) => new Date(ms).toISOString().slice(0, 10)

/** Plain `YYYY-MM-DD` arithmetic. A local date has no time zone, so daylight saving cannot move it. */
export const addDays = (date: string, days: number) => fromMs(toMs(date) + days * dayMs)
export const daysBetween = (from: string, to: string) => Math.round((toMs(to) - toMs(from)) / dayMs)

/** 0 is Sunday, as in the contract. */
export const weekdayOf = (date: string) => new Date(toMs(date)).getUTCDay()

/** A local date as a moment that shows the same day when it is written in UTC. */
export const asUtcNoon = (date: string) => `${date}T12:00:00Z`

/** `HH:MM` as minutes, or null when it is not a clock time. */
export function clockMinutes(clock: string): number | null {
  const match = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(clock)
  return match ? Number(match[1]) * 60 + Number(match[2]) : null
}

const dayMinutes = 1440
export const clockOf = (minutes: number) => {
  const ofDay = minutes % dayMinutes
  return `${String(Math.floor(ofDay / 60)).padStart(2, '0')}:${String(ofDay % 60).padStart(2, '0')}`
}

/** Minutes from one clock time to the next time the clock shows the other. The same time is a whole day later. */
export const minutesBetween = (start: number, end: number) => (end - start + dayMinutes) % dayMinutes || dayMinutes
