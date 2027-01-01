import { infiniteQueryOptions, queryOptions, useMutation, useQueryClient, type InfiniteData } from '@tanstack/react-query'
import { api, unwrap, type Schema } from '@/api/client'

type Page = Schema<'NotificationPage'>

export const historyQuery = infiniteQueryOptions({
  queryKey: ['notifications', 'history'],
  staleTime: 0,
  initialPageParam: undefined as string | undefined,
  getNextPageParam: (page: Page) => page.next_cursor ?? undefined,
  queryFn: ({ pageParam: cursor }) => unwrap(api.GET('/notifications', { params: { query: { cursor } } })),
})

/** The exact number the server counts, apart from how much of the history is loaded. */
export const unreadQuery = queryOptions({
  queryKey: ['notifications', 'unread'],
  queryFn: async () => (await unwrap(api.GET('/notifications', { params: { query: { limit: 1 } } }))).unread_count,
})

export const preferencesQuery = queryOptions({
  queryKey: ['notifications', 'preferences'],
  queryFn: () => unwrap(api.GET('/notifications/preferences')),
})

/** Marks one notice as read, or all of them when no ID is given. */
export function useMarkRead() {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (id?: string) =>
      id === undefined
        ? unwrap(api.PUT('/notifications/read-all'))
        : unwrap(api.PUT('/notifications/{notificationId}/read', { params: { path: { notificationId: id } } })),
    onSuccess: ({ unread_count: unread }, id) => {
      client.setQueryData(unreadQuery.queryKey, unread)
      // Home lists unread notices.
      void client.invalidateQueries({ queryKey: ['home'] })
      client.setQueryData(historyQuery.queryKey, (history: InfiniteData<Page, string | undefined> | undefined) => history && {
        ...history,
        pages: history.pages.map((page) => ({ ...page, items: page.items.map((item) => (id === undefined || item.id === id ? { ...item, is_read: true } : item)) })),
      })
    },
  })
}
