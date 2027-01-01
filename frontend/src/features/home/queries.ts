import { queryOptions, useQuery, useQueryClient, type QueryClient } from '@tanstack/react-query'
import { useEffect, useRef } from 'react'
import { api, unwrap, type Schema } from '@/api/client'
import { useReloadOnNotice } from '@/features/circles/useReloadOnNotice'
import { nextDayStart } from '@/lib/dates'
import { useViewerTimeZone } from '@/lib/useDateTexts'

/** The server's answer, and when it arrived on a clock that nobody can set. */
export type Home = Schema<'Home'> & { receivedAt: number }

const minute = 60_000
/** How soon to ask again when the load at the end of that time failed. */
const retryAfter = 30_000
const noticePause = 10_000

/** The server's time now, whatever the clock of this device says. */
export const serverTime = (home: Home) => Date.parse(home.generated_at) + performance.now() - home.receivedAt

/** Whether this page knows the state of a session. A newer server may have more of them. */
export const isKnownSession = ({ state }: Schema<'HomeSession'>) => ['upcoming', 'due', 'live'].includes(state)

/**
 * How long the answer stays true: until the next day, because it says "today" and
 * "tomorrow", until a planned session starts or ends, or for a minute while one is live,
 * because only its participants hear that it ended.
 */
function staysTrueFor(home: Home, now: number, zone: string) {
  const waits = [home.learning?.session, home.circles?.session].flatMap((session) => {
    if (session?.state === 'live') return minute
    const next = session?.state === 'due' ? session.ends_at : session?.state === 'upcoming' ? session.starts_at : undefined
    return next ? Date.parse(next) - now : []
  })
  const wait = Math.min(nextDayStart(Date.parse(home.generated_at), zone) - now, ...waits)
  return wait > 0 ? wait : retryAfter
}

const homeQuery = queryOptions({
  queryKey: ['home'],
  queryFn: async (): Promise<Home> => ({ ...(await unwrap(api.GET('/users/me/home'))), receivedAt: performance.now() }),
  // An answer given on another page, or anywhere else, may have changed any part of it.
  refetchOnMount: 'always',
  refetchOnWindowFocus: 'always',
  refetchOnReconnect: 'always',
  // Offline, the first load must fail with its words instead of waiting silently.
  networkMode: 'always',
})

async function reloadHome(client: QueryClient) {
  const state = client.getQueryState(homeQuery.queryKey)
  const isFirstLoad = state?.data === undefined && state?.fetchStatus === 'fetching'
  await client.refetchQueries(homeQuery)
  // A first load is not started over, so its answer may be older than the notice.
  if (isFirstLoad) await client.refetchQueries(homeQuery)
}

/** Runs `load` at once, and turns every call of the next `pause` into one more run at its end. */
function useAtMostEvery(pause: number, load: () => void) {
  const timer = useRef<number>(undefined)
  const isAskedAgain = useRef(false)
  useEffect(() => () => {
    window.clearTimeout(timer.current)
    timer.current = undefined
  }, [])
  return function run() {
    isAskedAgain.current = timer.current !== undefined
    if (isAskedAgain.current) return
    load()
    timer.current = window.setTimeout(() => {
      timer.current = undefined
      if (isAskedAgain.current) run()
    }, pause)
  }
}

/** Everything Home shows, loaded again whenever it may have changed. */
export function useHome() {
  const client = useQueryClient()
  useReloadOnNotice(useAtMostEvery(noticePause, () => void reloadHome(client)))
  const zone = useViewerTimeZone()
  return useQuery({
    ...homeQuery,
    refetchInterval: ({ state: { data } }) => data !== undefined && staysTrueFor(data, serverTime(data), zone),
  })
}
