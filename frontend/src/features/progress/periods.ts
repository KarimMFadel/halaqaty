/** Calendar days as `YYYY-MM-DD`, moved in UTC so no time zone can shift them. */
const moved = (day: string, days: number) => {
  const date = new Date(`${day}T00:00:00Z`)
  date.setUTCDate(date.getUTCDate() + days)
  return date.toISOString().slice(0, 10)
}

/** The full Saturday-to-Friday week before the one that holds `lastDay`. */
export function lastWeekBefore(lastDay: string) {
  const sinceSaturday = (new Date(`${lastDay}T00:00:00Z`).getUTCDay() + 1) % 7
  return { from_date: moved(lastDay, -sinceSaturday - 7), to_date: moved(lastDay, -sinceSaturday - 1) }
}

/** The month that holds `lastDay`, up to that day. */
export const monthThrough = (lastDay: string) => ({ from_date: `${lastDay.slice(0, 7)}-01`, to_date: lastDay })
