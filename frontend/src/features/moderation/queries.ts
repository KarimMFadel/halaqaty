import { infiniteQueryOptions, queryOptions } from '@tanstack/react-query'
import { api, unwrap } from '@/api/client'
import type { ReportTab } from './rules'

/** The person's own warnings that still count. */
export const warningsQuery = queryOptions({
  queryKey: ['account', 'warnings'],
  queryFn: async () => (await unwrap(api.GET('/users/me/warnings'))).data,
})

export const reportsQuery = (status: ReportTab) =>
  infiniteQueryOptions({
    queryKey: ['staff-reports', 'list', status],
    staleTime: 0,
    initialPageParam: undefined as string | undefined,
    getNextPageParam: (page: { next_cursor: string | null }) => page.next_cursor ?? undefined,
    queryFn: ({ pageParam: cursor }) => unwrap(api.GET('/staff/reports', { params: { query: { status, cursor } } })),
  })

/** Addresses of the reported file work for 15 minutes. */
const renewMediaMs = 10 * 60_000

export const reportQuery = (reportId: string) =>
  queryOptions({
    queryKey: ['staff-reports', 'report', reportId],
    staleTime: 0,
    refetchInterval: ({ state }) => (state.data?.message?.media_url ? renewMediaMs : false),
    queryFn: () => unwrap(api.GET('/staff/reports/{reportId}', { params: { path: { reportId } } })),
  })
