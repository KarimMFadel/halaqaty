import { infiniteQueryOptions, queryOptions, type QueryClient } from '@tanstack/react-query'
import { api, unwrap } from '@/api/client'
import { ApiError } from '@/api/errors'
import type { DivisionLevel } from './quran'
import { lastWeekBefore, monthThrough } from './periods'

/** Whose progress is read. A student reads all their circles or one of them; staff always name their own circle. */
export type Scope =
  | { kind: 'mine'; circleId?: string }
  | { kind: 'student'; circleId: string; studentId: string; allCircles: boolean }

export const ownCircle = (scope: Scope): Scope => (scope.kind === 'mine' ? scope : { ...scope, allCircles: false })

/** Not found or no access: a retry cannot help, and what was loaded before must not stay. */
export const isUnavailable = (error: unknown) => error instanceof ApiError && [401, 403, 404].includes(error.status)

const scopeKey = (scope: Scope) =>
  scope.kind === 'mine'
    ? (['progress', 'mine', scope.circleId ?? 'all'] as const)
    : ([...studentKey(scope), scope.allCircles ? 'all' : 'circle'] as const)

/** Everything loaded about one student in one circle. */
export const studentKey = ({ circleId, studentId }: { circleId: string; studentId: string }) => ['progress', 'student', circleId, studentId] as const

const studentCall = (scope: Extract<Scope, { kind: 'student' }>) => ({
  path: { circleId: scope.circleId, userId: scope.studentId },
  query: scope.allCircles ? { scope: 'all' as const } : {},
})

/** When the server refuses one part of a student, the student's map is asked again: it decides what the page may still show. */
async function followingAccess<T>(scope: Scope, client: QueryClient, load: () => Promise<T>): Promise<T> {
  try {
    return await load()
  } catch (error) {
    if (scope.kind === 'student' && isUnavailable(error)) {
      void client.invalidateQueries({ queryKey: mapQuery(ownCircle(scope)).queryKey, exact: true })
    }
    throw error
  }
}

export const mapQuery = (scope: Scope) =>
  queryOptions({
    queryKey: [...scopeKey(scope), 'map'],
    queryFn: () =>
      scope.kind === 'mine'
        ? unwrap(api.GET('/students/me/progress', { params: { query: { circle_id: scope.circleId } } }))
        : unwrap(api.GET('/circles/{circleId}/progress/{userId}', { params: studentCall(scope) })),
  })

export const divisionsQuery = (scope: Scope, level: DivisionLevel) =>
  queryOptions({
    queryKey: [...scopeKey(scope), 'divisions', level],
    queryFn: ({ client }) =>
      followingAccess(scope, client, async () => {
        const { data } = await (scope.kind === 'mine'
          ? unwrap(api.GET('/students/me/progress/divisions', { params: { query: { level, circle_id: scope.circleId } } }))
          : unwrap(api.GET('/circles/{circleId}/progress/{userId}/divisions', { params: { path: studentCall(scope).path, query: { ...studentCall(scope).query, level } } })))
        // The server's boundaries are missing. That is a failed load, not a Quran without divisions.
        if (data.length === 0) throw new ApiError(500, null)
        return data
      }),
  })

/** Sessions, newest first. `practicedOnly` narrows a student's own list; staff lists have no such filter. */
export const sessionsQuery = (scope: Scope, practicedOnly: boolean) =>
  infiniteQueryOptions({
    queryKey: [...scopeKey(scope), 'sessions', scope.kind === 'mine' && practicedOnly],
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (page: { next_cursor: string | null }) => page.next_cursor ?? undefined,
    queryFn: ({ client, pageParam: cursor }) =>
      followingAccess(scope, client, () =>
        scope.kind === 'mine'
          ? unwrap(api.GET('/students/me/sessions/history', { params: { query: { circle_id: scope.circleId, practiced_only: practicedOnly, cursor } } }))
          : unwrap(api.GET('/circles/{circleId}/progress/{userId}/sessions', { params: { path: studentCall(scope).path, query: { ...studentCall(scope).query, cursor } } })),
      ),
  })

export const surahQuery = (scope: Scope, surahId: number) =>
  infiniteQueryOptions({
    queryKey: [...scopeKey(scope), 'surah', surahId],
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (page: { next_cursor: string | null }) => page.next_cursor ?? undefined,
    queryFn: ({ client, pageParam: cursor }) =>
      followingAccess(scope, client, () =>
        scope.kind === 'mine'
          ? unwrap(api.GET('/students/me/progress/surahs/{surahId}', { params: { path: { surahId }, query: { circle_id: scope.circleId, cursor } } }))
          : unwrap(api.GET('/circles/{circleId}/progress/{userId}/surahs/{surahId}', { params: { path: { ...studentCall(scope).path, surahId }, query: { ...studentCall(scope).query, cursor } } })),
      ),
  })

/**
 * Both periods of the statistics and the latest weeks.
 *
 * The server names the last day first: the student's current day, or the day
 * former staff left. This device may be on another day, so its clock is not used.
 */
export const statisticsQuery = (scope: Scope) =>
  queryOptions({
    queryKey: [...scopeKey(ownCircle(scope)), 'statistics'],
    queryFn: ({ client }) =>
      followingAccess(scope, client, async () => {
        const load = (query: { period: 'week' | 'month'; from_date?: string; to_date?: string }) =>
          scope.kind === 'mine'
            ? unwrap(api.GET('/students/me/progress/stats', { params: { query: { ...query, circle_id: scope.circleId } } }))
            : unwrap(api.GET('/circles/{circleId}/progress/{userId}/stats', { params: { path: studentCall(scope).path, query } }))
        const recent = await load({ period: 'week' })
        const [lastWeek, thisMonth] = await Promise.all([
          load({ period: 'week', ...lastWeekBefore(recent.to_date) }),
          load({ period: 'month', ...monthThrough(recent.to_date) }),
        ])
        return { recent, lastWeek, thisMonth }
      }),
  })

/** All circles in the student's history, from every page. */
export const circleHistoryQuery = queryOptions({
  queryKey: ['progress', 'mine', 'circles'],
  queryFn: () =>
    allPages((cursor) => unwrap(api.GET('/students/me/circles/history', { params: { query: { limit: 100, cursor } } }))),
})

async function allPages<T>(load: (cursor: string | undefined) => Promise<{ data: T[]; next_cursor: string | null }>) {
  const rows: T[] = []
  let cursor: string | undefined
  do {
    const page = await load(cursor)
    rows.push(...page.data)
    cursor = page.next_cursor ?? undefined
  } while (cursor)
  return rows
}

/** The signed-in student's excuses in one circle, by session. */
export const myExcusesQuery = (circleId: string, myId: string) =>
  queryOptions({
    queryKey: ['progress', 'mine', 'excuses', circleId],
    staleTime: 0,
    queryFn: async () => {
      const requests = await allPages((cursor) =>
        unwrap(api.GET('/circles/{circleId}/excuse-requests', { params: { path: { circleId }, query: { limit: 100, cursor } } })))
      return new Map(requests.flatMap((request) =>
        // Staff of the circle see everyone's requests here.
        request.student_id === myId && 'session_id' in request.target ? [[request.target.session_id, request] as const] : []))
    },
  })

export const recitationQuery = (recitationId: string) =>
  queryOptions({
    queryKey: ['progress', 'mine', 'recitation', recitationId],
    queryFn: () => unwrap(api.GET('/students/me/recitations/{recitationId}', { params: { path: { recitationId } } })),
  })

export const circleProgressQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['progress', 'circle', circleId, 'summary'],
    queryFn: () => unwrap(api.GET('/circles/{circleId}/progress', { params: { path: { circleId } } })),
  })

export const surahInsightsQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['progress', 'circle', circleId, 'insights'],
    queryFn: async () => (await unwrap(api.GET('/circles/{circleId}/surah-insights', { params: { path: { circleId } } }))).data,
  })

export const endedSessionsQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['progress', 'circle', circleId, 'ended-sessions'],
    queryFn: async () =>
      // The server answers with every session, whatever `status` asks for.
      ((await unwrap(api.GET('/circles/{circleId}/sessions', { params: { path: { circleId }, query: { status: 'ended', limit: 100 } } }))).data ?? []).filter((session) => session.status === 'ended'),
  })

/** Every completed turn of an ended session, oldest first, for the circle's current staff. */
export const sessionTurnsQuery = (circleId: string, sessionId: string) =>
  queryOptions({
    queryKey: ['progress', 'circle', circleId, 'session', sessionId],
    queryFn: async () =>
      (await unwrap(api.GET('/circles/{circleId}/sessions/{sessionId}/recitations', { params: { path: { circleId, sessionId } } }))).data,
  })

/** A weekly plan that gives each kind its own day still finds them all. */
const roundHistory = 5

/** The completed turns of the circle's latest ended sessions, newest session first. The range picker of a new round starts from them. */
export const recentTurnsQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['progress', 'circle', circleId, 'recent-turns'],
    queryFn: async ({ client }) => {
      const ended = await client.fetchQuery(endedSessionsQuery(circleId))
      // The server lists them by when they were planned.
      const startOf = ({ actual_start }: (typeof ended)[number]) => Date.parse(actual_start ?? '') || 0
      const latest = [...ended].sort((a, b) => startOf(b) - startOf(a)).slice(0, roundHistory)
      return Promise.all(latest.map(({ id }) => client.fetchQuery(sessionTurnsQuery(circleId, id))))
    },
  })

export const sessionAttendanceQuery = (sessionId: string) =>
  queryOptions({
    queryKey: ['session', sessionId, 'attendance-records'],
    staleTime: 0, // A correction is made on another page.
    queryFn: () => unwrap(api.GET('/sessions/{sessionId}/attendance', { params: { path: { sessionId } } })),
  })

/** Circles the person taught or supervised, open for reading up to the day they left. */
export const formerCirclesQuery = queryOptions({
  queryKey: ['progress', 'former-circles'],
  queryFn: async () => (await unwrap(api.GET('/progress/former-circles'))).data,
})

/** What the signed-in student prepares, one entry per circle. */
export const myAssignmentsQuery = queryOptions({
  queryKey: ['progress', 'assignments', 'mine'],
  queryFn: async () => (await unwrap(api.GET('/students/me/assignments'))).data,
})

/** The open parts of every current student of a circle, for its current staff. */
export const circleAssignmentsQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['progress', 'assignments', 'circle', circleId],
    queryFn: async () => (await unwrap(api.GET('/circles/{circleId}/assignments', { params: { path: { circleId } } }))).data,
  })

/** Where the divisions start and end. This never changes, so one answer serves until the account does. */
export const quranDivisionsQuery = queryOptions({
  queryKey: ['progress', 'quran-divisions'],
  staleTime: Infinity,
  queryFn: async () => {
    const divisions = await unwrap(api.GET('/quran/divisions'))
    if (divisions.segments.length === 0) throw new ApiError(500, null)
    return divisions
  },
})
